import { strict as assert } from "node:assert";
import { test } from "node:test";

import {
  AudienceUser,
  chunks,
  directRecipients,
  directTitleFor,
  messageAudience,
  messageTitleFor,
  notifyLevelOf,
} from "../src/audience";

const users: AudienceUser[] = [
  { uid: "me", level: "all" },
  { uid: "ana", level: "all" },
  { uid: "bo", level: "mentions" },
  { uid: "cy", level: "all" },
];

test("unset or unknown levels mean all messages", () => {
  assert.equal(notifyLevelOf(undefined), "all");
  assert.equal(notifyLevelOf("loud"), "all");
  assert.equal(notifyLevelOf("all"), "all");
  assert.equal(notifyLevelOf("mentions"), "mentions");
});

test("a member's message reaches all-messages members, not the author or the tagged", () => {
  assert.deepEqual(
    messageAudience({ authorId: "me", kind: "member", mentioned: ["cy"], users }),
    ["ana"],
  );
});

test("mentions-only members still hear board updates", () => {
  assert.deepEqual(
    messageAudience({ authorId: "me", kind: "board", mentioned: [], users }),
    ["ana", "bo", "cy"],
  );
});

test("standup posts reach only the people they tag", () => {
  assert.deepEqual(
    messageAudience({ authorId: "standup-bot", kind: "standup", mentioned: ["ana"], users }),
    [],
  );
});

test("duplicate user rows notify once", () => {
  assert.deepEqual(
    messageAudience({
      authorId: "me",
      kind: "member",
      mentioned: [],
      users: [...users, { uid: "ana", level: "all" }, { uid: "", level: "all" }],
    }),
    ["ana", "cy"],
  );
});

test("titles name the author and channel", () => {
  assert.equal(messageTitleFor("Ana", "general"), "Ana in #general");
  assert.equal(messageTitleFor("  ", "general"), "Someone in #general");
  assert.equal(messageTitleFor("Ana", undefined), "Ana");
});

test("tokens are sent in FCM-sized batches", () => {
  const xs = Array.from({ length: 1001 }, (_, i) => i);
  assert.deepEqual(chunks(xs).map((c) => c.length), [500, 500, 1]);
  assert.deepEqual(chunks([]), []);
});

test("a direct message notifies only its other member", () => {
  assert.deepEqual(directRecipients(["ana", "me"], "me"), ["ana"]);
  assert.deepEqual(directRecipients(["ana", "ana", "", 3], "me"), ["ana"]);
  assert.deepEqual(directRecipients(undefined, "me"), []);
  assert.equal(directTitleFor("Ana"), "Ana · Direct message");
  assert.equal(directTitleFor(null), "Someone · Direct message");
});
