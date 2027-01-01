#!/usr/bin/env node
// One-time migration to invite-only access (T-006), over the Firestore REST
// API with an OAuth token (no service account key needed):
//
//   GOOGLE_TOKEN=$(gcloud auth print-access-token) \
//     node functions/scripts/migrate-members.mjs --project <id> --admin <email> [--apply]
//
// Without --apply it only prints the plan. With it, it:
//   1. makes everyone who already has a profile (`users/{uid}` with an email
//      and a display name) an active member, so nobody is locked out;
//   2. makes --admin an admin (it must be one of them);
//   3. moves push tokens from `users/{uid}.fcmTokens` to the private
//      `users/{uid}/private/push` doc.
// Existing `members` entries are left as they are. Safe to run again.

const args = process.argv.slice(2);
const opt = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};
const project = opt("--project");
const adminEmail = opt("--admin")?.trim().toLowerCase();
const apply = args.includes("--apply");
const token = process.env.GOOGLE_TOKEN;
if (!project || !adminEmail || !token) {
  console.error("Usage: GOOGLE_TOKEN=... node migrate-members.mjs --project <id> --admin <email> [--apply]");
  process.exit(2);
}

const base = `https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents`;
const headers = {
  Authorization: `Bearer ${token}`,
  "x-goog-user-project": project,
  "Content-Type": "application/json",
};

async function call(method, url, body) {
  const res = await fetch(url, { method, headers, body: body && JSON.stringify(body) });
  if (!res.ok) throw new Error(`${method} ${url}: ${res.status} ${await res.text()}`);
  return res.json();
}

async function list(collection) {
  const docs = [];
  let pageToken = "";
  do {
    const page = await call(
      "GET",
      `${base}/${collection}?pageSize=300${pageToken ? `&pageToken=${pageToken}` : ""}`,
    );
    docs.push(...(page.documents ?? []));
    pageToken = page.nextPageToken ?? "";
  } while (pageToken);
  return docs;
}

const idOf = (doc) => doc.name.split("/").pop();
const str = (f) => f?.stringValue;
const arr = (f) => (f?.arrayValue?.values ?? []).map((v) => v.stringValue).filter(Boolean);

const users = await list("users");
const members = new Map((await list("members")).map((d) => [idOf(d), d]));

const plan = [];
for (const u of users) {
  const uid = idOf(u);
  const email = str(u.fields?.email)?.trim().toLowerCase();
  const name = str(u.fields?.displayName)?.trim();
  const tokens = arr(u.fields?.fcmTokens);
  plan.push({ uid, email, name, tokens, existing: email ? members.get(email) : undefined });
}

console.log(`${apply ? "Applying" : "Plan (dry run, add --apply to write)"} for ${project}:`);
for (const p of plan) {
  const role = p.email === adminEmail ? "admin" : "member";
  const what = !p.email || !p.name
    ? "skip (no email or name)"
    : p.existing
      ? `already listed (${str(p.existing.fields?.status)}, ${str(p.existing.fields?.role)})`
      : `add as active ${role}`;
  console.log(`- ${p.name ?? "(no name)"} <${p.email ?? "no email"}> ${p.uid}: ${what}${p.tokens.length ? `; move ${p.tokens.length} push token(s)` : ""}`);
}
const joinable = plan.filter((p) => p.email && p.name);
if (!joinable.some((p) => p.email === adminEmail) && !members.has(adminEmail)) {
  console.error(`\n${adminEmail} has no profile yet. Sign in to the app with it once, then run this again.`);
  process.exit(1);
}
if (!apply) process.exit(0);

const now = new Date().toISOString();
for (const p of plan) {
  if (p.email && p.name && !p.existing) {
    const role = p.email === adminEmail ? "admin" : "member";
    // currentDocument.exists=false: never overwrite an entry made meanwhile.
    await call("PATCH", `${base}/members/${encodeURIComponent(p.email)}?currentDocument.exists=false`, {
      fields: {
        email: { stringValue: p.email },
        role: { stringValue: role },
        status: { stringValue: "active" },
        uid: { stringValue: p.uid },
        joinedAt: { timestampValue: now },
        migratedAt: { timestampValue: now },
      },
    });
  }
  if (p.tokens.length) {
    await call("POST", `${base.replace(/\/documents$/, "")}/documents:commit`, {
      writes: [
        {
          transform: {
            document: `projects/${project}/databases/(default)/documents/users/${p.uid}/private/push`,
            fieldTransforms: [
              { fieldPath: "fcmTokens", appendMissingElements: { values: p.tokens.map((t) => ({ stringValue: t })) } },
            ],
          },
        },
        {
          transform: {
            document: `projects/${project}/databases/(default)/documents/users/${p.uid}`,
            fieldTransforms: [
              { fieldPath: "fcmTokens", removeAllFromArray: { values: p.tokens.map((t) => ({ stringValue: t })) } },
            ],
          },
        },
      ],
    });
  }
}
// The listed admin must really be an admin, even if already listed.
const adminDoc = members.get(adminEmail);
if (adminDoc && str(adminDoc.fields?.role) !== "admin") {
  await call("PATCH", `${base}/members/${encodeURIComponent(adminEmail)}?updateMask.fieldPaths=role`, {
    fields: { role: { stringValue: "admin" } },
  });
}
console.log("Done.");
