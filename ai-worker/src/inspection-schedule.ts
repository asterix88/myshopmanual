// Daily Inspection schedule: which units are inspected on which weekday, per
// section. It comes from Anas's jadwal.xlsx on his PC (tools/upload_jadwal.py
// posts it to POST /inspection/schedule with the admin code), is kept in KV
// and goes to the phones with GET /inspection.
//
// Shape: {TRACK: [[Monday's units], [Tuesday's], ..., [Sunday's]], ...}.
// A unit may be on more than one day.

import { SECTIONS, unitKey } from "./inspection-sheet.ts";

export const SCHEDULE_KEY = "inspection:schedule";

export type Schedule = Record<string, string[][]>;

export type Cleaned = { schedule: Schedule; problems: string[] } | { error: string };

/// Checks an uploaded schedule: known sections only, seven days each, unit
/// codes in capitals without spaces, dots or dashes, no repeats within a day.
export function cleanSchedule(input: unknown): Cleaned {
  if (!input || typeof input !== "object" || Array.isArray(input)) return { error: "Jadwal kosong." };
  const schedule: Schedule = {};
  const problems: string[] = [];
  for (const [name, days] of Object.entries(input as Record<string, unknown>)) {
    const section = name.trim().toUpperCase();
    if (!(SECTIONS as readonly string[]).includes(section)) {
      problems.push(`Section ${name} tidak dikenal, dilewati.`);
      continue;
    }
    if (!Array.isArray(days) || days.length !== 7) return { error: `${section}: jadwal harus 7 hari (Senin sampai Minggu).` };
    schedule[section] = days.map((day) => {
      const units: string[] = [];
      for (const u of Array.isArray(day) ? day : []) {
        const key = unitKey(String(u ?? "")).slice(0, 32);
        if (key && !units.includes(key)) units.push(key);
      }
      return units;
    });
  }
  if (!Object.keys(schedule).length) return { error: "Tidak ada jadwal Track, Wheel atau Support." };
  return { schedule, problems };
}

/// The part of the saved schedule for [sections].
export function scheduleFor(saved: Schedule | null, sections: string[]): Schedule {
  const out: Schedule = {};
  for (const s of sections) if (saved?.[s]) out[s] = saved[s];
  return out;
}
