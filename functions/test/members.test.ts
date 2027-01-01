import { strict as assert } from "node:assert";
import { test } from "node:test";

import { activeUids, mergeTokens } from "../src/members";

test("only active members with a uid count", () => {
  const uids = activeUids([
    { status: "active", uid: "a" },
    { status: "invited" },
    { status: "invited", uid: "b" },
    { status: "active" },
    { status: "active", uid: "" },
    { status: "active", uid: "c" },
  ]);
  assert.deepEqual([...uids].sort(), ["a", "c"]);
});

test("tokens from the private doc and the old profile field are merged", () => {
  assert.deepEqual(mergeTokens(["t1", "t2"], ["t2", "t3"]), ["t1", "t2", "t3"]);
  assert.deepEqual(mergeTokens(undefined, ["t1", "", 5]), ["t1"]);
  assert.deepEqual(mergeTokens(undefined, null), []);
});
