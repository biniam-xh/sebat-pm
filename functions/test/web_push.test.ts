import { strict as assert } from "node:assert";
import { test } from "node:test";

import { webAppLink } from "../src/web_push";

test("a chat push opens its channel in the web app", () => {
  assert.equal(
    webAppLink("demo", { channelId: "default_general", messageId: "m1" }),
    "https://demo.firebaseapp.com/?channel=default_general",
  );
});

test("a task push opens the task, even when it names a channel", () => {
  assert.equal(
    webAppLink("demo", { projectId: "p 1", taskId: "t1", channelId: "c" }),
    "https://demo.firebaseapp.com/?project=p+1&task=t1",
  );
});

test("a push with nothing to open opens the app", () => {
  assert.equal(webAppLink("demo", {}), "https://demo.firebaseapp.com/");
});
