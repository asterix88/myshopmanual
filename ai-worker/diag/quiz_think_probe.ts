// Live probe: the quiz writer and curator with and without thinking, on one
// sample page. Run by .github/workflows/quiz-think-probe.yml.
import { askWith, curate, selfCheck, writeQuestions } from "../src/quiz-ai.ts";

const PAGE = `STANDARD VALUE TABLE FOR CHASSIS
Category: Engine speed / Hydraulic oil temperature 45 - 55 °C
Item | Measurement conditions | Unit | Standard value for new machine | Service limit value
Engine speed, high idle | Fuel control dial at MAX, working mode P | rpm | 2,050 ± 50 | 2,050 ± 50
Engine speed, low idle | Fuel control dial at MIN | rpm | 1,000 ± 25 | 1,000 ± 25
Main relief pressure | Engine at high idle, working mode P, oil temp 45-55 °C | MPa {kg/cm2} | 34.8 ± 1.0 {355 ± 10} | 33.3 - 36.8 {340 - 375}
Main relief pressure, power max | Engine at high idle, power max switch ON | MPa {kg/cm2} | 37.3 ± 1.0 {380 ± 10} | 35.8 - 39.2 {365 - 400}
Control circuit basic pressure | Engine at high idle | MPa {kg/cm2} | 3.2 ± 0.2 {33 ± 2} | 2.9 - 3.4 {30 - 35}
Swing relief pressure | Engine at high idle, swing lock ON | MPa {kg/cm2} | 28.9 ± 1.0 {295 ± 10} | 27.4 - 30.4 {280 - 310}
Travel relief pressure | Engine at high idle, track locked | MPa {kg/cm2} | 37.3 ± 1.0 {380 ± 10} | 35.8 - 39.2 {365 - 400}`;

const base = { section: "TRACK", unit: "PC210-10M0", topic: "standar", manual_id: "probe", page: 402 } as const;
const context = { chapter: "Standard value table > Standard value table for chassis", before: "STANDARD VALUE TABLE FOR ENGINE ... Exhaust gas color at sudden acceleration Bosch index max 1.0" };

for (const think of [false, true]) {
  const env = { DEEPSEEK_API_KEY: process.env.DEEPSEEK_API_KEY, GROQ_API_KEY: undefined, MODEL: "deepseek:deepseek-v4-flash", API_URL: "" };
  const inner = askWith(env);
  const ask = (s: string, u: string, m?: number, t?: boolean) => inner(s, u, m, t && think);
  const t0 = Date.now();
  const out = await writeQuestions(ask, base, PAGE, { pg: 3, bs: 1, gambar: 0, kartu: 1 }, [], think ? context : {});
  const t1 = Date.now();
  console.log(`\n===== thinking ${think ? "ON + context" : "OFF, no context"}: writer ${((t1 - t0) / 1000).toFixed(1)} s =====`);
  if (!out) {
    console.log("writer: NO ANSWER");
    continue;
  }
  if (out.skipped.length) console.log("skipped:", out.skipped);
  const reviewed = await curate(ask, out.drafts, PAGE, think ? context : {});
  console.log(`curator ${((Date.now() - t1) / 1000).toFixed(1)} s, dropped ${reviewed.dropped}`);
  for (const q of reviewed.kept) {
    console.log(`\n[${q.type}] ${q.prompt}`);
    q.choices.forEach((c, i) => console.log(`  ${i === q.answer ? "*" : " "} ${c}`));
    console.log(`  = ${q.explain.replace(/\n/g, " | ")}`);
    console.log(`  kurator ${q.score}: ${q.note} | cek: ${selfCheck(q, PAGE).note}`);
  }
}
