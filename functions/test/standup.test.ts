import { strict as assert } from "node:assert";
import { test } from "node:test";

import {
  dateLabel,
  followUpBody,
  kickoffBody,
  localNow,
  missingMembers,
  parseConfig,
  shiftDate,
  shouldStart,
  standupPush,
} from "../src/standup";

const weekdays = [1, 2, 3, 4, 5];
const config = parseConfig({
  enabled: true,
  time: "09:30",
  timeZone: "America/Chicago",
  days: weekdays,
  followUpMinutes: 15,
})!;

test("localNow converts to the configured zone", () => {
  // 15:31 UTC on Thu 24 Dec 2026 is 09:31 in Chicago (UTC-6).
  const local = localNow(new Date("2026-12-24T15:31:00Z"), "America/Chicago");
  assert.deepEqual(local, { date: "2026-12-24", weekday: 4, minutes: 9 * 60 + 31 });
  // Past midnight UTC it is still the previous evening in Chicago.
  assert.equal(localNow(new Date("2026-12-25T03:00:00Z"), "America/Chicago").date, "2026-12-24");
  assert.throws(() => localNow(new Date(), "Not/AZone"), RangeError);
});

test("shouldStart at the set time on a chosen day, within the window", () => {
  const at = (date: string, weekday: number, hh: number, mm: number) =>
    shouldStart(config, { date, weekday, minutes: hh * 60 + mm });
  assert.equal(at("2026-12-24", 4, 9, 29), false);
  assert.equal(at("2026-12-24", 4, 9, 30), true);
  assert.equal(at("2026-12-24", 4, 10, 29), true);
  assert.equal(at("2026-12-24", 4, 10, 30), false);
  assert.equal(at("2026-12-26", 6, 9, 30), false); // Saturday not chosen
  assert.equal(
    shouldStart({ ...config, enabled: false }, { date: "2026-12-24", weekday: 4, minutes: 570 }),
    false,
  );
});

test("parseConfig rejects bad times and zones, cleans days", () => {
  assert.equal(parseConfig({ time: "9:30", timeZone: "UTC" }), null);
  assert.equal(parseConfig({ time: "24:00", timeZone: "UTC" }), null);
  assert.equal(parseConfig({ time: "09:30" }), null);
  assert.equal(parseConfig(undefined), null);
  const parsed = parseConfig({ time: "08:00", timeZone: "UTC", days: [1, 8, "2", 7] })!;
  assert.deepEqual(parsed.days, [1, 7]);
  assert.equal(parsed.enabled, false);
  assert.equal(parsed.followUpMinutes, 15);
});

test("date helpers label and shift days", () => {
  assert.equal(dateLabel("2026-12-24"), "Thursday, 24 December 2026");
  assert.equal(dateLabel("2027-01-03"), "Sunday, 3 January 2027");
  assert.equal(shiftDate("2026-01-01", -1), "2025-12-31");
  assert.equal(shiftDate("2026-02-28", 1), "2026-03-01");
});

test("kickoff starts with the date; follow-up tags only missing members", () => {
  assert.ok(kickoffBody("Thursday, 24 December 2026").startsWith("**📅 Thursday, 24 December 2026**"));
  const members = [
    { uid: "a", name: "Ann" },
    { uid: "b", name: "Bob [PM]" },
    { uid: "c", name: "Cy" },
  ];
  const missing = missingMembers(members, ["a", "standup-bot"]);
  assert.deepEqual(missing.map((m) => m.uid), ["b", "c"]);
  assert.equal(
    followUpBody(missing),
    "[@Bob PM](mention:b) [@Cy](mention:c), we're still waiting on your update. " +
      "Please reply here with one message.",
  );
  const kickoff = kickoffBody("Thursday, 24 December 2026");
  assert.ok(kickoff.includes("- What you've done since the last standup"));
  assert.ok(!/yesterday|today/i.test(kickoff), "kickoff must not assume a daily standup");
});

test("standupPush titles kickoff and follow-up", () => {
  assert.equal(
    standupPush("kickoff", "Thursday, 24 December 2026").title,
    "Standup time · Thursday, 24 December 2026",
  );
  assert.equal(standupPush("followup", "").title, "Reminder: share your standup update");
  assert.ok(!/yesterday|today/i.test(standupPush("kickoff", "").body));
});
