import { strict as assert } from "node:assert";
import { test } from "node:test";

import { cleanupFor } from "../src/deletion";

test("cleanupFor collects ids and only paths inside the message folder", () => {
  const result = cleanupFor("c1", "m1", {
    attachmentIds: ["a1", "a2", "a1", 5],
    attachments: [
      { storagePath: "channels/c1/m1/a1/photo.png" },
      { storagePath: "channels/c1/m1/a2/doc.pdf" },
      { storagePath: "channels/c1/other/a3/x.png" },
      { storagePath: "channels/c1/m1/../other/x.png" },
      { name: "no path" },
      null,
    ],
  });
  assert.deepEqual(result, {
    attachmentIds: ["a1", "a2"],
    storagePaths: ["channels/c1/m1/a1/photo.png", "channels/c1/m1/a2/doc.pdf"],
  });
});

test("cleanupFor handles text-only messages", () => {
  assert.deepEqual(cleanupFor("c1", "m1", { bodyMd: "hi" }), {
    attachmentIds: [],
    storagePaths: [],
  });
});
