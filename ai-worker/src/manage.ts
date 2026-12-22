// "Kelola manual" (admins only): uploads manual PDFs (and APL sheets, .xlsx)
// into R2 inbox/ and asks
// the GitHub workflow "Build manual" (tools/server_build.py) to build them.
// The Worker never opens a PDF: it only stores what the browser sends and
// writes the job; the build, checks and publishing happen in GitHub Actions.
//
//   POST /admin/manual/upload/start    {job?, file} -> {job, key, upload_id}
//   POST /admin/manual/upload/part     ?key&upload_id&n, body = one chunk -> {etag}
//   POST /admin/manual/upload/done     {key, upload_id, parts: [{n, etag}]}
//   POST /admin/manual/upload/abort    {key, upload_id}
//   POST /admin/manual/job             {job, unit, section, kelompok, apl?, actions} -> starts a build
//                                      (apl: unit is an APL model folder, actions name .xlsx sheets)
//   POST /admin/manual/retry           {job}: queues a failed job again
//   POST /admin/manual/status          {} -> the latest builds, newest first
//   POST /admin/manual/trash           {} -> manuals replaced or deleted (30 days)
//   POST /admin/manual/restore         {key}: puts a trashed manual back
//   POST /admin/manual/settings        {unit} -> {spek_hapus}
//
// Uploads go in parts because a Worker takes at most 100 MB per request and
// a Shop Manual can be bigger. job.json is written last: the build only
// takes jobs whose job.json exists, so a half-finished upload is never built.

import { requireAdmin, type AuthEnv } from "./auth";
import { cleanActions, cleanPath, INBOX, JOB_ID, jobSummary, newJobId, UNIT_NAME } from "./manage-rules.ts";
import { json, readBody } from "./quiz.ts";

export interface ManageEnv extends AuthEnv {
  BUCKET: R2Bucket;
  /// GitHub token allowed to start workflows of GITHUB_REPO (secret).
  MANUAL_BUILD_TOKEN?: string;
  /// "owner/name" of the repository with the "Build manual" workflow.
  GITHUB_REPO?: string;
}

const STATUS = "build-status/";
const TRASH = "trash/";
const LATEST = 30;

/// Starts the "Build manual" workflow; false when it could not be started
/// (the job still waits in inbox/ and the next build takes it).
async function startBuild(env: ManageEnv): Promise<boolean> {
  if (!env.MANUAL_BUILD_TOKEN || !env.GITHUB_REPO) return false;
  const response = await fetch(`https://api.github.com/repos/${env.GITHUB_REPO}/dispatches`, {
    method: "POST",
    headers: {
      authorization: `Bearer ${env.MANUAL_BUILD_TOKEN}`,
      accept: "application/vnd.github+json",
      "user-agent": "MyManual-server",
    },
    body: JSON.stringify({ event_type: "manual-build" }),
  });
  if (!response.ok) console.error("manual-build dispatch", response.status, await response.text());
  return response.ok;
}

interface JobSpec { unit: string; apl: boolean; by: string; summary: string }

const XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
const isSheet = (name: string) => name.toLowerCase().endsWith(".xlsx");

/// The same shape tools/server_build.py writes (set_status).
async function writeStatus(env: ManageEnv, job: string, spec: JobSpec, state: string) {
  await env.BUCKET.put(`${STATUS}${job}.json`, JSON.stringify({
    job, ...spec, state, message: "", updated_at: new Date().toISOString(),
  }), { httpMetadata: { contentType: "application/json" } });
}

async function readJson<T>(env: ManageEnv, key: string): Promise<T | null> {
  const object = await env.BUCKET.get(key);
  return object ? ((await object.json()) as T) : null;
}

/// Every key under prefix (R2 lists 1,000 at a time).
async function listAll(env: ManageEnv, prefix: string): Promise<R2Object[]> {
  const found: R2Object[] = [];
  let cursor: string | undefined;
  do {
    const page = await env.BUCKET.list({ prefix, cursor, include: ["customMetadata"] });
    found.push(...page.objects);
    cursor = page.truncated ? page.cursor : undefined;
  } while (cursor);
  return found;
}

async function uploadStart(env: ManageEnv, b: Record<string, unknown>) {
  const job = b.job ? String(b.job) : newJobId();
  if (!JOB_ID.test(job)) return json({ error: "bad_request", message: "Permintaan upload tidak valid" }, 400);
  const file = String(b.file ?? "");
  const sheet = isSheet(file);
  if (!cleanPath(file, sheet)) return json({ error: "bad_request", message: "Hanya file PDF atau Excel (.xlsx)" }, 400);
  const key = `${INBOX}${job}/${crypto.randomUUID().slice(0, 8)}${sheet ? ".xlsx" : ".pdf"}`;
  const contentType = sheet ? XLSX : "application/pdf";
  const upload = await env.BUCKET.createMultipartUpload(key, { httpMetadata: { contentType } });
  return json({ job, key, upload_id: upload.uploadId });
}

const inboxKey = (key: unknown) => {
  const k = String(key ?? "");
  return k.startsWith(INBOX) && (k.endsWith(".pdf") || k.endsWith(".xlsx")) && !k.includes("..") ? k : null;
};

async function uploadPart(env: ManageEnv, request: Request) {
  const q = new URL(request.url).searchParams;
  const key = inboxKey(q.get("key"));
  const n = Number(q.get("n"));
  if (!key || !q.get("upload_id") || !Number.isInteger(n) || n < 1 || !request.body) {
    return json({ error: "bad_request" }, 400);
  }
  const part = await env.BUCKET.resumeMultipartUpload(key, q.get("upload_id")!).uploadPart(n, request.body);
  return json({ etag: part.etag });
}

async function uploadDone(env: ManageEnv, b: Record<string, unknown>) {
  const key = inboxKey(b.key);
  if (!key || !Array.isArray(b.parts)) return json({ error: "bad_request" }, 400);
  const parts = (b.parts as { n: number; etag: string }[]).map((p) => ({ partNumber: Number(p.n), etag: String(p.etag) }));
  await env.BUCKET.resumeMultipartUpload(key, String(b.upload_id)).complete(parts);
  return json({ ok: true });
}

async function uploadAbort(env: ManageEnv, b: Record<string, unknown>) {
  const key = inboxKey(b.key);
  if (!key) return json({ error: "bad_request" }, 400);
  await env.BUCKET.resumeMultipartUpload(key, String(b.upload_id)).abort();
  return json({ ok: true });
}

/// Writes job.json (last, see the top), queues it and starts a build.
async function createJob(env: ManageEnv, b: Record<string, unknown>, by: string, restored = false) {
  const job = String(b.job ?? "");
  const apl = b.apl === true;
  // build_apl names a model by its folder in capitals (PC210).
  const unit = apl ? String(b.unit ?? "").trim().toUpperCase() : String(b.unit ?? "").trim();
  if (!JOB_ID.test(job) || !UNIT_NAME.test(unit)) {
    return json({ error: "bad_request", message: apl ? "Nama model tidak valid" : "Nama unit tidak valid" }, 400);
  }
  const actions = cleanActions(job, b.actions ?? [], apl);
  if (typeof actions === "string") return json({ error: "bad_request", message: actions }, 400);
  for (const a of actions) {
    if (a.op === "put" && !(await env.BUCKET.head(a.object))) {
      return json({ error: "bad_request", message: `Upload ${a.path} belum selesai` }, 400);
    }
  }
  const spec = {
    unit,
    section: String(b.section ?? "TRACK").trim().toUpperCase(),
    kelompok: apl ? "" : String(b.kelompok ?? "").trim().toUpperCase(),
    apl,
    by,
    summary: jobSummary(actions, restored),
    actions,
  };
  await env.BUCKET.put(`${INBOX}${job}/job.json`, JSON.stringify(spec), { httpMetadata: { contentType: "application/json" } });
  await writeStatus(env, job, { unit, apl, by, summary: spec.summary }, "queued");
  return json({ job, started: await startBuild(env) });
}

async function retry(env: ManageEnv, b: Record<string, unknown>, by: string) {
  const job = String(b.job ?? "");
  const spec = JOB_ID.test(job) ? await readJson<JobSpec>(env, `${INBOX}${job}/job.json`) : null;
  if (!spec) return json({ error: "not_found", message: "File upload sudah kedaluwarsa, upload ulang" }, 404);
  await writeStatus(env, job, { unit: spec.unit, apl: spec.apl ?? false, by, summary: spec.summary ?? "" }, "queued");
  return json({ job, started: await startBuild(env) });
}

/// The latest builds, newest first: the Proses server column and Riwayat.
async function status(env: ManageEnv) {
  const objects = (await listAll(env, STATUS)).sort((a, b) => b.key.localeCompare(a.key)).slice(0, LATEST);
  const builds = await Promise.all(objects.map((o) => readJson<Record<string, unknown>>(env, o.key)));
  return json({ builds: builds.filter(Boolean) });
}

/// Trashed manuals and APL sheets with where they came from (written by server_build.py).
async function trash(env: ManageEnv) {
  const items = (await listAll(env, TRASH)).map((o) => ({
    key: o.key,
    size: o.size,
    date: o.key.split("/")[1],
    unit: o.customMetadata?.unit ?? "",
    apl: o.customMetadata?.apl === "1",
    path: o.customMetadata?.source_path ?? "",
  }));
  return json({ items: items.sort((a, b) => b.key.localeCompare(a.key)) });
}

/// Copies a trashed manual (or sheet) into a new job that puts it back where it was.
async function restore(env: ManageEnv, b: Record<string, unknown>, by: string) {
  const key = String(b.key ?? "");
  const object = key.startsWith(TRASH) ? await env.BUCKET.get(key) : null;
  const m = object?.customMetadata ?? {};
  const apl = m.apl === "1";
  if (!object || !m.unit || !cleanPath(m.source_path, apl)) {
    return json({ error: "not_found", message: "Lokasi asal file tidak tercatat" }, 404);
  }
  const job = newJobId();
  const target = `${INBOX}${job}/restore${apl ? ".xlsx" : ".pdf"}`;
  const { readable, writable } = new FixedLengthStream(object.size);
  object.body.pipeTo(writable);
  await env.BUCKET.put(target, readable, { httpMetadata: { contentType: apl ? XLSX : "application/pdf" } });
  return createJob(env, {
    job, unit: m.unit, section: m.section, kelompok: m.kelompok, apl,
    actions: [{ op: "put", path: m.source_path, object: target }],
  }, by, true);
}

/// A unit's spek-hapus.txt (Sembunyikan dari Standar). Looked up by unit
/// name because the folder above it (section, kelompok) is spelled as it
/// was on the PC that moved it to the server.
async function settings(env: ManageEnv, b: Record<string, unknown>) {
  const unit = String(b.unit ?? "").toLowerCase();
  const key = (await listAll(env, "source/"))
    .map((o) => o.key)
    .find((k) => k.toLowerCase().endsWith(`/${unit}/spek-hapus.txt`));
  const object = key ? await env.BUCKET.get(key) : null;
  return json({ spek_hapus: object ? await object.text() : "" });
}

/// Handles /admin/manual/*; null for other paths.
export async function handleManage(request: Request, env: ManageEnv, path: string): Promise<Response | null> {
  if (!path.startsWith("/admin/manual/")) return null;
  if (request.method !== "POST") return json({ error: "not_found" }, 404);
  const auth = await requireAdmin(env, request);
  if (auth.error) return auth.error;
  // Riwayat shows who asked; the name reads better than the NRP.
  const by = auth.session.nm || auth.session.n;
  if (path === "/admin/manual/upload/part") return uploadPart(env, request);
  const b = (await readBody(request)) ?? {};
  switch (path) {
    case "/admin/manual/upload/start": return uploadStart(env, b);
    case "/admin/manual/upload/done": return uploadDone(env, b);
    case "/admin/manual/upload/abort": return uploadAbort(env, b);
    case "/admin/manual/job": return createJob(env, b, by);
    case "/admin/manual/retry": return retry(env, b, by);
    case "/admin/manual/status": return status(env);
    case "/admin/manual/trash": return trash(env);
    case "/admin/manual/restore": return restore(env, b, by);
    case "/admin/manual/settings": return settings(env, b);
  }
  return json({ error: "not_found" }, 404);
}
