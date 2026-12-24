import { initializeApp } from "firebase-admin/app";
import { FieldValue, Firestore, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import { getStorage } from "firebase-admin/storage";
import { onDocumentCreated, onDocumentDeleted } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";

import {
  isDeadTokenError,
  previewText,
  recipientsFor,
  taskTitleFor,
  titleFor,
  tokensByUser,
} from "./mentions";
import { cleanupFor } from "./deletion";
import {
  BOT_NAME,
  BOT_UID,
  Member,
  STANDUP_CHANNEL,
  dateLabel,
  followUpBody,
  kickoffBody,
  localNow,
  missingMembers,
  parseConfig,
  runIdFor,
  shiftDate,
  shouldStart,
  standupPush,
} from "./standup";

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
      // One notification per item even if a user has several tokens. The
      // app creates the high-importance "messages" channel (banner + sound);
      // older installs fall back to the default channel.
      notification: { tag: opts.tag, channelId: "messages" },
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
    const standup = message.authorId === BOT_UID ? message.standup : undefined;
    // The standup kickoff pings everyone, so it may go past the usual cap.
    const recipients = recipientsFor(
      message.mentionIds,
      String(message.authorId ?? ""),
      standup ? 500 : undefined,
    );
    if (recipients.length === 0) return;

    let title: string;
    let body: string;
    if (standup) {
      ({ title, body } = standupPush(standup.kind, standup.dateLabel));
    } else {
      const channelSnap = await getFirestore().doc(`channels/${channelId}`).get();
      title = titleFor(message.authorName, channelSnap.get("name"));
      body = previewText(message.bodyMd, attachmentCount(message));
    }
    await sendMentionPush({
      recipients,
      title,
      body,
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

/** Members the standup pings: signed-in users with a display name. */
async function loadMembers(db: Firestore): Promise<Member[]> {
  const snap = await db.collection("users").get();
  return snap.docs
    .map((d) => ({ uid: d.id, name: String(d.get("displayName") ?? "").trim() }))
    .filter((m) => m.name.length > 0)
    .sort((a, b) => a.name.localeCompare(b.name));
}

/** Seeds `#standup` like the client bootstrap does, if it is missing. */
async function ensureStandupChannel(db: Firestore, workspaceId: string): Promise<string> {
  const channelId = `${workspaceId}_${STANDUP_CHANNEL}`;
  const ref = db.doc(`channels/${channelId}`);
  try {
    await ref.create({
      workspaceId,
      name: STANDUP_CHANNEL,
      type: "standup",
      createdBy: "system",
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (e) {
    if ((e as { code?: number }).code !== 6) throw e; // 6 = ALREADY_EXISTS
  }
  return channelId;
}

/** Posts the dated kickoff that pings everyone; at most once per local day. */
async function startStandup(
  db: Firestore,
  workspaceId: string,
  date: string,
  followUpMinutes: number,
  now: Date,
): Promise<void> {
  const channelId = await ensureStandupChannel(db, workspaceId);
  const members = await loadMembers(db);
  const runId = runIdFor(workspaceId, date);
  const label = dateLabel(date);
  const messageRef = db.collection(`channels/${channelId}/messages`).doc();

  const batch = db.batch();
  // create() fails if today's run exists, so overlapping ticks post once.
  batch.create(db.doc(`standupRuns/${runId}`), {
    workspaceId,
    channelId,
    date,
    dateLabel: label,
    status: "collecting",
    members,
    kickoffMessageId: messageRef.id,
    startedAt: Timestamp.fromDate(now),
    followUpAt: Timestamp.fromMillis(now.getTime() + followUpMinutes * 60_000),
  });
  batch.set(messageRef, {
    bodyMd: kickoffBody(label),
    authorId: BOT_UID,
    authorName: BOT_NAME,
    attachmentIds: [],
    attachments: [],
    mentionIds: members.map((m) => m.uid),
    standup: { runId, kind: "kickoff", date, dateLabel: label },
    createdAt: FieldValue.serverTimestamp(),
  });
  try {
    await batch.commit();
  } catch (e) {
    if ((e as { code?: number }).code === 6) return;
    throw e;
  }
  logger.info("Standup started", { runId, members: members.length });
}

/** After the follow-up delay, tags everyone who has not posted, once. */
async function followUpStandup(db: Firestore, runId: string, now: Date): Promise<void> {
  const runRef = db.doc(`standupRuns/${runId}`);
  await db.runTransaction(async (tx) => {
    const run = await tx.get(runRef);
    if (!run.exists || run.get("status") !== "collecting") return;
    const followUpAt = run.get("followUpAt") as Timestamp | undefined;
    if (!followUpAt || followUpAt.toMillis() > now.getTime()) return;

    const channelId = String(run.get("channelId"));
    const replies = await tx.get(
      db
        .collection(`channels/${channelId}/messages`)
        .where("createdAt", ">=", run.get("startedAt")),
    );
    const posters = replies.docs
      .map((d) => String(d.get("authorId") ?? ""))
      .filter((uid) => uid !== BOT_UID);
    const members = (run.get("members") as Member[] | undefined) ?? [];
    const missing = missingMembers(members, posters);

    tx.update(runRef, {
      status: "done",
      missingIds: missing.map((m) => m.uid),
      followedUpAt: Timestamp.fromDate(now),
    });
    if (missing.length > 0) {
      tx.set(db.collection(`channels/${channelId}/messages`).doc(), {
        bodyMd: followUpBody(missing),
        authorId: BOT_UID,
        authorName: BOT_NAME,
        attachmentIds: [],
        attachments: [],
        mentionIds: missing.map((m) => m.uid),
        standup: {
          runId,
          kind: "followup",
          date: run.get("date"),
          dateLabel: run.get("dateLabel"),
        },
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    logger.info("Standup follow-up", { runId, missing: missing.length });
  });
}

/**
 * T-015 standup bot. Every minute, for each `standupConfig/{workspaceId}`:
 * start today's run at the configured local time, and send the follow-up
 * for a run whose delay has passed (today's, or yesterday's past midnight).
 */
export const standupTick = onSchedule(
  { schedule: "every 1 minutes", region: "us-central1", timeoutSeconds: 120 },
  async () => {
    const db = getFirestore();
    const now = new Date();
    const configs = await db.collection("standupConfig").get();
    for (const doc of configs.docs) {
      const workspaceId = doc.id;
      try {
        const config = parseConfig(doc.data());
        if (!config) continue;
        const local = localNow(now, config.timeZone);
        for (const date of [shiftDate(local.date, -1), local.date]) {
          await followUpStandup(db, runIdFor(workspaceId, date), now);
        }
        if (shouldStart(config, local)) {
          const run = await db.doc(`standupRuns/${runIdFor(workspaceId, local.date)}`).get();
          if (!run.exists) {
            await startStandup(db, workspaceId, local.date, config.followUpMinutes, now);
          }
        }
      } catch (e) {
        logger.error("Standup tick failed", { workspaceId, error: String(e) });
      }
    }
  },
);
