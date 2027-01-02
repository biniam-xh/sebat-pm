# SebatPM — Product Backlog

Living backlog. Planner owns status updates. Statuses: `todo` | `in_progress` | `in_review` | `blocked` | `done` | `v2`.

**Tracks:** `S` shared shell/auth/team · `C` chat · `P` PM · `I` integration  

Confirmed defaults: Flutter + Firebase; dual-mode Chat (default) + Projects; multi-workspace-ready with one default seeded workspace named `Sebat` and a default `#general` channel; auth = email/password + Google + Apple (iOS).

UI mockups: [docs/design/mockups/](../design/mockups/).

---

## Phase 0 — Shared foundations (Track S)

### T-001 — Repository and documentation baseline
- **Phase:** 0
- **Track:** S
- **Status:** done
- **Depends on:** none
- **PRD:** §9 Phase 0; agent docs
- **Architecture:** §3 repo layout

**Description**  
Establish docs pack (PRD, architecture, portable agents, backlog) so all contributors share context.

**Acceptance criteria**
- Given a fresh clone, when a contributor opens `AGENTS.md`, then they can find Planner/Developer/Tester load instructions.
- Given `docs/product/PRD.md` and `docs/architecture/overview.md`, when read, then MVP scope and stack are unambiguous.

**Out of scope**
- Flutter/Firebase app code

---

### T-002 — Flutter app shell
- **Phase:** 0
- **Track:** S
- **Status:** done
- **Depends on:** T-001
- **PRD:** §9 Phase 0
- **Architecture:** §3 Flutter feature folders

**Description**  
Create `apps/mobile` Flutter project with app bootstrap, routing stub, theme stub, and feature folder skeleton.

**Acceptance criteria**
- Given the repo, when `flutter run` is used on an emulator/simulator, then the app launches to a placeholder home screen.
- Given `lib/`, when inspected, then `app/`, `core/`, and `features/` skeletons exist per architecture.

**Out of scope**
- Real Auth UI beyond placeholder; Firestore wiring

---

### T-017 — Dual-mode shell (Chat | Projects)
- **Phase:** 0
- **Track:** S
- **Status:** done
- **Depends on:** T-002
- **PRD:** §5.2, Epic A
- **Architecture:** §8 Client shell

**Description**  
Replace single placeholder home with app shell: segmented **Chat | Projects** switch, Chat as default, stub bodies for each mode. Wire integration contract stubs under `lib/data/integration/`.

**Acceptance criteria**
- Given cold start, when the shell loads, then Chat mode is selected by default.
- Given the mode switch, when Projects is selected, then the Projects stub is shown (and Chat widgets are not imported by Projects).
- Given `lib/data/integration/`, when inspected, then `TaskRef` / `ChannelRef` stubs exist for Track I.

**Out of scope**
- Real channel/project data; Auth gate

---

### T-003 — Firebase project wiring
- **Phase:** 0
- **Track:** S
- **Status:** done
- **Depends on:** T-017
- **PRD:** §2, §5.1
- **Architecture:** §1, §9

**Description**  
Connect the Flutter app to a Firebase `dev` project (Auth, Firestore, Storage, FCM placeholders). Document env setup.

**Acceptance criteria**
- Given valid `dev` config, when the app starts, then Firebase initializes without crash.
- Given docs, when a new developer follows setup steps, then they can point the app at `dev` without committed secrets.

**Out of scope**
- Production project hardening; CI deploy pipelines

---

### T-004 — Auth (Google Sign-In first)
- **Phase:** 0
- **Track:** S
- **Status:** done
- **Depends on:** T-003
- **PRD:** §5.1, §2
- **Architecture:** §1 Auth

**Description**  
Implement Google Sign-In, sign-out, and basic session restore into the dual-mode shell. Create/update `users/{uid}` on sign-in.

**Acceptance criteria**
- Given Google Sign-In, when completed, then a Firebase session exists and the user reaches the dual-mode shell.
- Given Google Sign-In, when completed, then `users/{uid}` profile doc is created/updated.
- Given a signed-in user, when they sign out, then protected screens are inaccessible.
- Given an existing session, when the app restarts, then the dual-mode shell is restored without signing in again.

**Out of scope**
- Email/password and Apple Sign-In (follow-up ticket)
- Password reset; MFA

---

### T-005 — Default workspace bootstrap + seed `#general`
- **Phase:** 0
- **Track:** S
- **Status:** done
- **Depends on:** T-004
- **PRD:** §5.1, §5.4, Epic A
- **Architecture:** §4 workspaces/channels; §7 `ensureDefaultWorkspace`

**Description**  
Support multiple workspaces in the data model, but the bootstrapping path creates exactly one default workspace named `Sebat` with a default channel `#general`. No create-workspace UI in MVP; the workspace can be switched later as a broader workspace feature.

**Acceptance criteria**
- Given a signed-in user, when the app loads workspace data, then the default workspace named `Sebat` exists and `#general` is present without a workspace create screen.
- Given the app is workspace-aware, when a user later accesses another workspace, then the same bootstrap flow does not create duplicate default workspaces.
- Given bootstrap idempotency, when run twice, then only one workspace named `Sebat` and one `general` channel exist.
- Given a second workspace is bootstrapped, when its `#general` is created, then the default workspace keeps its own `#general` (channel ids are workspace-scoped: `{workspaceId}_{name}`).

**Out of scope**
- Workspace create UI; invites; roles; standup bot *execution* (T-015)

---

### T-006 — Invite members by email (single team)
- **Phase:** 0
- **Track:** S
- **Status:** in_review
- **Depends on:** T-004, T-005
- **PRD:** §3 Admin, §5
- **Architecture:** §4 `members`, `users/{uid}/private/push`; §5 avatars; §6

**Description**  
The app is invite-only. An admin invites a Google email from Settings → Members. That person signs in with Google, chooses a display name and an optional photo, and joins. Anyone else who signs in sees "You don't have access yet" and no team data. Members edit their name and photo in Settings.

**Acceptance criteria**
- Given a Google account nobody invited, when it signs in, then it sees "You don't have access yet" with its email and a way to switch accounts, and the rules refuse it every team collection and file.
- Given an admin, when they invite an email (optionally as admin), then it appears under "Invited"; inviting an existing or invalid email is refused.
- Given an invited person, when they sign in, then they must enter a display name (1–50 characters, prefilled from Google) and may add a photo (image, up to 5 MB) before "Join SebatPM" lets them in.
- Given a member, when they open Settings, then they can edit their name and photo; messages and comments show their current name and avatars show their photo.
- Given an admin, when they make someone admin, remove an admin role, or remove someone (or cancel an invite), then it takes effect at once; a removed member is locked out while the app is open. Nobody can change or remove themselves, so an admin always remains.
- Only active members appear in tag lists, the direct-message picker, assignees, the standup bot, and notifications.
- Push tokens are private to each member (not readable by other members).
- Everyone who had signed in before this change is a member; one chosen account is the first admin.

**Out of scope**
- Sending invite emails automatically (tell people yourself for now)
- Multi-workspace and per-workspace roles

---

## Phase 1a — Chat core (Track C) — parallel with 1b

### T-014 — Channel list, create channel, open `#general`
- **Phase:** 1a
- **Track:** C
- **Status:** done
- **Depends on:** T-005
- **PRD:** §5.4, Epic B
- **Architecture:** §4 channels

**Description**  
Chat mode: list the workspace's channels in realtime (including seeded `#general`), create custom channels, default selection `#general`.

**Acceptance criteria**
- Given the default workspace, when Chat opens, then `#general` is listed and selected by default (`#standup` returns with T-015).
- Given a channel name that already exists in the workspace (after normalizing to lowercase-hyphenated), when a member creates it, then creation is rejected with a clear message.
- Given a member, when they create a custom channel with a name, then it appears for other members.
- Given Chat UI, when inspected, then it does not import `features/projects` widgets.

**Out of scope**
- Message composer (T-018); DMs; standup bot prompts (T-015)

---

### T-018 — Realtime channel messages + composer
- **Phase:** 1a
- **Track:** C
- **Status:** done
- **Depends on:** T-014
- **PRD:** §5.4, Epic B
- **Architecture:** §4 messages; §8 realtime

**Description**  
Send/receive markdown messages in a channel with realtime updates. Attachments and mentions follow in T-013-style follow-ups.

**Acceptance criteria**
- Given an open channel, when user A sends a message, then user B sees it without manual refresh.
- Given the composer, when empty send is attempted, then it is rejected or no-op.
- Given messages, when listed, then order is chronological.
- Given a message with markdown (e.g. `**bold**`), when shown, then it renders as formatted text.

**Out of scope**
- Task chips (Track I); file attachments polish

---

### T-022 — Attachments in channel messages
- **Phase:** 1a
- **Track:** C
- **Status:** done
- **Depends on:** T-018
- **PRD:** §5.4 (realtime markdown messages + attachments)
- **Architecture:** §4 `attachments`, messages `attachmentIds[]`; §5 Storage layout + limits

**Description**  
Members can attach images and common documents (≤10 MB each, up to 5 per message) to channel messages. Files go to Storage under `channels/{channelId}/{messageId}/{attachmentId}/`, metadata to `attachments/{attachmentId}`, and the message lists them. Images show inline; other files show as a tappable chip that opens the file.

**Acceptance criteria**
- Given the composer, when a member picks an image or document ≤10 MB and sends, then the message appears for all members with the attachment (image inline; other files as name + size chip).
- Given a file over 10 MB or of a disallowed type, when picked, then it is rejected with a clear message and nothing is uploaded.
- Given attachments and no text, when sent, then the message is accepted (text-only empty messages are still rejected).
- Given an attachment chip or image, when tapped, then the file opens.
- Given Storage and Firestore rules, when an unauthenticated client or a >10 MB upload is attempted, then it is denied.

**Out of scope**
- Video/audio playback, image editing, deleting attachments, task attachments (T-013)

---

### T-023 — @mentions in chat + push notifications
- **Phase:** 1a
- **Track:** C (+ `features/notifications/`, Cloud Functions)
- **Status:** done
- **Depends on:** T-018
- **PRD:** §5.4, §5.6 (notifications); shared rule "markdown + mentions + attachments"
- **Architecture:** §4 messages `mentionIds[]`, users `fcmTokens[]`; §7 `onMention`; §8 deep links

**Description**  
Typing `@` in the composer suggests members; picking one inserts the mention. Messages store mentioned uids in `mentionIds` and the visible mention in markdown. A Cloud Function sends an FCM push to each mentioned member (not the author); tapping it opens the app on that channel.

**Acceptance criteria**
- Given the composer, when a member types `@` and part of a name, then matching members are suggested and picking one inserts `@Name`.
- Given a sent message with mentions, when shown, then each mention is highlighted and `mentionIds` holds the mentioned uids; messages that mention me are visually marked.
- Given a mentioned member with the app installed, when the message is sent, then they get one push notification ("Name mentioned you in #channel" + preview); the author and unmentioned members get none.
- Given the push notification, when tapped, then the app opens Chat on that channel.
- Given sign-in, then the device's FCM token is saved to `users/{uid}.fcmTokens`; given sign-out, then the token is removed so the next account on the device does not receive the previous account's pushes.

**Out of scope**
- `@channel` / `@here`, an in-app notification inbox, mentions in task comments (T-013), iOS push (needs Apple developer setup)

### T-024 — Delete your own chat messages
- **Phase:** 1a
- **Track:** C (+ Cloud Functions)
- **Status:** in_review
- **Depends on:** T-018, T-022
- **Architecture:** §4 messages; §6 rules; §7 `onMessageDeleted`

**Description**  
Long-press one of your own messages to delete it for everyone, within 1 hour of sending. A Cloud Function removes the message's attachment files and `attachments/{id}` metadata.

**Acceptance criteria**
- Given my message sent less than 1 hour ago, when I long-press it and confirm "Delete", then it disappears for everyone.
- Given a message older than 1 hour, someone else's message, or an app post (board update, standup bot), then no delete action is offered and the server refuses the delete.
- Given a deleted message with attachments, then its Storage files and attachment metadata are removed.

**Out of scope**
- Editing messages, a "message deleted" placeholder, admin deletion of others' messages, deleting task comments

---

### T-026 — Unread counts on channels
- **Phase:** 1a
- **Track:** C
- **Status:** in_review
- **Depends on:** T-018
- **Architecture:** §4 `users/{uid}/channelReads/{channelId}`, `users.readBaselineAt`

**Description**  
Channels with messages I have not seen show in bold with a count; the collapsed channel-list button shows the total. Opening a channel marks it read. Tapping the message box collapses the channel list.

**Acceptance criteria**
- Given new messages by others in a channel I am not viewing, then the channel shows bold with a count (99+ max) and the menu button shows the total.
- Given I open that channel, then its count clears and stays cleared on my other devices (read marker stored per user).
- My own messages and history from before I first opened Chat are not unread.
- Given the channel list is open, when I tap the message box, then the list collapses.

**Out of scope**
- Unread markers inside a channel ("new messages" line), per-mention counts, unread in Projects

### T-027 — Archive channels
- **Phase:** 1a
- **Track:** C
- **Status:** in_review
- **Depends on:** T-014
- **Architecture:** §4 channels `archived`; §6 rules

**Description**  
Any member can archive a custom channel from its header menu. Archived channels leave the list (shown under "Show archived"), become read-only, and can be restored.

**Acceptance criteria**
- Given a custom channel, when I choose "Archive channel" and confirm, then it disappears from the list and shows "This channel is archived." instead of the message box.
- Given "Show archived (n)", then archived channels are listed dimmed and can be opened and restored.
- `#general` and `#standup` cannot be archived; the server refuses new messages in archived channels; board updates are not posted to them.

**Out of scope**
- Deleting channels, renaming, admin-only archiving

---

### T-028 — Notification settings
- **Phase:** 1a
- **Track:** C
- **Status:** in_review
- **Depends on:** T-023
- **Architecture:** §4 `users.notifyLevel`; §5 `onMessageMention`

**Description**  
A Settings page (gear in the app bar) where each member chooses which chat messages notify them: **All messages** (default) or **Tags and bots only**.

**Acceptance criteria**
- Given I never changed the setting, then every new message by someone else in any channel notifies me ("<Name> in #channel").
- Given I choose "Tags and bots only", then I am notified only when tagged, for standup posts that tag me, for board updates, and (T-029) for direct messages, which notify under either option.
- Tagged members always get "<Name> mentioned you"; nobody is notified of their own message; standup posts reach only the people they tag.
- While I am looking at a channel, its notifications are not shown.

**Out of scope**
- Per-channel mute, quiet hours, email notifications, task-comment notification levels

---

### T-029 — Direct messages
- **Phase:** 1a
- **Track:** C
- **Status:** in_review
- **Depends on:** T-018, T-026, T-028
- **Architecture:** §4 channels `type: dm`, `members`, `memberNames`; §5 `onMessageMention`; §6 rules

**Description**  
One-to-one private conversations. "Direct messages" in the channel list, "+" to pick a member; the conversation works like a channel (markdown, attachments, unread counts, delete within an hour).

**Acceptance criteria**
- Given I tap "+" next to Direct messages and pick a member, then our conversation opens, titled with their name; picking them again (from either side) opens the same conversation.
- Only the two members can see the conversation or its messages; the server refuses anyone else's reads, lists and posts.
- Given a new direct message, then the other member is notified ("<Name> · Direct message") whatever their notification setting, and nobody else is.
- Unread counts work for direct messages; they cannot be archived and are never offered as a project's channel.

**Out of scope**
- Group DMs, private channels, starting a DM from a message author, blocking, read receipts

---

### T-030 — Emerald brand theme and softer text fields
- **Phase:** 1a
- **Track:** C
- **Status:** in_review
- **Depends on:** —
- **Architecture:** —

**Description**  
Replace the stub forest-green theme with a deep emerald brand color (`#0F766E`), plain surface app bars, and one soft field style used by every text field.

**Acceptance criteria**
- Buttons, selected tabs, unread badges and links use the emerald; the top bar is plain white (dark gray in dark mode) in both Chat and Projects.
- Text fields are softly filled with rounded corners and no resting outline, and show a thin emerald edge while focused; errors show a red edge.
- The message box (chat and task comments) is pill-shaped with slightly larger text; attach and send sit in line with it, and send stays faded until there is something to send.
- Board status colors and person avatar colors are unchanged.

**Out of scope**
- Custom fonts, app icon and splash screen, a theme picker

---

### T-031 — Web app for iPhone (Home Screen)
- **Phase:** 1a
- **Track:** C
- **Status:** in_review
- **Depends on:** T-006, T-023, T-028
- **Architecture:** §8 Web app

**Description**  
Serve the app on the web so teammates with an iPhone can use it without an Apple developer account: open it in Safari, add it to the Home Screen, and get notifications.

**Acceptance criteria**
- Given the web address, then the app opens, and "Continue with Google" signs in on an iPhone Home Screen web app as well as in a desktop browser; the invite check (T-006) applies as in the phone app.
- The web app never asks for notification permission by itself. Settings shows this device's status: off with a "Turn on" button, on, blocked (how to allow it), or not available (how to add it to the Home Screen on an iPhone).
- Given notifications are on, then pushes arrive while the web app is closed, as in the phone app (T-023, T-028), and tapping one opens its channel or task.
- Pictures and attachments show and upload on the web.
- The Android app is unchanged.

**Out of scope**
- A native iOS build (needs an Apple developer account), offline use, a custom app icon

---

## Phase 1b — PM core (Track P) — parallel with 1a

### T-007 — Create and archive projects
- **Phase:** 1b
- **Track:** P
- **Status:** in_review
- **Depends on:** T-005
- **PRD:** §5.3
- **Architecture:** §4 projects

**Description**  
Members can create/edit projects; archive hides from default lists.

**Acceptance criteria**
- Given an authenticated user, when they create a project with name (and optional description), then it appears in the project list.
- Given a project, when archived, then it no longer appears in the default active list.

**Out of scope**
- Project↔channel link (Track I); templates

---

### T-008 — Epics under projects
- **Phase:** 1b
- **Track:** P
- **Status:** in_review
- **Depends on:** T-007
- **PRD:** §5.3
- **Architecture:** §4 epics

**Description**  
Create/edit epics within a project (title, description, optional color).

**Acceptance criteria**
- Given a project, when a member creates an epic, then it is listed under that project.
- Given an epic, when edited, then changes persist for other members via realtime/refresh.

**Out of scope**
- Epic-level rollup reports

---

### T-009 — Tags create and select
- **Phase:** 1b
- **Track:** P
- **Status:** in_review
- **Depends on:** T-007
- **PRD:** §5.3
- **Architecture:** §4 tags

**Description**  
Project-scoped tags with name + color; multi-select on tasks (task UI may land with T-010).

**Acceptance criteria**
- Given a project, when a member creates a tag, then it is available for selection on tasks in that project.
- Given tags, when assigned to a task, then multiple tags can be selected and persisted.

**Out of scope**
- Team-global tags

---

### T-010 — Tasks CRUD with assignees and epic
- **Phase:** 1b
- **Track:** P
- **Status:** in_review
- **Depends on:** T-008, T-009
- **PRD:** §5.3
- **Architecture:** §4 tasks

**Description**  
Create/edit tasks with title, plain description (markdown rich collab later), optional epic, assignees, tags, and status default `backlog`.

**Acceptance criteria**
- Given a project, when a member creates a task with title, then it is stored with status `backlog`.
- Given a task, when epic, assignees, and tags are set, then those fields persist and are visible to other members.
- Given a task, when opened, then detail shows title, description, epic, assignees, tags, status.

**Out of scope**
- Comments, attachments, mentions; Chat imports

---

### T-011 — Kanban board by status
- **Phase:** 1b
- **Track:** P
- **Status:** in_review
- **Depends on:** T-010
- **PRD:** §5.3, Epic C
- **Architecture:** §4 status enum

**Description**  
Board with columns `backlog`, `ready`, `in_progress`, `in_review`, `done`. Drag-and-drop updates status.

**Acceptance criteria**
- Given project tasks, when the board opens, then tasks appear in the column matching their status.
- Given a drag from one column to another, when dropped, then task status updates and other clients see the move.
- Given refresh, when board reloads, then positions match stored statuses.

**Out of scope**
- Custom columns; WIP limits; auto channel posts (Track I)

---

### T-012 — Task filters (users, tags, assigned to me)
- **Phase:** 1b
- **Track:** P
- **Status:** in_review
- **Depends on:** T-011
- **PRD:** §5.3, Epic C
- **Architecture:** §4 tasks fields

**Description**  
Filter board/list by assignee(s), tag(s), and “assigned to me”; optional epic/status filters if cheap.

**Acceptance criteria**
- Given tasks with varied assignees/tags, when filter by assignee is applied, then only matching tasks show.
- Given tags, when filter by tag is applied, then only tasks with that tag show.
- Given the current user, when “assigned to me” is on, then only tasks including their uid in assigneeIds show.
- Given filters cleared, when viewing board, then all active tasks show again.

**Out of scope**
- Saved filter presets

---

### T-025 — Choose a project's board columns
- **Phase:** 1b
- **Track:** P
- **Status:** in_review
- **Depends on:** T-011
- **Architecture:** §4 projects `columns[]`

**Description**  
From the project menu ("Board columns"), pick which of the five status columns the board shows. Status pickers on the task screens offer only those columns.

**Acceptance criteria**
- Given the project menu, when I turn columns off and save, then the board shows only the chosen columns, in workflow order.
- Given a column that still has tasks, then it cannot be turned off until its tasks are moved (also enforced when saving).
- At least 2 columns stay on; new tasks start in a shown column; a task's status picker offers the shown columns.

**Out of scope**
- Renaming or reordering columns, custom statuses

---

## Phase 2 — Integration (Track I)

### T-019 — Task chip in chat + open task deep link
- **Phase:** 2
- **Track:** I
- **Status:** in_review
- **Depends on:** T-018, T-010
- **PRD:** §5.5, Epic D
- **Architecture:** §8 integration contracts

**Description**  
Render `TaskRef` chips in messages; tap navigates to task detail via router (no Chat→Projects widget imports).

**Acceptance criteria**
- Given a message with `taskRef`, when shown in Chat, then a task chip with title/status is visible.
- Given the chip, when tapped, then task detail opens via `/pm/tasks/:taskId` (or equivalent).
- Given feature folders, when inspected, then Chat does not import PM widgets.

**Out of scope**
- Creating tasks from chat composer polish

---

### T-020 — Board status → channel post
- **Phase:** 2
- **Track:** I
- **Status:** in_review
- **Depends on:** T-011, T-018, T-007
- **PRD:** §5.5, Epic D
- **Architecture:** §7 `onTaskStatusChanged`; §8 `postBoardEventToChannel`

**Description**  
When a task status changes and the project has posting enabled / linked channel, write a board-event message using the integration contract.

**Acceptance criteria**
- Given a project linked to a channel (or explicit post target), when a task moves columns, then a channel message appears with task id/title and status change.
- Given no link and posting disabled, when status changes, then no channel message is created.
- Given PM code, when posting, then it uses integration contract (not Chat widgets).

**Out of scope**
- Fancy notification digests

---

### T-021 — Project ↔ channel link
- **Phase:** 2
- **Track:** I
- **Status:** in_review
- **Depends on:** T-007, T-014
- **PRD:** §5.5, Epic D
- **Architecture:** §4 `projectId` / `channelId`

**Description**  
Allow optional link between a project and a channel; persist both sides’ references; show link affordance in both modes.

**Acceptance criteria**
- Given a project and a channel, when linked, then `projects.channelId` and `channels.projectId` are set consistently.
- Given either side, when opened, then the linked counterpart is visible/navigable.
- Given unlink, when confirmed, then both references clear.

**Out of scope**
- Auto-creating a channel per project (can be a later convenience)

---

## Phase 3 — Rich task collab

### T-013 — Markdown descriptions/comments + attachments + mentions
- **Phase:** 3
- **Track:** P
- **Status:** in_review
- **Depends on:** T-012
- **PRD:** §5.3, Epic E
- **Architecture:** §5 Storage; §7 onMention

**Description**  
Rich task collab: markdown, attachments ≤10 MB, `@mentions` with FCM deep links, comments thread on task.

**Acceptance criteria**
- Given markdown + attachment + mention on a task/comment, when saved, then content renders, file stores, mentioned user can be notified.

**Out of scope**
- Block editor

---

## Later / v2 parking

### T-015 — Standup bot in `#standup`
- **Phase:** 4
- **Track:** S (+ Cloud Functions)
- **Status:** in_review
- **Depends on:** T-005, T-018, T-023
- **PRD:** §5.4.1
- **Architecture:** §7 Standup in `#standup`

**Description**  
Standup at a configurable time on chosen weekdays (daily, weekly or a few days a week). The bot posts **one** message in `#standup` that starts with the date and pings everyone to post their update in one message. After a follow-up delay (default 15 minutes) it tags, in **one** message, everyone who has not posted yet. (Product decision 2026-12-24: ping everyone at once, replacing the earlier one-person-at-a-time, in-progress-only design.)

**Acceptance criteria**
- Given `#standup`, when a member opens the schedule from its header, then they can turn the bot on/off and set the start time, weekdays and follow-up delay; the time zone comes from the phone.
- Given the bot is on, at the start time on a chosen day, then one message appears in `#standup` with the date label shown above it, mentioning every member (each gets a push).
- Given the follow-up delay has passed, when some members have not posted in `#standup` since the kickoff, then one message tags only them (each gets a push); if everyone posted, nothing is sent.
- Given overlapping or late ticks, then a day's standup starts at most once and is followed up at most once; a run more than 60 minutes late is skipped.
- Bot posts cannot be deleted or faked by members.

**Out of scope**
- Summaries, per-person prompts, skipping holidays, more than one schedule per workspace

### T-016 — Meeting reminders
- **Phase:** later
- **Track:** S
- **Status:** v2
- **Depends on:** T-005
- **PRD:** §7

**Description**  
Parked group reminders + FCM.

### v2 list

- Multi-workspace create UI + invites + roles
- Private group channels (one-to-one DMs: T-029)
- Custom status workflows
- Subtasks, story points, sprints, Gantt
- Full offline-first sync
- Notion-style block editor
