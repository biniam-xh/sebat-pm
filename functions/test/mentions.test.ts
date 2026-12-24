import { strict as assert } from "node:assert";
import { test } from "node:test";

import {
  MAX_MENTIONS,
  isDeadTokenError,
  previewText,
  recipientsFor,
  taskTitleFor,
  titleFor,
  tokensByUser,
} from "../src/mentions";

test("recipients exclude the author, dedupe, ignore junk, and cap", () => {
  assert.deepEqual(recipientsFor(["a", "b", "a", "me", "", 3], "me"), ["a", "b"]);
  assert.deepEqual(recipientsFor(undefined, "me"), []);
  assert.deepEqual(recipientsFor(["me"], "me"), []);
  const many = Array.from({ length: 30 }, (_, i) => `u${i}`);
  assert.equal(recipientsFor(many, "me").length, MAX_MENTIONS);
});

test("preview shows mentions as @Name and strips markdown", () => {
  assert.equal(
    previewText("Hey [@Biniam T](mention:uid1), **ship** it [docs](https://x.y)"),
    "Hey @Biniam T, ship it docs",
  );
  assert.equal(previewText("", 2), "Sent an attachment");
  assert.equal(previewText(null), "");
  const long = previewText("x".repeat(500));
  assert.equal(long.length, 120);
  assert.ok(long.endsWith("…"));
});

test("title names the author and channel, with fallbacks", () => {
  assert.equal(titleFor("Mia", "general"), "Mia mentioned you in #general");
  assert.equal(titleFor("  ", undefined), "Someone mentioned you");
});

test("tokens are unique and keep their owner", () => {
  assert.deepEqual(
    tokensByUser([
      { uid: "a", fcmTokens: ["t1", "t2"] },
      { uid: "b", fcmTokens: ["t2", "t3", 5] },
      { uid: "c", fcmTokens: undefined },
    ]),
    [
      { uid: "a", token: "t1" },
      { uid: "a", token: "t2" },
      { uid: "b", token: "t3" },
    ],
  );
});

test("dead-token detection", () => {
  assert.ok(isDeadTokenError("messaging/registration-token-not-registered"));
  assert.ok(!isDeadTokenError("messaging/internal-error"));
  assert.ok(!isDeadTokenError(undefined));
});

test("task title names the author and task, trimmed, with fallbacks", () => {
  assert.equal(taskTitleFor("Mia", "Fix login"), "Mia mentioned you on “Fix login”");
  assert.equal(taskTitleFor("", ""), "Someone mentioned you on a task");
  assert.equal(
    taskTitleFor("Mia", "x".repeat(80)),
    `Mia mentioned you on “${"x".repeat(59)}…”`,
  );
});
