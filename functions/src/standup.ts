/**
 * Pure standup bot logic (T-015), kept free of Firebase so it is unit-testable.
 *
 * At the configured local time (on the chosen weekdays) the bot posts one kickoff message in
 * `#standup` that pings every member. After `followUpMinutes` it tags, in one
 * message, the members who have not posted since the kickoff.
 * Client side: apps/mobile/lib/features/chat/data/standup.dart.
 */

export const BOT_UID = "standup-bot";
export const BOT_NAME = "Standup bot";
export const STANDUP_CHANNEL = "standup";

/** A late tick (deploy, outage) still starts the run up to this long after the set time. */
export const START_WINDOW_MINUTES = 60;

export interface StandupConfig {
  enabled: boolean;
  /** Local start time, `HH:mm` (24h). */
  time: string;
  /** IANA zone, e.g. `America/Chicago`. */
  timeZone: string;
  /** ISO weekdays the standup runs on: 1 = Monday … 7 = Sunday. */
  days: number[];
  followUpMinutes: number;
}

export interface LocalNow {
  /** `YYYY-MM-DD` in the config's zone. */
  date: string;
  /** ISO weekday, 1 = Monday. */
  weekday: number;
  /** Minutes since local midnight. */
  minutes: number;
}

export interface Member {
  uid: string;
  name: string;
}

export function parseTime(time: unknown): number | null {
  if (typeof time !== "string") return null;
  const m = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(time);
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
}

/** Valid config, or null (the run is skipped). */
export function parseConfig(raw: Record<string, unknown> | undefined): StandupConfig | null {
  if (!raw) return null;
  const time = raw.time;
  const timeZone = raw.timeZone;
  if (parseTime(time) === null || typeof timeZone !== "string" || timeZone.length === 0) {
    return null;
  }
  const days = Array.isArray(raw.days)
    ? raw.days.filter((d): d is number => Number.isInteger(d) && d >= 1 && d <= 7)
    : [];
  const followUp = Number.isInteger(raw.followUpMinutes) ? Number(raw.followUpMinutes) : 15;
  return {
    enabled: raw.enabled === true,
    time: time as string,
    timeZone,
    days,
    followUpMinutes: Math.min(Math.max(followUp, 1), 240),
  };
}

const WEEKDAYS: Record<string, number> = {
  Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7,
};

/** Wall-clock date and time of [now] in [timeZone]. Throws RangeError on a bad zone. */
export function localNow(now: Date, timeZone: string): LocalNow {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    weekday: "short",
    hourCycle: "h23",
  }).formatToParts(now);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  return {
    date: `${get("year")}-${get("month")}-${get("day")}`,
    weekday: WEEKDAYS[get("weekday")] ?? 0,
    minutes: Number(get("hour")) * 60 + Number(get("minute")),
  };
}

/** [date] (`YYYY-MM-DD`) moved by [days]. */
export function shiftDate(date: string, days: number): string {
  const d = new Date(`${date}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

const DAY_NAMES = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const MONTH_NAMES = [
  "January", "February", "March", "April", "May", "June",
  "July", "August", "September", "October", "November", "December",
];

/** "Thursday, 24 December 2026" for `2026-12-24` (built by hand: ICU output varies by Node version). */
export function dateLabel(date: string): string {
  const d = new Date(`${date}T00:00:00Z`);
  return `${DAY_NAMES[d.getUTCDay()]}, ${d.getUTCDate()} ${MONTH_NAMES[d.getUTCMonth()]} ${d.getUTCFullYear()}`;
}

/** Whether a run for [local] should start now (the caller checks it has not already). */
export function shouldStart(config: StandupConfig, local: LocalNow): boolean {
  const start = parseTime(config.time);
  if (!config.enabled || start === null || !config.days.includes(local.weekday)) {
    return false;
  }
  const late = local.minutes - start;
  return late >= 0 && late < START_WINDOW_MINUTES;
}

export function runIdFor(workspaceId: string, date: string): string {
  return `${workspaceId}_${date}`;
}

/** Display name safe inside a `[@Name](mention:uid)` link. */
function mentionLink(m: Member): string {
  const label = m.name.replace(/[[\]()]/g, "");
  return `[@${label}](mention:${m.uid})`;
}

export function kickoffBody(label: string): string {
  // Worded for any schedule (daily, weekly, a few days a week).
  return (
    `**📅 ${label}**\n\n` +
    "**@everyone**, it's standup time! Reply here with **one message**:\n\n" +
    "- What you've done since the last standup\n" +
    "- What you're working on next\n" +
    "- Anything blocking you"
  );
}

export function followUpBody(missing: Member[]): string {
  const names = missing.map(mentionLink).join(" ");
  return `${names}, we're still waiting on your update. Please reply here with one message.`;
}

/** Members (in run order) who have not posted since the kickoff. */
export function missingMembers(members: Member[], posterIds: Iterable<string>): Member[] {
  const posted = new Set(posterIds);
  return members.filter((m) => !posted.has(m.uid));
}

/** Push title and body for a bot message; [kind] is `kickoff` or `followup`. */
export function standupPush(kind: unknown, label: unknown): { title: string; body: string } {
  const day = typeof label === "string" && label.length > 0 ? ` · ${label}` : "";
  return kind === "followup"
    ? {
        title: "Reminder: share your standup update",
        body: "We're still waiting on your update in #standup.",
      }
    : {
        title: `Standup time${day}`,
        body: "Share your update in #standup: done, next, blockers.",
      };
}
