import { initializeApp } from "firebase-admin/app";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import { getStorage } from "firebase-admin/storage";
import { onDocumentCreated, onDocumentDeleted } from "firebase-functions/v2/firestore";

import {
  isDeadTokenError,
  previewText,
  recipientsFor,
  taskTitleFor,
  titleFor,
  tokensByUser,
} from "./mentions";
import { cleanupFor } from "./deletion";

initializeApp();

/**
 * Sends one notification to every device of [recipients] and prunes tokens
 * FCM reports as dead. [data] routes the tap on the device.
 */
async function sendMentionPush(opts: {
  recipients: string[];
  title: string;
  body: string;
  data: Record<string, string>;
  tag: string;
  log: Record<string, unknown>;
}): Promise<void> {
  const db = getFirestore();
  const userSnaps = await Promise.all(
    opts.recipients.map((uid) => db.doc(`users/${uid}`).get()),
  );
  const targets = tokensByUser(
    userSnaps
      .filter((s) => s.exists)
      .map((s) => ({ uid: s.id, fcmTokens: s.get("fcmTokens") })),
  );
  if (targets.length === 0) {
    logger.info("No tokens for mentioned users", { ...opts.log, recipients: opts.recipients });
    return;
  }

  const response = await getMessaging().sendEachForMulticast({
    tokens: targets.map((t) => t.token),
    notification: { title: opts.title, body: opts.body },
    data: opts.data,
    android: {
      priority: "high",
      // One notification per item even if a user has several tokens.
      notification: { tag: opts.tag },
    },
  });

  const dead = response.responses
    .map((r, i) => ({ r, target: targets[i] }))
    .filter(({ r }) => !r.success && isDeadTokenError(r.error?.code));
  await Promise.all(
    dead.map(({ target }) =>
      db.doc(`users/${target.uid}`).update({
        fcmTokens: FieldValue.arrayRemove(target.token),
      }),
    ),
  );

  logger.info("Mention push sent", {
    ...opts.log,
    recipients: opts.recipients.length,
    success: response.successCount,
    failure: response.failureCount,
    pruned: dead.length,
  });
}

function attachmentCount(doc: Record<string, unknown>): number {
  return Array.isArray(doc.attachmentIds) ? doc.attachmentIds.length : 0;
}

/**
 * T-023 `onMention` for chat: notify each member mentioned in a new channel
 * message (never the author). Tapping opens the channel (`channelId`).
 */
export const onMessageMention = onDocumentCreated(
  { document: "channels/{channelId}/messages/{messageId}", region: "us-central1" },
  async (event) => {
    const message = event.data?.data();
    if (!message) return;

    const { channelId, messageId } = event.params;
    const recipients = recipientsFor(message.mentionIds, String(message.authorId ?? ""));
    if (recipients.length === 0) return;

    const channelSnap = await getFirestore().doc(`channels/${channelId}`).get();
    await sendMentionPush({
      recipients,
      title: titleFor(message.authorName, channelSnap.get("name")),
      body: previewText(message.bodyMd, attachmentCount(message)),
      data: { type: "mention", channelId, messageId },
      tag: messageId,
      log: { channelId, messageId },
    });
  },
);

/**
 * T-013 `onMention` for task comments: notify each member mentioned in a new
 * comment. Tapping opens the task (`projectId` + `taskId`).
 */
export const onCommentMention = onDocumentCreated(
  {
    document: "projects/{projectId}/tasks/{taskId}/comments/{commentId}",
    region: "us-central1",
  },
  async (event) => {
    const comment = event.data?.data();
    if (!comment) return;

    const { projectId, taskId, commentId } = event.params;
    const recipients = recipientsFor(comment.mentionIds, String(comment.authorId ?? ""));
    if (recipients.length === 0) return;

    const taskSnap = await getFirestore()
      .doc(`projects/${projectId}/tasks/${taskId}`)
      .get();
    await sendMentionPush({
      recipients,
      title: taskTitleFor(comment.authorName, taskSnap.get("title")),
      body: previewText(comment.bodyMd, attachmentCount(comment)),
      data: { type: "task_mention", projectId, taskId, commentId },
      tag: commentId,
      log: { projectId, taskId, commentId },
    });
  },
);

/**
 * T-024: when a member deletes one of their messages, remove its attachment
 * files and `attachments/{id}` metadata (clients may not delete either).
 */
export const onMessageDeleted = onDocumentDeleted(
  { document: "channels/{channelId}/messages/{messageId}", region: "us-central1" },
  async (event) => {
    const message = event.data?.data();
    if (!message) return;

    const { channelId, messageId } = event.params;
    const { attachmentIds, storagePaths } = cleanupFor(channelId, messageId, message);
    if (attachmentIds.length === 0 && storagePaths.length === 0) return;

    const db = getFirestore();
    const bucket = getStorage().bucket();
    await Promise.all([
      ...attachmentIds.map((id) => db.doc(`attachments/${id}`).delete()),
      ...storagePaths.map((path) => bucket.file(path).delete({ ignoreNotFound: true })),
    ]);
    logger.info("Deleted message cleaned up", {
      channelId,
      messageId,
      attachments: attachmentIds.length,
      files: storagePaths.length,
    });
  },
);
