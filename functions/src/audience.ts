/**
 * Who hears about a new channel message (T-028), kept free of Firebase so it
 * is unit-testable.
 *
 * Tagged members are always notified (see mentions.ts). Beyond them, each
 * member's `users/{uid}.notifyLevel` decides:
 *   - "all" (the default, also when unset): every message.
 *   - "mentions": only tags and bot posts (board updates).
 * Standup posts reach only the people they tag: the kickoff tags everyone,
 * the follow-up tags only those still missing.
 *
 * Direct messages (T-029) always reach the other member, whatever their
 * level, and never anyone outside the conversation.
 */

export type NotifyLevel = "all" | "mentions";

export type MessageKind = "member" | "board" | "standup";

export interface AudienceUser {
  uid: string;
  level: NotifyLevel;
}

/** Reads a stored level; anything unknown means the default, "all". */
export function notifyLevelOf(value: unknown): NotifyLevel {
  return value === "mentions" ? "mentions" : "all";
}

/** Members to notify about a message they are not tagged in. */
export function messageAudience(opts: {
  authorId: string;
  kind: MessageKind;
  mentioned: string[];
  users: AudienceUser[];
}): string[] {
  if (opts.kind === "standup") return [];
  const skip = new Set([opts.authorId, ...opts.mentioned]);
  const out: string[] = [];
  for (const u of opts.users) {
    if (!u.uid || skip.has(u.uid)) continue;
    if (opts.kind === "board" || u.level === "all") {
      skip.add(u.uid);
      out.push(u.uid);
    }
  }
  return out;
}

/** Who a direct message notifies: its members except the author. */
export function directRecipients(members: unknown, authorId: string): string[] {
  if (!Array.isArray(members)) return [];
  return [
    ...new Set(
      members.filter(
        (m): m is string => typeof m === "string" && m.length > 0 && m !== authorId,
      ),
    ),
  ];
}

/** Title for a direct message: "<Name> · Direct message". */
export function directTitleFor(authorName: unknown): string {
  const who =
    typeof authorName === "string" && authorName.trim().length > 0
      ? authorName.trim()
      : "Someone";
  return `${who} · Direct message`;
}

/** Title for a message the member is not tagged in. */
export function messageTitleFor(authorName: unknown, channelName: unknown): string {
  const who =
    typeof authorName === "string" && authorName.trim().length > 0
      ? authorName.trim()
      : "Someone";
  return typeof channelName === "string" && channelName.length > 0
    ? `${who} in #${channelName}`
    : who;
}

/** Splits [items] into chunks FCM accepts in one multicast (500 tokens). */
export function chunks<T>(items: T[], size = 500): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += size) out.push(items.slice(i, i + size));
  return out;
}
