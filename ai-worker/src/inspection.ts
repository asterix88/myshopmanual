// Daily Inspection Monitoring: the admin's Google Sheet "MASTER DATA
// MONITORING DAILY INSPECTION", read and written for the app through the
// robot account (google.ts). Every call needs the NRP login; an NRP sees
// only the tabs of its sections (admins see all three).
//
//   GET  /inspection          the findings of the caller's sections, the
//                             unit population (POP UNIT) and leader names
//   POST /inspection/action   {section, row, unit, problem, action}: writes
//                             ACTION (the sheet's STATUS formula then says
//                             CLOSE; an empty action makes it OPEN again)
//   POST /inspection/add      {id, section, unit, model, hm, date, leader,
//                             problems: [...]}: new rows, one per problem
//   POST /inspection/problem  {section, row, unit, problem, text}: a new
//                             PROBLEM text for an OPEN finding; Mekanik daily
//                             and admins only (GET says can_edit)
//   POST /inspection/schedule {schedule: {TRACK: [7 days of units], ...}}:
//                             the daily schedule from jadwal.xlsx, with the
//                             admin code instead of a login
//                             (tools/upload_jadwal.py; inspection-schedule.ts)
//
// Sheet layout (each "INSPECTION <SECTION> OPEN 2026" tab): header in row
// 3, data from row 5, columns B..Q = No, NO CASE, NAME INSPECTOR, NAME
// LEADER, CODE UNIT, MODEL UNIT, HM, DATE, PROBLEM, ACTION, REMARK, STATUS,
// NUMBER WO, ETA PLAN SERVICE, (empty), SECTION; T3 = last update. Rows
// below the data already hold the No, REMARK, STATUS and SECTION formulas,
// so a new finding goes into the first row with no unit and no problem.
// "POP UNIT AMM-SBS": data from row 8, CODE UNIT in C, MODEL UNIT in G,
// SECTION in R.

import { allowedOf, editsInspection, requireSession, type AuthEnv, type Session } from "./auth";
import { appsScriptSheets, googleSheets, parseServiceAccount, SheetsError, type Sheets } from "./google";
import {
  addFindings,
  checkHealth,
  HEALTH_KEY,
  inspectorOf,
  messageOf,
  readAll,
  SECTIONS,
  writeAction,
  writeProblem,
  type Ctx,
  type Fail,
  type Health,
} from "./inspection-sheet";
import { cleanSchedule, SCHEDULE_KEY, scheduleFor, type Schedule } from "./inspection-schedule";
import { json, readBody } from "./quiz";

export interface InspectionEnv extends AuthEnv {
  /// The sheet's Apps Script Web App and its secret code (secrets; see
  /// google.ts and tools/daily-inspection.gs).
  SHEET_SCRIPT_URL?: string;
  SHEET_SCRIPT_KEY?: string;
  /// Or a Google Cloud service account's JSON key (secret; see google.ts).
  GOOGLE_SERVICE_ACCOUNT?: string;
  INSPECTION_SHEET_ID: string;
  /// Tab name with {SECTION} in it, e.g. "INSPECTION {SECTION} OPEN 2026".
  INSPECTION_TAB: string;
}

/// The sections of [s] that have a tab; all three for admins.
export function inspectionSections(s: Session): string[] {
  const allowed = allowedOf(s);
  return allowed === null ? [...SECTIONS] : SECTIONS.filter((x) => allowed.includes(x));
}

export function sheetsOf(env: InspectionEnv): Sheets | null {
  if (env.SHEET_SCRIPT_URL && env.SHEET_SCRIPT_KEY) return appsScriptSheets(env.SHEET_SCRIPT_URL, env.SHEET_SCRIPT_KEY);
  const account = parseServiceAccount(env.GOOGLE_SERVICE_ACCOUNT);
  return account ? googleSheets(account, env.INSPECTION_SHEET_ID) : null;
}

/// Nightly: checks the robot's access (index.ts calls it from the cron).
export async function scheduledInspection(env: InspectionEnv): Promise<void> {
  const sheets = sheetsOf(env);
  if (!sheets) return;
  const health = await checkHealth({ sheets, tab: env.INSPECTION_TAB, kv: env.AUTH });
  console.log("inspection health", JSON.stringify(health));
}

/// Handles /inspection*; null for other paths. [make] is replaced in tests.
export async function handleInspection(
  request: Request,
  env: InspectionEnv,
  path: string,
  make: (env: InspectionEnv) => Sheets | null = sheetsOf,
): Promise<Response | null> {
  if (path !== "/inspection" && !path.startsWith("/inspection/")) return null;
  if (path === "/inspection/schedule") return uploadSchedule(request, env);
  const auth = await requireSession(env, request);
  if (auth.error) return auth.error;
  const s = auth.session;
  const sections = inspectionSections(s);
  if (!sections.length) {
    return json({ error: "section", message: "Daily Inspection hanya untuk section Track, Wheel dan Support." }, 403);
  }
  const sheets = make(env);
  if (!sheets) return json({ error: "setup", message: "Daily Inspection belum disiapkan admin" }, 503);
  const ctx: Ctx = { sheets, tab: env.INSPECTION_TAB, kv: env.AUTH };
  const sheetUrl = `https://docs.google.com/spreadsheets/d/${env.INSPECTION_SHEET_ID}/edit`;
  try {
    if (request.method === "GET" && path === "/inspection") {
      const { tabs, pop } = await readAll(ctx, sections);
      // The sheet was just read: an old failure (from before a fix, e.g. a
      // wrong code) is over, so it is cleared instead of waiting for the
      // nightly check.
      const health = (await env.AUTH.get(HEALTH_KEY, "json")) as Health | null;
      if (health && !health.ok) await env.AUTH.delete(HEALTH_KEY);
      return json({
        sections,
        sheet_url: sheetUrl,
        inspector: inspectorOf(s),
        can_edit: await editsInspection(env, s.n),
        tabs,
        schedule: scheduleFor((await env.AUTH.get(SCHEDULE_KEY, "json")) as Schedule | null, sections),
        pop: pop.map((u) => [u.unit, u.model, u.section]),
      });
    }
    if (request.method !== "POST") return json({ error: "method" }, 405);
    const b = await readBody(request);
    if (!b) return json({ error: "bad_request" }, 400);
    const section = String(b.section ?? "").toUpperCase();
    if (!sections.includes(section)) {
      return json({ error: "section", message: `NRP ini tidak punya akses ke section ${section || "-"}.` }, 403);
    }
    let result: Record<string, unknown> | Fail;
    if (path === "/inspection/action") {
      result = await writeAction(ctx, {
        section,
        row: Number(b.row) || 0,
        unit: String(b.unit ?? ""),
        problem: String(b.problem ?? ""),
        action: String(b.action ?? ""),
      });
    } else if (path === "/inspection/add") {
      // A queued add sent twice (the answer got lost) is written once.
      const id = String(b.id ?? "").slice(0, 64);
      const doneKey = id ? `inspection:add:${s.n}:${id}` : "";
      const done = doneKey ? await env.AUTH.get(doneKey) : null;
      if (done) return json(JSON.parse(done));
      result = await addFindings(ctx, {
        section,
        unit: String(b.unit ?? ""),
        model: String(b.model ?? ""),
        hm: String(b.hm ?? ""),
        date: String(b.date ?? ""),
        leader: String(b.leader ?? ""),
        problems: Array.isArray(b.problems) ? b.problems.map((p) => String(p ?? "")) : [],
        inspector: inspectorOf(s),
      });
      if (doneKey && !("error" in result)) {
        await env.AUTH.put(doneKey, JSON.stringify(result), { expirationTtl: 7 * 86400 });
      }
    } else if (path === "/inspection/problem") {
      if (!(await editsInspection(env, s.n))) {
        return json({ error: "forbidden", message: "Edit temuan khusus Mekanik daily." }, 403);
      }
      result = await writeProblem(ctx, {
        section,
        row: Number(b.row) || 0,
        unit: String(b.unit ?? ""),
        problem: String(b.problem ?? ""),
        text: String(b.text ?? ""),
        editor: `${inspectorOf(s)} (${s.n})`,
      });
    } else {
      return json({ error: "not_found" }, 404);
    }
    if ("error" in result) return json({ error: result.error, message: result.message }, result.status as number);
    return json(result);
  } catch (e) {
    console.log("inspection failed", path, String(e));
    if (e instanceof SheetsError && (e.status === 403 || e.status === 404)) {
      await env.AUTH.put(HEALTH_KEY, JSON.stringify({ ok: false, at: Date.now(), message: messageOf(e) }));
    }
    return json({ error: "sheet", message: `Sheet tidak bisa dibuka sekarang. ${messageOf(e)}` }, 502);
  }
}

/// Replaces the daily schedule with the one in Anas's jadwal.xlsx.
async function uploadSchedule(request: Request, env: InspectionEnv): Promise<Response> {
  const code = (request.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!env.OWNER_CODE || code !== env.OWNER_CODE.trim()) {
    return json({ error: "unauthorized", message: "Kode admin salah." }, 401);
  }
  if (request.method !== "POST") return json({ error: "method" }, 405);
  const b = await readBody(request);
  const cleaned = cleanSchedule(b?.schedule);
  if ("error" in cleaned) return json({ error: "bad_request", message: cleaned.error }, 400);
  await env.AUTH.put(SCHEDULE_KEY, JSON.stringify(cleaned.schedule));
  const units = Object.fromEntries(
    Object.entries(cleaned.schedule).map(([s, days]) => [s, new Set(days.flat()).size]),
  );
  return json({ ok: true, units, problems: cleaned.problems });
}
