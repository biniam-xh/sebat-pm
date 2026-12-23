import { initializeApp } from "firebase-admin/app";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import { onDocumentCreated } from "firebase-functions/v2/firestore";

import {
  isDeadTokenError,
  previewText,
  recipientsFor,
  titleFor,
  tokensByUser,
} from "./mentions";

initializeApp();

/**
 * T-023 `onMention`: push a notification to each member mentioned in a new
 * channel message (never the author). Tapping opens the channel via the
 * `channelId` data field. Dead tokens are pruned from `users/{uid}`.
 */
export const onMessageMention = onDocumentCreated(
  { document: "channels/{channelId}/messages/{messageId}", region: "us-central1" },
  async (event) => {
    const message = event.data?.data();
    if (!message) return;

    const { channelId, messageId } = event.params;
    const recipients = recipientsFor(message.mentionIds, String(message.authorId ?? ""));
    if (recipients.length === 0) return;

    const db = getFirestore();
    const [channelSnap, userSnaps] = await Promise.all([
      db.doc(`channels/${channelId}`).get(),
      Promise.all(recipients.map((uid) => db.doc(`users/${uid}`).get())),
    ]);

    const targets = tokensByUser(
      userSnaps
        .filter((s) => s.exists)
        .map((s) => ({ uid: s.id, fcmTokens: s.get("fcmTokens") })),
    );
    if (targets.length === 0) {
      logger.info("No tokens for mentioned users", { channelId, messageId, recipients });
      return;
    }

    const attachments = Array.isArray(message.attachmentIds) ? message.attachmentIds.length : 0;
    const response = await getMessaging().sendEachForMulticast({
      tokens: targets.map((t) => t.token),
      notification: {
        title: titleFor(message.authorName, channelSnap.get("name")),
        body: previewText(message.bodyMd, attachments),
      },
      data: { type: "mention", channelId, messageId },
      android: {
        priority: "high",
        // One notification per message even if a user has several tokens.
        notification: { tag: messageId },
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
      channelId,
      messageId,
      recipients: recipients.length,
      success: response.successCount,
      failure: response.failureCount,
      pruned: dead.length,
    });
  },
);
