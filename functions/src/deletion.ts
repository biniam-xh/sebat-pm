/** What to clean up after a channel message is deleted (T-024). */
export interface DeletedMessageCleanup {
  attachmentIds: string[];
  storagePaths: string[];
}

/**
 * Attachment metadata ids and Storage paths of a deleted message. Only paths
 * under the message's own folder are returned, so a crafted message cannot
 * make the cleanup delete someone else's files.
 */
export function cleanupFor(
  channelId: string,
  messageId: string,
  message: Record<string, unknown>,
): DeletedMessageCleanup {
  const ids = Array.isArray(message.attachmentIds)
    ? message.attachmentIds.filter((id): id is string => typeof id === "string" && id.length > 0)
    : [];
  const prefix = `channels/${channelId}/${messageId}/`;
  const paths = Array.isArray(message.attachments)
    ? message.attachments
        .map((a) => (a && typeof a === "object" ? (a as Record<string, unknown>).storagePath : null))
        .filter(
          (p): p is string =>
            typeof p === "string" && p.startsWith(prefix) && !p.includes(".."),
        )
    : [];
  return { attachmentIds: [...new Set(ids)], storagePaths: [...new Set(paths)] };
}
