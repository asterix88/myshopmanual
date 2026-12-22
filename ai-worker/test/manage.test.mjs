// Kelola manual: what a job may ask the server build to do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { cleanActions, cleanPath, JOB_ID, jobSummary, newJobId, UNIT_NAME } from "../src/manage-rules.ts";

test("job ids sort by time", () => {
  const a = newJobId(Date.UTC(2026, 11, 21, 9, 0, 0));
  const b = newJobId(Date.UTC(2026, 11, 21, 9, 0, 1));
  assert.match(a, JOB_ID);
  assert.ok(a.slice(0, 14) < b.slice(0, 14));
  assert.equal(a.slice(0, 14), "20261221090000");
});

test("paths stay inside the unit folder", () => {
  assert.equal(cleanPath("SM PC1250.pdf"), "SM PC1250.pdf");
  assert.equal(cleanPath("Diagram\\Wiring.PDF"), "Diagram/Wiring.PDF");
  for (const bad of ["../x.pdf", "/x.pdf", "a//b.pdf", "x.txt", "", "a/./b.pdf"]) assert.equal(cleanPath(bad), null, bad);
});

test("APL sheets: an .xlsx right in the model folder, no settings", () => {
  const job = "20261221090000-abcdef";
  assert.equal(cleanPath("E5138 APL PC210.xlsx", true), "E5138 APL PC210.xlsx");
  for (const bad of ["Sub/a.xlsx", "a.pdf", "../a.xlsx"]) assert.equal(cleanPath(bad, true), null, bad);
  assert.equal(cleanPath("a.xlsx"), null);
  assert.deepEqual(cleanActions(job, [{ op: "delete", path: "a.xlsx" }], true), [{ op: "delete", path: "a.xlsx" }]);
  assert.equal(typeof cleanActions(job, [{ op: "settings", spek_hapus: "x" }], true), "string");
});

test("actions: put only its own uploads, settings trimmed", () => {
  const job = "20261221090000-abcdef";
  const ok = cleanActions(job, [
    { op: "put", path: "SM PC1250.pdf", object: `inbox/${job}/1.pdf` },
    { op: "delete", path: "Old.pdf" },
    { op: "settings", spek_hapus: "Foo", name: "  PC1250-11  " },
  ]);
  assert.deepEqual(ok, [
    { op: "put", path: "SM PC1250.pdf", object: `inbox/${job}/1.pdf` },
    { op: "delete", path: "Old.pdf" },
    { op: "settings", spek_hapus: "Foo", name: "PC1250-11" },
  ]);
  assert.equal(typeof cleanActions(job, [{ op: "put", path: "a.pdf", object: "inbox/other/1.pdf" }]), "string");
  assert.equal(typeof cleanActions(job, [{ op: "delete", path: "../a.pdf" }]), "string");
  assert.equal(typeof cleanActions(job, "x"), "string");
  assert.deepEqual(cleanActions(job, [{ op: "put", path: "a.pdf", object: `inbox/${job}/1.pdf`, password: "rahasia" }]),
    [{ op: "put", path: "a.pdf", object: `inbox/${job}/1.pdf`, password: "rahasia" }]);
});

test("summary says what a job asked, for Riwayat", () => {
  const put = (path) => ({ op: "put", path, object: "inbox/x/a.pdf" });
  assert.equal(jobSummary([put("Shop/SM PC1250.pdf")]), "Upload SM PC1250.pdf");
  assert.equal(jobSummary([put("a.pdf"), put("b.pdf"), { op: "delete", path: "c.pdf" }]), "Upload 2 file, hapus c.pdf");
  assert.equal(jobSummary([{ op: "settings", spek_hapus: "" }]), "Ubah pengaturan");
  assert.equal(jobSummary([put("a.pdf")], true), "Pulihkan a.pdf");
  assert.equal(jobSummary([]), "Bangun ulang unit");
});

test("unit names cannot climb out of the source folder", () => {
  for (const ok of ["PC210-10M0", "CAT395", "D85ESS-2", "Panduan MLU"]) assert.ok(UNIT_NAME.test(ok), ok);
  for (const bad of ["..", ".", " PC210", "a/b", "", "x".repeat(61)]) assert.ok(!UNIT_NAME.test(bad), bad);
});
