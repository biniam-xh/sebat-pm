/**
 * Pure mention logic (T-023), kept free of Firebase so it is unit-testable.
 *
 * Message markdown encodes a mention as `[@Name](mention:uid)`; `mentionIds`
 * carries the uids. See apps/mobile/lib/data/content/rich_content.dart
 * (MentionText) for the client side of the format. Task comments (T-013) use
 * the same format.
 */

export const MAX_MENTIONS = 20;
export const PREVIEW_LENGTH = 120;

/** Uids to notify: unique, excluding the author, capped. */
export function recipientsFor(
  mentionIds: unknown,
  authorId: string,
  max = MAX_MENTIONS,
): string[] {
  if (!Array.isArray(mentionIds)) return [];
  const unique = new Set<string>();
  for (const id of mentionIds) {
    if (typeof id === "string" && id.length > 0 && id !== authorId) {
      unique.add(id);
    }
    if (unique.size >= max) break;
  }
  return [...unique];
}

/** Plain-text preview: mentions shown as `@Name`, markdown marks removed. */
export function previewText(bodyMd: unknown, attachmentCount = 0): string {
  let text = typeof bodyMd === "string" ? bodyMd : "";
  text = text
    .replace(/\[(@[^\]]+)\]\(mention:[^)]+\)/g, "$1")
    .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
    .replace(/[*_`~>#]/g, "")
    .replace(/\s+/g, " ")
    .trim();
  if (text.length === 0) {
    return attachmentCount > 0 ? "Sent an attachment" : "";
  }
  return text.length > PREVIEW_LENGTH
    ? `${text.slice(0, PREVIEW_LENGTH - 1)}…`
    : text;
}

export function titleFor(authorName: unknown, channelName: unknown): string {
  const who =
    typeof authorName === "string" && authorName.trim().length > 0
      ? authorName.trim()
      : "Someone";
  const where =
    typeof channelName === "string" && channelName.length > 0
      ? ` in #${channelName}`
      : "";
  return `${who} mentioned you${where}`;
}

/** Title for a mention in a task comment (T-013). */
export function taskTitleFor(authorName: unknown, taskTitle: unknown): string {
  const who =
    typeof authorName === "string" && authorName.trim().length > 0
      ? authorName.trim()
      : "Someone";
  const raw = typeof taskTitle === "string" ? taskTitle.trim() : "";
  if (raw.length === 0) return `${who} mentioned you on a task`;
  const task = raw.length > 60 ? `${raw.slice(0, 59)}…` : raw;
  return `${who} mentioned you on “${task}”`;
}

/** Collects unique tokens per user so stale ones can be pruned per owner. */
export function tokensByUser(
  users: Array<{ uid: string; fcmTokens: unknown }>,
): Array<{ uid: string; token: string }> {
  const seen = new Set<string>();
  const out: Array<{ uid: string; token: string }> = [];
  for (const u of users) {
    if (!Array.isArray(u.fcmTokens)) continue;
    for (const t of u.fcmTokens) {
      if (typeof t === "string" && t.length > 0 && !seen.has(t)) {
        seen.add(t);
        out.push({ uid: u.uid, token: t });
      }
    }
  }
  return out;
}

/** FCM error codes meaning the token will never work again. */
export function isDeadTokenError(code: string | undefined): boolean {
  return (
    code === "messaging/registration-token-not-registered" ||
    code === "messaging/invalid-registration-token" ||
    code === "messaging/invalid-argument"
  );
}
