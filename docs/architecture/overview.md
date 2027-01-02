# SebatPM — Architecture Overview

## 1. Stack

| Layer | Choice |
|-------|--------|
| Mobile | Flutter (iOS + Android), plus the same app as a web app on Firebase Hosting (T-031) |
| Auth | Firebase Authentication (email/password, Google, Apple) |
| Database | Cloud Firestore |
| Files | Firebase Storage |
| Push | Firebase Cloud Messaging (FCM) |
| Backend jobs | Cloud Functions (+ Cloud Scheduler later) |

## 2. High-level flow

```
Flutter app (dual mode)
  ├── App shell — Chat | Projects mode switch (Chat default)
  ├── Firebase Auth
  ├── Firestore (realtime boards + chat)
  ├── Storage (attachments)
  └── FCM (mentions, assignments, later automation)

Cloud Functions
  ├── onTeamBootstrap / seed — ensure #general + #standup exist
  ├── onMention / onAssignment → FCM
  ├── standupTick (every minute) — standup kickoff + follow-up in #standup (T-015)
  └── (later) reminders
```

## 3. Repository layout

```
SebatPM/
  apps/mobile/           # Flutter app
  functions/             # Cloud Functions (TypeScript recommended)
  docs/
    product/
    architecture/
    design/mockups/
    agents/
  AGENTS.md
  .cursor/rules/         # Optional Cursor pointers only
```

### Flutter feature folders (target)

```
apps/mobile/lib/
  app/                   # bootstrap, router, theme, shell + mode switch
  core/                  # shared widgets, utils
  features/
    auth/                # Track S
    chat/                # Track C — never import features/projects widgets
    projects/            # Track P — never import features/chat widgets
    notifications/
    standup/             # later: client UI for #standup bot runs
    # workspace/, reminders/ — multi-tenant / later
  data/
    integration/         # TaskRef, ChannelRef, board→channel contract
    # repositories, DTOs, Firestore mappers
```

**Parallel ownership:** Track C owns `features/chat/`; Track P owns `features/projects/`; Track S owns `app/` shell + auth; Track I owns `data/integration/` + deep-link routes. Cross-track UI only via router + contracts.

## 4. Firestore data model (sketch)

MVP supports **multiple workspaces** in the model, but bootstraps a single default workspace named `Sebat` for the user. Prefer workspace-scoped collections so later switch-over is straightforward.

```
members/{email}                # T-006, id = lowercase email; who may use the app
  email, role: 'member' | 'admin', status: 'invited' | 'active',
  invitedBy, invitedAt, uid? + joinedAt? (set when they join)

users/{userId}                 # written by the member (profile setup / Settings), not from Google
  displayName (1–50), email, photoUrl? (their upload), notifyLevel? (T-028),
  readBaselineAt? (T-026), createdAt, updatedAt
  private/push                 # T-006, private to the user and the server
    fcmTokens[]
  channelReads/{channelId}     # T-026, private to the user
    lastReadAt

workspaces/{workspaceId}
  name: 'Sebat', timezone, createdAt
  members/{userId}             # later when roles return

channels/{channelId}           # id = `{workspaceId}_{name}` (name unique per workspace)
                               # T-029 direct messages: id = `dm_{uidA}_{uidB}` (uids sorted)
  workspaceId, name ('dm' for direct messages), type: general | custom | standup | dm,
  members[2]?, memberNames? {uid: name} (dm only; only members may read the
    channel or its messages, so channel lists query either
    `type in [general, standup, custom]` or `members array-contains uid`),
  projectId?, projectName? (denormalized, T-021), archived? (custom only, read-only when true, T-027),
  createdBy, createdAt
  messages/{messageId}
    bodyMd, authorId, authorName (denormalized at send), attachmentIds[],
    attachments[] ({id, name, mimeType, sizeBytes, storagePath, downloadUrl}, denormalized), mentionIds[],
    taskRef?: { projectId, taskId, title, status },
    boardEvent?: { projectId, taskId, fromStatus?, toStatus? },
    standup?: { runId, kind: kickoff | followup, date, dateLabel } (bot only), createdAt

standupConfig/{workspaceId}       # T-015; any member may edit
  enabled, time ("HH:mm"), timeZone (IANA), days[] (ISO 1=Mon..7=Sun),
  followUpMinutes (5-120, default 15), updatedBy, updatedAt

standupRuns/{workspaceId}_{YYYY-MM-DD}   # written only by standupTick
  workspaceId, channelId, date, dateLabel, status: collecting | done,
  members[] ({uid, name}), kickoffMessageId, startedAt, followUpAt,
  missingIds[]?, followedUpAt?

projects/{projectId}
  workspaceId, name, description, archived, createdBy,
  channelId?, channelName? (denormalized, T-021), postBoardEvents (default true, T-020),
  columns[]? (status wire names shown on the board, 2-5, default all; T-025),
  createdAt, updatedAt
  epics/{epicId}
    title, description, color, createdAt
  tags/{tagId}
    name, color
  tasks/{taskId}
    title, descriptionMd, status, epicId?,
    assigneeIds[], tagIds[], createdBy,
    createdAt, updatedAt, archived
    comments/{commentId}         # T-013: same shape as channel messages
      bodyMd, authorId, authorName, attachmentIds[], attachments[] (denormalized),
      mentionIds[], createdAt

attachments/{attachmentId}
  storagePath, name, mimeType, sizeBytes, uploadedBy,
  channelId? + messageId? (chat) | projectId? + taskId? + commentId? (task comment),
  createdAt
```

Seed: ensure a default workspace named `Sebat` exists, then create a channel with `type == general` (`#general`) in that workspace. A later phase may add `#standup` as a bot-owned channel for the same workspace. The startup bootstrap should avoid creating duplicate default workspaces.

### Task status enum

`backlog` | `ready` | `in_progress` | `in_review` | `done`

## 5. Storage layout

```
attachments/{attachmentId}/...
# or scoped:
projects/{projectId}/tasks/{taskId}/{commentId}/{attachmentId}/{fileName}
channels/{channelId}/{messageId}/{attachmentId}
users/{uid}/avatar/{file}      # T-006 profile pictures, images ≤ 5 MB, owner writes
```

Limits: max 10 MB per file; allow images and common docs. Validate in client and Storage rules.

## 6. Security rules (sketch)

Principles (invite-only shared team, T-006):

- A Google account gets in only if `members/{its lowercase email}` exists and its email is verified. `isMember()` (status `active`) gates every team collection and all Storage files; `isAdmin()` adds `role == 'admin'`.
- Strangers can read only their own (missing) `members` entry, so the app can tell them they have no access.
- Invited people (`isInvited()`) may write their own profile, upload their own avatar, and join by setting their entry to `active` with their uid. They see no team data until then.
- Admins invite (entry created as `invited`, lowercase email id, `invitedBy` = them), change roles and remove people. Nobody changes or removes their own entry, so an admin always remains.
- Profiles are readable by members; push tokens live in `users/{uid}/private/push`, readable only by the user and the server.
- Attachment metadata must match authenticated uploader; size/MIME validated.

Existing accounts were made members once with `functions/scripts/migrate-members.mjs`.

## 7. Cloud Functions

| Function | Trigger | Behavior |
|----------|---------|----------|
| `ensureSeedChannels` | Deploy / first run / Auth create | Seed `#general` and `#standup` if missing |
| `onMessageDeleted` | Message delete (T-024) | Deletes the message's Storage files and `attachments/{id}` docs; clients may only delete their own message within 1 hour (rules) |
| `onMention` | Message / task comment create | Only active members (T-006) are notified; tokens come from `users/{uid}/private/push` (and the legacy `fcmTokens` field). `onMessageMention` (data: `channelId`) and `onCommentMention` (data: `projectId`, `taskId`) push to mentioned members except the author; dead tokens pruned. T-028: `onMessageMention` also pushes "<Name> in #channel" to other members whose `users.notifyLevel` is `all` (default); `mentions` members get only tags and board updates; standup posts reach only those they tag |
| `onTaskAssigned` | Task update | Notify new assignees |
| `onTaskStatusChanged` (opt) | Task status update | If project has `channelId` and posting enabled, write board-event message |

Parked until later phase: standup *scheduler* + reminder schedulers (channel `#standup` is seeded earlier).

### Standup in `#standup` (T-015)

`standupTick` (scheduled, every minute) reads each `standupConfig/{workspaceId}`:

1. **Kickoff.** On a chosen weekday, from the configured local time (up to 60 min late after an outage), if `standupRuns/{workspaceId}_{YYYY-MM-DD}` does not exist: create it and post **one** message in `#standup` that starts with the date label ("Thursday, 24 December 2026") and pings **every** member (`mentionIds` = all users with a display name). Run doc and message are written in one batch with `create()`, so a day runs once.
2. **Follow-up.** When `followUpAt` (start + `followUpMinutes`, default 15) has passed: members who have not posted in `#standup` since the kickoff are tagged in **one** message; the run becomes `done`. Nothing is posted if everyone answered.
3. Bot messages have `authorId: standup-bot` and `standup: { runId, kind: kickoff | followup, date, dateLabel }`; `onMessageMention` sends them as "Standup time · <date>" / "Reminder: post your standup update".
4. The client shows a date divider above each kickoff, a schedule button in the `#standup` header (time / Off), and a settings sheet (on/off, time, days, follow-up delay, time zone taken from the phone).

## 8. Client concerns

### Shell / navigation

- `AppMode.chat` | `AppMode.projects` segmented control on shell.
- Cold start → Chat → prefer the default workspace’s `#general`.
- Workspace switcher can be added later; the route model should be workspace-aware.
- Routes: `/workspaces/:workspaceId/chat/:channelId`, `/workspaces/:workspaceId/pm/projects/:projectId`, `/workspaces/:workspaceId/pm/projects/:projectId/tasks/:taskId` (tasks live under their project). MVP implements the single-workspace form `/pm/projects/:projectId[/tasks/:taskId]`.

### Integration contracts (`lib/data/integration/`)

- `TaskRef` — projectId, taskId, title, status  
- `ChannelRef` — channelId, name  
- `BoardChannelPoster.postStatusChange(...)` — PM calls on a board move when the project is linked and `postBoardEvents` is on; Chat implements it (writes a message with `taskRef` + `boardEvent`)  
- `ChannelDirectory` — channel list + `link`/`unlink` (transaction keeps `projects.channelId` and `channels.projectId` consistent, clearing stale links on both sides); Chat implements it  
- Chat → PM navigation goes through `ChatScope.onOpenTask` / `onOpenProject`; PM → Chat through `ProjectsScope.onOpenChannel`, all wired in `app/`  
- Chat never imports PM widgets; PM never imports Chat widgets (tests enforce both)  

### Other

- Firestore realtime listeners for board and channel.
- Optimistic local updates for drag-and-drop status changes.
- Markdown render for descriptions, comments, messages.
- Deep links: `sebatpm://tasks/{id}`, `sebatpm://channels/{id}`.

### Web app (T-031)

- Built with `flutter build web`, served by Firebase Hosting from the project's `firebaseapp.com` domain (the `web.app` copy redirects there). That domain is the Auth domain, so Google sign-in uses a same-site redirect, which works in an iPhone Home Screen web app where popups don't.
- iPhones get pushes only in a web app added to the Home Screen (iOS 16.4+), and permission can only be asked from a tap: the web app never asks at sign-in; Settings shows this device's status and a "Turn on" button.
- `web/firebase-messaging-sw.js` shows background pushes; it loads the project's config from Hosting's `/__/firebase/init.js`, so no config is committed. Functions add `webpush.fcmOptions.link` (`/?channel=…` or `/?project=…&task=…`), which the app opens at the first sign-in.
- The Storage bucket allows the Hosting origins to read files (`storage.cors.json`), or the browser refuses pictures and attachments.

## 9. Environments

- `dev` and `prod` Firebase projects.
- FlutterFire generates `lib/firebase_options.dart` (gitignored); see [docs/setup/firebase-dev.md](../setup/firebase-dev.md).
- Never commit service account keys, `google-services.json`, or `GoogleService-Info.plist`; use CI secrets for prod.

## 10. Related docs

- PRD: [../product/PRD.md](../product/PRD.md)
- Backlog: [../product/backlog.md](../product/backlog.md)
- Mockups: [../design/mockups/README.md](../design/mockups/README.md)
- Agents: [../agents/README.md](../agents/README.md)
