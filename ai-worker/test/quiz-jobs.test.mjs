// "Buat draf kuis" and the curator (src/quiz-ai.ts, src/quiz-jobs.ts), with
// a fake Nyel AI instead of DeepSeek, on node:sqlite with the real migrations.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import * as quiz from "../src/quiz-db.ts";
import { cleanExplain, contextLines, exampleLines, curate, isRepeat, stripCallouts, planPages, selfCheck, shuffleChoices, wantedFor, writeQuestions } from "../src/quiz-ai.ts";
import { cancelJob, createJob, listJobs, mixFrom, runJobs, targets, wantedForPage } from "../src/quiz-jobs.ts";

function fresh() {
  const d = new DatabaseSync(":memory:");
  for (const file of ["0001_quiz.sql", "0002_quiz_jobs.sql", "0003_quiz_image_edit.sql", "0004_quiz_page_context.sql"]) {
    d.exec(readFileSync(new URL(`../migrations/${file}`, import.meta.url), "utf8"));
  }
  const run = (sql, b) => d.prepare(sql).run(...b.map((v) => (v === undefined ? null : v)));
  return {
    all: async (sql, ...b) => d.prepare(sql).all(...b),
    first: async (sql, ...b) => d.prepare(sql).get(...b) ?? null,
    run: async (sql, ...b) => Number(run(sql, b).changes),
    batch: async (list) => {
      d.exec("BEGIN");
      try {
        for (const [sql, ...b] of list) run(sql, b);
        d.exec("COMMIT");
      } catch (e) {
        d.exec("ROLLBACK");
        throw e;
      }
    },
  };
}

const TABLE = "STANDARD VALUE TABLE\nMain relief pressure (power max) 37.3 MPa {380 kg/cm2}\nSwing relief 28.4 MPa {290 kg/cm2}\nTravel relief 37.3 MPa\nPilot pressure 3.2 MPa {33 kg/cm2} at engine high idle";
const DRAWING = "CONTROL VALVE\n1. Boom spool\n2. Arm spool\n3. Main relief valve\n4. Safety-suction valve\n5. Pressure compensation valve\nA: To boom cylinder head";

/// A fake Nyel AI: writes the questions asked for, and the curator gives
/// every question 8 except ones whose prompt says "jelek" (2).
function fakeAsk(calls = []) {
  return async (system, user) => {
    calls.push(system.slice(0, 20));
    if (system.includes("choose pages")) {
      return { pages: [{ page: 402, kind: "teks", topic: "standar" }, { page: 118, kind: "gambar", topic: "struktur" }, { page: 9999, kind: "teks" }] };
    }
    if (system.includes("senior heavy-equipment instructor")) {
      const list = JSON.parse(user.slice(user.indexOf("Questions:\n") + 11));
      return { reviews: list.map((q) => ({ i: q.i, score: q.prompt.includes("jelek") ? 2 : 8, verdict: q.prompt.includes("jelek") ? "buang" : "lolos", note: "Jelas." })) };
    }
    const m = /Write \d+ questions: (.*?)\.(\n|$)/.exec(user);
    const page = /Manual page (\d+)/.exec(user)?.[1] ?? "0";
    // Each question about its own thing, so none is a repeat of another.
    const own = (t, i) => `p${page}${t}${i}a p${page}${t}${i}b p${page}${t}${i}c`;
    const out = [];
    for (const part of m[1].split(", ")) {
      const [n, , , type] = part.split(" ");
      for (let i = 0; i < Number(n); i++) {
        const t = type.replace(/"/g, "");
        if (t === "gambar") out.push({ type: "gambar", prompt: `Komponen nomor 3 adalah? ${own("g", i)}`, choices: ["Boom spool", "Main relief valve", "Arm spool", "Safety-suction valve"], answer: 1, explain: "Keterangan nomor 3.", callout: "3" });
        else if (t === "kartu") out.push({ type: "kartu", prompt: `Jelaskan cara kerja main relief valve. ${own("k", i)}`, choices: [], answer: -1, explain: "Membuka saat tekanan melebihi setelan.\nMembatasi tekanan sirkuit." });
        else if (t === "bs") out.push({ type: "bs", prompt: `Main relief 37.3 MPa ${own("b", i)}`, choices: ["x"], answer: 0, explain: "Tabel." });
        else out.push({ type: "pg", prompt: i === 0 ? `Soal jelek ${own("j", i)}` : `Tekanan main relief? ${own("p", i)}`, choices: ["37.3 MPa", "28.4 MPa", "3.2 MPa", "31.4 MPa"], answer: 0, explain: "Tabel." });
      }
    }
    return { questions: out };
  };
}

test("mix and targets", () => {
  assert.deepEqual(mixFrom(null), { pg: 60, bs: 20, gambar: 20, kartu: 0 });
  assert.deepEqual(mixFrom({ pg: 1, bs: 1, gambar: 0 }), { pg: 50, bs: 50, gambar: 0, kartu: 0 });
  assert.deepEqual(mixFrom({ kartu: 100 }), { pg: 0, bs: 0, gambar: 0, kartu: 100 });
  assert.deepEqual(targets(30, { pg: 60, bs: 20, gambar: 20, kartu: 0 }, true), { pg: 18, bs: 6, gambar: 6, kartu: 0 });
  assert.deepEqual(targets(30, { pg: 60, bs: 20, gambar: 20, kartu: 0 }, false), { pg: 24, bs: 6, gambar: 0, kartu: 0 });
  assert.deepEqual(targets(10, { pg: 0, bs: 0, gambar: 0, kartu: 100 }, true), { pg: 0, bs: 0, gambar: 0, kartu: 10 });
  assert.deepEqual(wantedForPage("gambar", { pg: 10, bs: 2, gambar: 4 }, { teks: 5, gambar: 2 }), { pg: 0, bs: 0, gambar: 3, kartu: 0 });
  // Only Benar/Salah or only Kartu: no multiple choice slips in.
  assert.deepEqual(wantedForPage("teks", { pg: 0, bs: 6, gambar: 0 }, { teks: 3, gambar: 0 }), { pg: 0, bs: 3, gambar: 0, kartu: 0 });
  assert.deepEqual(wantedForPage("teks", { pg: 0, bs: 0, gambar: 0, kartu: 4 }, { teks: 4, gambar: 0 }), { pg: 0, bs: 0, gambar: 0, kartu: 2 });
  // Enough pictures already: a drawing page gives text questions.
  assert.equal(wantedForPage("gambar", { pg: 3, bs: 0, gambar: 0 }, { teks: 0, gambar: 1 }).pg, 4);
  assert.deepEqual(wantedForPage("teks", { pg: 0, bs: 0, gambar: 2 }, { teks: 3, gambar: 1 }), { pg: 0, bs: 0, gambar: 0, kartu: 0 });
  assert.deepEqual(wantedFor("campur", 5), { pg: 4, bs: 1, gambar: 0 });
  assert.deepEqual(wantedFor("gambar", 2), { pg: 0, bs: 0, gambar: 2 });
});

test("self check: numbers for text, number and name for pictures", () => {
  const base = { section: "TRACK", unit: "PC210", topic: "standar", manual_id: "sm", page: 402, explain: "x" };
  assert.equal(selfCheck({ ...base, type: "pg", prompt: "?", choices: ["37.3 MPa", "9 MPa"], answer: 0 }, TABLE).ok, true);
  assert.match(selfCheck({ ...base, type: "pg", prompt: "?", choices: ["34.8 MPa", "9 MPa"], answer: 0 }, TABLE).note, /34\.8/);
  const pic = { ...base, type: "gambar", prompt: "?", choices: ["Boom spool", "Main relief valve"], answer: 1, callout: "3" };
  assert.equal(selfCheck(pic, DRAWING).ok, true);
  assert.equal(selfCheck({ ...pic, callout: "8" }, DRAWING).ok, false);
  assert.equal(selfCheck({ ...pic, choices: ["Boom spool", "Relief kecil"] }, DRAWING).ok, false);
});

test("writer and curator: bad questions dropped, the rest scored", async () => {
  const ask = fakeAsk();
  const out = await writeQuestions(ask, { section: "TRACK", unit: "PC210", topic: "standar", manual_id: "sm", page: 402 }, TABLE, { pg: 3, bs: 1, gambar: 0 });
  assert.equal(out.drafts.length, 4);
  assert.deepEqual(out.drafts.find((d) => d.type === "bs").choices, ["Benar", "Salah"]);
  const reviewed = await curate(ask, out.drafts, TABLE);
  assert.equal(reviewed.dropped, 1);
  assert.equal(reviewed.kept.length, 3);
  assert.equal(reviewed.kept[0].score, 8);
  // No answer from the curator: kept, unscored.
  const silent = await curate(async () => null, out.drafts, TABLE);
  assert.equal(silent.kept.length, 4);
  assert.equal(silent.kept[0].score, null);
});

test("plan keeps pages inside the manual, no duplicates", async () => {
  const pages = await planPages(fakeAsk(), "1\tCover\n402\tStandard value table", 2454, 5, [], 0.2);
  assert.deepEqual(pages.map((p) => [p.page, p.kind, p.topic]), [[402, "teks", "standar"], [118, "gambar", "struktur"]]);
  const noPictures = await planPages(fakeAsk(), "1\tCover\n402\tStandard value table", 2454, 5, [], 0);
  assert.equal(noPictures[1].kind, "teks");
});

test("plan keeps to the chosen chapters and topics", async () => {
  let asked = "";
  const ai = fakeAsk();
  const spy = async (system, user) => {
    asked = user;
    return ai(system, user);
  };
  const pages = await planPages(spy, "1\tCover\n402\tStandard value table", 2454, 5, ["standar", "fault"], 0.2, [[400, 500]]);
  assert.deepEqual(pages.map((p) => [p.page, p.topic]), [[402, "standar"]]);
  assert.match(asked, /Use only pages 400-500/);
  assert.match(asked, /\("standar"\).*\("fault"\)/);
  // A topic the admin did not choose becomes their first one.
  const one = await planPages(fakeAsk(), "1\tCover", 2454, 5, ["fault"], 0.2);
  assert.ok(one.every((p) => p.topic === "fault"));
});

test("a job runs page by page into drafts; passed ones can be approved at once", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 10, 6, 2);
  const id = await createJob(
    db,
    {
      section: "track",
      unit: "PC210",
      manual_id: "PC210/sm",
      title: "Shop Manual",
      topic: "semua",
      count: 6,
      mix: { pg: 60, bs: 20, gambar: 20 },
      pages: [
        { page: 402, kind: "teks", topic: "standar", text: TABLE },
        { page: 118, kind: "gambar", topic: "struktur", text: DRAWING },
        { page: 5, kind: "teks", topic: "standar", text: "short" },
        { page: 410, kind: "teks", topic: "standar", text: TABLE },
      ],
    },
    "ADM",
    NOW,
  );
  // The page without text is not kept.
  assert.equal((await db.first("SELECT COUNT(*) AS n FROM quiz_job_page WHERE job_id = ?", id)).n, 3);
  const worked = await runJobs(db, fakeAsk(), NOW + 60_000, () => NOW);
  assert.equal(worked, 1);
  const [job] = await listJobs(db);
  assert.equal(job.status, "selesai");
  assert.ok(job.passed >= 6, `passed ${job.passed}`);
  assert.ok(job.dropped >= 1);
  const drafts = await quiz.listQuestions(db, "draf", null);
  assert.ok(drafts.every((q) => q.job_id === id && q.curator_score === 8));
  const picture = drafts.find((q) => q.type === "gambar");
  assert.ok(picture.passed);
  // A finished job is not run again.
  assert.equal(await runJobs(db, fakeAsk(), NOW + 60_000, () => NOW), 0);

  // Approve all passed: the picture question waits for its picture.
  const ids = drafts.map((q) => q.id);
  const first = await quiz.approvePassed(db, ids, "ADM", NOW);
  assert.deepEqual(first.left, drafts.filter((q) => q.type === "gambar").map((q) => q.id));
  await quiz.setImage(db, picture.id, "quiz/img/x.png", NOW);
  const second = await quiz.approvePassed(db, first.left, "ADM", NOW);
  assert.ok(second.published >= 1);
  assert.equal((await quiz.listQuestions(db, "terbit", null)).find((q) => q.id === picture.id).image, "quiz/img/x.png");
  // An admin edit keeps the picture.
  const q = (await quiz.listQuestions(db, "terbit", null)).find((x) => x.id === picture.id);
  await quiz.decide(db, q.id, "ubah", "ADM", { ...q, prompt: "Nomor 3?" }, NOW);
  assert.equal((await db.first("SELECT image FROM question WHERE id = ?", q.id)).image, "quiz/img/x.png");
});

test("a job stops when time is up and goes on in the next run", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 10, 6, 2);
  await createJob(
    db,
    { section: "TRACK", unit: "PC210", manual_id: "PC210/sm", title: "SM", topic: "semua", count: 30, mix: { pg: 100, bs: 0, gambar: 0 }, pages: [402, 403, 404].map((page) => ({ page, kind: "teks", topic: "standar", text: TABLE })) },
    "ADM",
    NOW,
  );
  // Every AI call takes 40 s: one page (writer + curator) is 80 s.
  let t = NOW;
  const ai = fakeAsk();
  const slow = async (...a) => {
    t += 40_000;
    return ai(...a);
  };
  await runJobs(db, slow, NOW + 100_000, () => t);
  const [half] = await listJobs(db);
  assert.equal(half.status, "jalan");
  assert.ok(half.pages_done >= 1 && half.pages_done < 3);
  await runJobs(db, fakeAsk(), Infinity, () => NOW + 3_600_000);
  const [done] = await listJobs(db);
  assert.equal(done.status, "selesai");
  assert.equal(done.pages_done, 3);
});

test("a job where Nyel AI never answers fails with a message", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 10, 6, 2);
  await createJob(db, { section: "TRACK", unit: null, manual_id: "m", title: "M", topic: "semua", count: 5, mix: { pg: 100, bs: 0, gambar: 0 }, pages: [{ page: 1, kind: "teks", topic: "standar", text: TABLE }] }, "ADM", NOW);
  await runJobs(db, async () => null, Infinity, () => NOW);
  const [job] = await listJobs(db);
  assert.equal(job.status, "gagal");
  assert.match(job.error, /tidak menjawab/);
});

test("explanations start with the fact", () => {
  assert.equal(cleanExplain("Halaman menyatakan bahwa OLSS mengurangi kerugian."), "OLSS mengurangi kerugian.");
  assert.equal(cleanExplain("Menurut manual, relief valve membuka pada 34,8 MPa."), "Relief valve membuka pada 34,8 MPa.");
  assert.equal(cleanExplain("Halaman ini menjelaskan: pompa diatur oleh PC valve."), "Pompa diatur oleh PC valve.");
  assert.equal(cleanExplain("Relief valve membatasi tekanan."), "Relief valve membatasi tekanan.");
});

test("pg and bs questions lose the drawing's callout numbers", () => {
  const q = stripCallouts({ type: "pg", prompt: "Dari mana oli pilot menuju pilot manifold (35) berasal?", choices: ["Pilot pump (39)", "Pilot accumulator (31)"], answer: 0, explain: "Oli dari pilot pump (39) mensuplai pilot manifold (35)." });
  assert.equal(q.prompt, "Dari mana oli pilot menuju pilot manifold berasal?");
  assert.deepEqual(q.choices, ["Pilot pump", "Pilot accumulator"]);
  assert.equal(q.explain, "Oli dari pilot pump mensuplai pilot manifold.");
  const pic = stripCallouts({ type: "gambar", prompt: "Komponen nomor (3) adalah?", choices: ["A", "B"], answer: 0, explain: "" });
  assert.equal(pic.prompt, "Komponen nomor (3) adalah?");
  assert.match(selfCheck({ type: "pg", page: 4, prompt: "Pada gambar, part ini?", choices: ["A", "B"], answer: 0, explain: "" }, "A").note, /gambar/);
});

test("self check: a labelled photo question needs its label on the page", () => {
  const base = { section: "TRACK", unit: "PC1250", topic: "struktur", manual_id: "m", page: 158, explain: "" };
  const LABELS = "PSV\r\nPressure \r\nreducing valve\r\nTVC output \r\npressure Servo valve\r\nTVC valve\r\nCO NC Valve\r\nPD\r\nPT";
  const q = { ...base, type: "gambar", prompt: "Pada foto pompa PC1250, komponen bertanda [X] adalah?", choices: ["CO NC Valve", "TVC valve", "PSV", "PT"], answer: 0, callout: "CO NC Valve" };
  assert.equal(selfCheck(q, LABELS).ok, true);
  assert.equal(selfCheck({ ...q, choices: ["Main relief", "TVC valve"], callout: "Main relief" }, LABELS).ok, false);
});

test("a repeat of a question already made is spotted, other questions are not", () => {
  const made = [
    { prompt: "Pada safety valve travel motor, gaya apa yang menekan spring sehingga poppet bergerak ke kiri?", answer: "Gaya dari 'Circular area difference between (D1) and (D2) x Pressure'" },
    { prompt: "Berapa tekanan main relief (power max) PC210-10?", answer: "37.3 MPa" },
  ];
  const q = (prompt, choices, answer = 0) => ({ prompt, choices, answer });
  // The same question in other words.
  assert.equal(isRepeat(q("Gaya apa yang menekan spring pada safety valve travel motor sehingga poppet bergerak ke kiri?", ["x", "y"]), made), true);
  // The same right answer and much the same question.
  assert.equal(isRepeat(q("Tekanan main relief PC210-10 saat power max?", ["37.3 MPa", "28.4 MPa"]), made), true);
  // Another fact of the same page.
  assert.equal(isRepeat(q("Ke mana oli bertekanan mengalir saat poppet (1) bergerak?", ["Chamber MA", "Tangki"]), made), false);
  assert.equal(isRepeat(q("Berapa tekanan swing relief PC210-10?", ["28.4 MPa", "37.3 MPa"]), made), false);
  // Another value with the same number is still another question.
  assert.equal(isRepeat(q("Berapa tekanan travel relief?", ["37.3 MPa", "28.4 MPa"]), made), false);
  // Benar/Salah answers alone do not make a repeat.
  assert.equal(isRepeat(q("Swing relief 28.4 MPa.", ["Benar", "Salah"]), [{ prompt: "Main relief 37.3 MPa.", answer: "Benar" }]), false);
});

test("a second job on the same manual tells Nyel AI what exists and drops repeats", async () => {
  const NOW = Date.UTC(2026, 10, 8, 2);
  const db = fresh();
  const users = [];
  // A Nyel AI that writes the same question every time.
  const ask = async (system, user) => {
    if (system.includes("senior heavy-equipment instructor")) {
      const list = JSON.parse(user.slice(user.indexOf("Questions:\n") + 11));
      return { reviews: list.map((x) => ({ i: x.i, score: 8, verdict: "lolos", note: "Jelas." })) };
    }
    users.push(user);
    return { questions: [{ type: "pg", prompt: "Berapa tekanan main relief (power max)?", choices: ["37.3 MPa", "28.4 MPa", "3.2 MPa", "31.4 MPa"], answer: 0, explain: "Tabel." }] };
  };
  const job = (n) =>
    createJob(db, { section: "TRACK", unit: "PC210", manual_id: "sm", title: "SM", topic: "semua", count: 1, mix: { pg: 100, bs: 0, gambar: 0 }, pages: [{ page: 402, kind: "teks", topic: "standar", text: TABLE }] }, "ADM", NOW + n);
  await job(0);
  await runJobs(db, ask, NOW + 60_000, () => NOW);
  assert.equal((await db.all("SELECT id FROM question")).length, 1);
  assert.doesNotMatch(users[0], /Already made/);
  await job(1);
  await runJobs(db, ask, NOW + 60_000, () => NOW + 10);
  // Told about the first one, and its repeat thrown away.
  assert.match(users[1], /Already made from this page[^]*Berapa tekanan main relief/);
  assert.equal((await db.all("SELECT id FROM question")).length, 1);
});

test("Nyel AI writes a kartu without choices; its key points are kept", async () => {
  let asked = "";
  const ask = async (_system, user) => {
    asked = user;
    return { questions: [{ type: "kartu", prompt: "Jelaskan cara kerja sistem CLSS pada PC210-10.", choices: ["x"], answer: 0, explain: "Debit pompa mengikuti beban.\nLS valve membandingkan tekanan pompa dan LS." }] };
  };
  const base = { section: "TRACK", unit: "PC210", topic: "sistem", manual_id: "pm", page: 115 };
  const out = await writeQuestions(ask, base, "CLSS text ".repeat(20), wantedFor("kartu", 1));
  assert.match(asked, /1 of type "kartu"/);
  assert.equal(out.drafts.length, 1);
  const k = out.drafts[0];
  assert.deepEqual([k.choices, k.answer], [[], -1]);
  assert.equal(k.explain.split("\n").length, 2);
  assert.equal(selfCheck(k, "").ok, true);
});

test("saved drafts do not keep the right answer at A", () => {
  const q = { type: "pg", prompt: "?", choices: ["37.3 MPa", "28.4 MPa", "3.2 MPa", "31.4 MPa"], answer: 0 };
  const at = new Set();
  for (let n = 0; n < 200; n++) {
    const s = shuffleChoices(q);
    assert.equal(s.choices[s.answer], "37.3 MPa");
    assert.deepEqual([...s.choices].sort(), [...q.choices].sort());
    at.add(s.answer);
  }
  assert.deepEqual([...at].sort(), [0, 1, 2, 3]);
  // Benar/Salah and kartu keep their order.
  const bs = { type: "bs", prompt: "?", choices: ["Benar", "Salah"], answer: 1 };
  assert.equal(shuffleChoices(bs, () => 0), bs);
  assert.deepEqual(shuffleChoices({ type: "kartu", prompt: "?", choices: [], answer: -1 }).choices, []);
});

test("a cancelled job stops and keeps what it made", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 11, 5, 2);
  const id = await createJob(
    db,
    { section: "TRACK", unit: "PC210", manual_id: "PC210/sm", title: "SM", topic: "semua", count: 30, mix: { pg: 100, bs: 0, gambar: 0, kartu: 0 }, pages: [402, 403, 404].map((page) => ({ page, kind: "teks", topic: "standar", text: TABLE })) },
    "ADM",
    NOW,
  );
  let t = NOW;
  const ai = fakeAsk();
  const slow = async (...a) => {
    t += 40_000;
    return ai(...a);
  };
  await runJobs(db, slow, NOW + 100_000, () => t);
  const made = (await db.first("SELECT COUNT(*) AS n FROM question WHERE job_id = ?", id)).n;
  assert.ok(made > 0);
  assert.equal(await cancelJob(db, id, NOW), true);
  assert.equal(await runJobs(db, fakeAsk(), Infinity, () => NOW + 3_600_000), 0);
  const [job] = await listJobs(db);
  assert.equal(job.status, "batal");
  assert.equal((await db.first("SELECT COUNT(*) AS n FROM question WHERE job_id = ?", id)).n, made);
  // Only a waiting or running job can be cancelled.
  assert.equal(await cancelJob(db, id, NOW), false);
});

test("a Kartu job makes cards only", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 11, 5, 2);
  await createJob(
    db,
    { section: "TRACK", unit: "PC210", manual_id: "PC210/sm", title: "SM", topic: "sistem", count: 3, mix: { pg: 0, bs: 0, gambar: 0, kartu: 100 }, pages: [402, 403].map((page) => ({ page, kind: "teks", topic: "sistem", text: TABLE })) },
    "ADM",
    NOW,
  );
  await runJobs(db, fakeAsk(), Infinity, () => NOW);
  const drafts = await quiz.listQuestions(db, "draf", null);
  assert.ok(drafts.length >= 3);
  assert.ok(drafts.every((q) => q.type === "kartu" && q.answer === -1));
});

test("Acak opsi gives a draft a new order and keeps its right answer", async () => {
  const db = fresh();
  const base = { section: "TRACK", unit: "PC210", topic: "standar", manual_id: "sm", page: 4, explain: "x" };
  const pg = await quiz.addQuestion(db, { ...base, type: "pg", prompt: "Main relief?", choices: ["37.3 MPa", "28.4 MPa", "3.2 MPa", "31.4 MPa"], answer: 0 }, { status: "draf", source: "ai", by: "ADM" });
  const before = await db.first("SELECT updated_at FROM question WHERE id = ?", pg);
  assert.equal(await quiz.shuffleQuestion(db, pg, () => 0), true);
  const q = await db.first("SELECT choices, answer, updated_at FROM question WHERE id = ?", pg);
  const choices = JSON.parse(q.choices);
  assert.notDeepEqual(choices, ["37.3 MPa", "28.4 MPa", "3.2 MPa", "31.4 MPa"]);
  assert.equal(choices[q.answer], "37.3 MPa");
  assert.equal(q.updated_at, before.updated_at);
  // Benar/Salah and published questions keep their order.
  const bs = await quiz.addQuestion(db, { ...base, type: "bs", prompt: "Main relief 37.3 MPa.", choices: ["Benar", "Salah"], answer: 0 }, { status: "draf", source: "ai", by: "ADM" });
  assert.equal(await quiz.shuffleQuestion(db, bs), false);
  const live = await quiz.addQuestion(db, { ...base, type: "pg", prompt: "Swing relief?", choices: ["28.4 MPa", "37.3 MPa"], answer: 0 }, { status: "terbit", source: "admin", by: "ADM" });
  assert.equal(await quiz.shuffleQuestion(db, live), false);
});

test("the writer and the curator think and see where the page sits; the planner does not think", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 11, 16, 2);
  await createJob(
    db,
    {
      section: "TRACK", unit: "PC210", manual_id: "PC210/sm", title: "Shop Manual", topic: "semua", count: 2,
      mix: { pg: 100, bs: 0, gambar: 0 },
      pages: [{ page: 402, kind: "teks", topic: "standar", text: TABLE, chapter: "Standard value table for engine", before: "x".repeat(2000) + "Measured at high idle" }],
    },
    "ADM",
    NOW,
  );
  const seen = [];
  const inner = fakeAsk();
  const ask = async (system, user, maxTokens, think) => {
    seen.push({ who: system.slice(0, 20), user, think: !!think });
    return inner(system, user, maxTokens, think);
  };
  await runJobs(db, ask, NOW + 60_000, () => NOW);
  const writer = seen.find((c) => c.who.startsWith("You write quiz"));
  const curator = seen.find((c) => c.who.startsWith("You are a senior"));
  for (const call of [writer, curator]) {
    assert.equal(call.think, true);
    assert.match(call.user, /Section: Standard value table for engine/);
    assert.match(call.user, /Previous page \(end, context only\):\nx+Measured at high idle/);
    // Only the end of the previous page goes along.
    assert.ok(call.user.indexOf("Manual page 402") - call.user.indexOf("Previous page") < 1000);
  }
  const plan = [];
  await planPages(async (system, user, maxTokens, think) => (plan.push(!!think), fakeAsk()(system, user)), "402\tTable", 500, 2, [], 0);
  assert.deepEqual(plan, [false]);
});

test("pages without context are sent as before", async () => {
  assert.equal(contextLines({}), "");
  assert.equal(contextLines({ chapter: "  ", before: null }), "");
});

test("the writer is shown questions the admins published and rejected, of the same topic first", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 11, 16, 3);
  const base = { section: "TRACK", unit: "PC210", manual_id: "PC210/sm", page: 1, image: null };
  const add = (topic, prompt, status, type = "pg") =>
    quiz.addQuestion(db, { ...base, topic, type, prompt, choices: type === "bs" ? ["Benar", "Salah"] : ["A1", "B1", "C1", "D1"], answer: 0, explain: "Fakta." }, { status: "draf", source: "ai", by: "ADM" }, NOW)
      .then((id) => db.run("UPDATE question SET status = ? WHERE id = ?", status, id));
  await add("standar", "Berapa main relief pressure PC210 saat high idle mode P?", "terbit");
  await add("torsi", "Torsi baut sprocket D85?", "terbit");
  await add("standar", "Apa yang dimaksud halaman ini?", "ditolak");
  await add("standar", "Kartu tidak dipakai sebagai contoh", "terbit", "kartu");
  const ex = await quiz.draftExamples(db, "standar");
  assert.equal(ex.good[0].prompt, "Berapa main relief pressure PC210 saat high idle mode P?");
  assert.equal(ex.good.length, 2);
  assert.deepEqual(ex.bad, ["Apa yang dimaksud halaman ini?"]);

  const seen = [];
  const inner = fakeAsk();
  await writeQuestions(async (s, u, m, t) => (seen.push(u), inner(s, u, m, t)), { ...base, topic: "standar", page: 402 }, TABLE, { pg: 1, bs: 0, gambar: 0 }, [], {}, ex);
  assert.match(seen[0], /Good \(published by the admins\):\n- \[pg\] Berapa main relief pressure PC210 saat high idle mode P\? \| jawaban: A1/);
  assert.match(seen[0], /Bad \(rejected by the admins\):\n- Apa yang dimaksud halaman ini\?/);
  assert.equal(exampleLines(), "");
});

test("answers that split between the key and one wrong choice send the question to the check list; too easy ones become examples", async () => {
  const db = fresh();
  const NOW = Date.UTC(2026, 11, 16, 4);
  const base = { section: "TRACK", unit: "PC210", manual_id: "PC210/sm", page: 1, image: null, topic: "standar", type: "pg", explain: "Fakta.", answer: 0 };
  const add = async (prompt) => {
    const id = await quiz.addQuestion(db, { ...base, prompt, choices: ["37.3 MPa", "34.8 MPa", "28.9 MPa", "3.2 MPa"] }, { status: "terbit", source: "ai", by: "ADM" }, NOW);
    return id;
  };
  const answers = async (id, picks) => {
    for (const [i, chosen] of picks.entries()) {
      await db.run(
        "INSERT INTO review_log (id, session_id, nrp, question_id, chosen, correct, level_after, xp, ms, answered_at) VALUES (?, 's', 'X', ?, ?, ?, 0, 0, 3000, ?)",
        `${id}-${i}`, id, chosen, chosen === 0 ? 1 : 0, NOW,
      );
    }
  };
  const split = await add("Main relief pressure PC210 saat power max?");
  await answers(split, [...Array(10).fill(0), ...Array(9).fill(1), 2, 3]); // 48% right, 43% picked 34.8
  const spread = await add("Swing relief pressure PC210?");
  await answers(spread, [...Array(11).fill(0), ...Array(3).fill(1), ...Array(3).fill(2), ...Array(3).fill(3)]); // wrong answers spread out
  const easy = await add("Satuan tekanan main relief?");
  await answers(easy, Array(30).fill(0));

  assert.equal(await quiz.flagSplitQuestions(db, NOW), 1);
  const q = await db.first("SELECT status, check_note FROM question WHERE id = ?", split);
  assert.equal(q.status, "perlu_cek");
  assert.equal(q.check_note, 'Jawaban terbagi: 43% memilih "34.8 MPa". Cek apakah pilihan ini juga benar atau soal kurang kondisi.');
  assert.equal((await db.first("SELECT status FROM question WHERE id = ?", spread)).status, "terbit");

  const ex = await quiz.draftExamples(db, "standar");
  assert.deepEqual(ex.easy, ["Satuan tekanan main relief?"]);
  assert.match(exampleLines(ex), /Too easy \(almost every mechanic answers right; make yours harder[^)]*\):\n- Satuan tekanan main relief\?/);
});
