/**
 * Team membership (T-006). Access is invite-only: `members/{email}` holds
 * everyone allowed in, and only `active` entries (people who accepted their
 * invite) receive notifications or standup pings.
 */

/** Uids of active members, from `members` docs. */
export function activeUids(
  docs: Array<{ status?: unknown; uid?: unknown }>,
): Set<string> {
  const out = new Set<string>();
  for (const d of docs) {
    if (d.status === "active" && typeof d.uid === "string" && d.uid.length > 0) {
      out.add(d.uid);
    }
  }
  return out;
}

/**
 * A member's push tokens. Tokens now live in `users/{uid}/private/push`;
 * apps from before T-006 still write `users/{uid}.fcmTokens`, so both count.
 */
export function mergeTokens(...lists: unknown[]): string[] {
  const out: string[] = [];
  for (const list of lists) {
    if (!Array.isArray(list)) continue;
    for (const t of list) {
      if (typeof t === "string" && t.length > 0 && !out.includes(t)) out.push(t);
    }
  }
  return out;
}
