// Checks for Kelola manual requests (src/manage.ts), kept apart so they are
// tested without Cloudflare: the job ids and the changes a job may ask for,
// in the shape tools/server_build.py reads.

export const INBOX = "inbox/";

export type Action =
  // password: a PDF locked by its author, opened only to build the search
  // index (server_build.py); the PDF stays locked.
  | { op: "put"; path: string; object: string; password?: string }
  | { op: "delete"; path: string }
  | { op: "settings"; spek_hapus?: string; name?: string };

/// A new job id: sorts by time, like the build expects (oldest first).
export function newJobId(now = Date.now()): string {
  const stamp = new Date(now).toISOString().replace(/[-:T]/g, "").slice(0, 14);
  return `${stamp}-${crypto.randomUUID().slice(0, 6)}`;
}

export const JOB_ID = /^\d{14}-[0-9a-f]{6}$/;

/// A unit folder name: starts with a letter or digit, so "." and ".."
/// can never name a folder above the unit.
export const UNIT_NAME = /^[A-Za-z0-9][\w .&()+-]{0,59}$/;

/// A PDF path inside a unit folder ("Shop Manual.pdf", "Diagram/Wiring.pdf"),
/// or an APL sheet's name in its model folder ("E5138 APL PC210.xlsx");
/// null when it would leave the folder or is another kind of file.
export function cleanPath(path: unknown, apl = false): string | null {
  const p = String(path ?? "").trim().replace(/\\/g, "/");
  const parts = p.split("/");
  if (!p.toLowerCase().endsWith(apl ? ".xlsx" : ".pdf") || p.startsWith("/")) return null;
  if (parts.some((part) => !part.trim() || part === "." || part === "..")) return null;
  if (apl && parts.length > 1) return null;
  return p;
}

/// The actions of a job as the build reads them; a message when one is wrong.
/// An APL job only puts and deletes sheets.
export function cleanActions(job: string, raw: unknown, apl = false): Action[] | string {
  if (!Array.isArray(raw) || raw.length > 200) return "Daftar perubahan tidak valid";
  const actions: Action[] = [];
  for (const a of raw as Record<string, unknown>[]) {
    if (a?.op === "settings" && !apl) {
      actions.push({
        op: "settings",
        ...(typeof a.spek_hapus === "string" ? { spek_hapus: a.spek_hapus.slice(0, 20_000) } : {}),
        ...(typeof a.name === "string" && a.name.trim() ? { name: a.name.trim().slice(0, 60) } : {}),
      });
      continue;
    }
    const path = cleanPath(a?.path, apl);
    if (!path) return `Nama file tidak valid: ${String(a?.path ?? "")}`;
    if (a?.op === "delete") actions.push({ op: "delete", path });
    else if (a?.op === "put" && String(a.object ?? "").startsWith(`${INBOX}${job}/`)) {
      const password = typeof a.password === "string" && !apl ? a.password.slice(0, 200) : "";
      actions.push({ op: "put", path, object: String(a.object), ...(password ? { password } : {}) });
    } else return "Perubahan tidak dikenal";
  }
  return actions;
}

/// One line for Riwayat: what a job asked ("Upload SM PC1250.pdf",
/// "Upload 3 file, hapus 1 file", "Bangun ulang unit").
export function jobSummary(actions: Action[], restored = false): string {
  const name = (a: Action) => ("path" in a ? a.path.split("/").pop()! : "");
  const describe = (op: "put" | "delete", verb: string) => {
    const list = actions.filter((a) => a.op === op);
    if (list.length === 0) return null;
    return list.length === 1 ? `${verb} ${name(list[0])}` : `${verb} ${list.length} file`;
  };
  const parts = [
    describe("put", restored ? "Pulihkan" : "Upload"),
    describe("delete", "Hapus"),
    actions.some((a) => a.op === "settings") ? "Ubah pengaturan" : null,
  ].filter(Boolean) as string[];
  if (parts.length === 0) return "Bangun ulang unit";
  return parts.map((p, i) => (i === 0 ? p : p.charAt(0).toLowerCase() + p.slice(1))).join(", ");
}
