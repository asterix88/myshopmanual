// Live probe: troubleshooting case questions with examples, on a sample page.
import { askWith, curate, selfCheck, writeQuestions } from "../src/quiz-ai.ts";

const PAGE = `TROUBLESHOOTING OF HYDRAULIC AND MECHANICAL SYSTEM (H-MODE)
H-1 Speed or power of all work equipment, swing and travel is low
Cause | Standard value in normal state / Remarks on troubleshooting
1. Defective adjustment of main relief valve | Measure main relief pressure. Engine at high idle: 34.8 ± 1.0 MPa. If abnormal, adjust or replace main relief valve.
2. Defective PC valve or LS valve of hydraulic pump | Measure PC valve output pressure. If abnormal, adjust PC valve.
3. Defective self pressure reducing valve | Measure control circuit basic pressure: 3.2 ± 0.2 MPa.
4. Clogged hydraulic tank strainer | Check strainer visually; clean if clogged.
H-2 Engine speed drops sharply or engine stalls
1. Defective PC-EPC valve | Measure PC-EPC valve output pressure. Replace if abnormal.
2. Defective PC valve of hydraulic pump (pump absorption torque too high) | Measure PC valve output pressure.
3. Defective servo piston (sticking) | Check servo piston for sticking.
H-3 No work equipment, travel or swing movement
1. Defective PPC lock solenoid valve | Check that lock lever is released and lock solenoid outputs pressure.
2. Defective hydraulic pump (broken shaft) | Check that pump rotates; check for metal particles in strainer.
H-4 Abnormal noise generated around hydraulic pump
1. Low hydraulic oil level | Check oil level; add oil.
2. Clogged hydraulic tank strainer | Clean strainer.
3. Air sucked in suction circuit | Check suction hose for loose clamps.`;

const base = { section: "TRACK", unit: "PC210-10M0", topic: "fault", manual_id: "probe", page: 801 } as const;
const context = { chapter: "Troubleshooting > Troubleshooting of hydraulic and mechanical system (H-mode)", before: "Information in troubleshooting table ... Before troubleshooting, check that the hydraulic oil level is normal." };
const examples = {
  good: [{ type: "pg", prompt: "Pada PC210-10M0, berapa nilai standar main relief pressure saat engine high idle, working mode P?", choices: ["34.8 ± 1.0 MPa", "37.3 ± 1.0 MPa", "28.9 ± 1.0 MPa", "3.2 ± 0.2 MPa"], answer: 0, explain: "Main relief pressure 34.8 ± 1.0 MPa." }],
  bad: ["Apa isi tabel pada halaman ini?"],
};
const env = { DEEPSEEK_API_KEY: process.env.DEEPSEEK_API_KEY, GROQ_API_KEY: undefined, MODEL: "deepseek:deepseek-v4-flash", API_URL: "" };
const ask = askWith(env);
const t0 = Date.now();
const out = await writeQuestions(ask, base, PAGE, { pg: 3, bs: 1, gambar: 0, kartu: 1 }, [], context, examples);
const t1 = Date.now();
console.log(`\n===== troubleshooting page: writer ${((t1 - t0) / 1000).toFixed(1)} s =====`);
if (!out) {
  console.log("writer: NO ANSWER");
} else {
  if (out.skipped.length) console.log("skipped:", out.skipped);
  const reviewed = await curate(ask, out.drafts, PAGE, context);
  console.log(`curator ${((Date.now() - t1) / 1000).toFixed(1)} s, dropped ${reviewed.dropped}`);
  for (const q of reviewed.kept) {
    console.log(`\n[${q.type}] ${q.prompt}`);
    q.choices.forEach((c, i) => console.log(`  ${i === q.answer ? "*" : " "} ${c}`));
    console.log(`  = ${q.explain.replace(/\n/g, " | ")}`);
    console.log(`  kurator ${q.score}: ${q.note} | cek: ${selfCheck(q, PAGE).note}`);
  }
}
