"""Tests for server_build.py parts that need no PDFs or network:
python -m unittest discover -s tools -p 'test_*.py'"""

import json
import tempfile
import unittest
from pathlib import Path

import server_build as sb


class FakeBucket:
    """An in-memory bucket with the methods server_build uses."""

    def __init__(self, objects: dict[str, str]):
        self.objects = dict(objects)

    def keys(self, prefix=""):
        return sorted(k for k in self.objects if k.startswith(prefix))

    def exists(self, key):
        return key in self.objects

    def read_text(self, key):
        return self.objects[key]

    def write_text(self, key, text):
        self.objects[key] = text


def sheet(model, file, section="TRACK"):
    return {"section": section, "model": model, "file": file, "json": {"path": f"apl/{section}/{model}/{file}.json"}}


def unit(unit_id, *files, **fields):
    return {"id": unit_id, "files": [
        {"id": name, "title": name, "pdf": {"path": f"units/{unit_id}/{name}.pdf", "sha256": sha},
         "index": {"path": f"units/{unit_id}/{name}.sqlite", "sha256": "i" + sha}}
        for name, sha in files], **fields}


class QueuedJobsTest(unittest.TestCase):
    def test_takes_new_and_requeued_jobs_only(self):
        job = json.dumps({"unit": "PC210", "kelompok": "excavator", "actions": []})
        bucket = FakeBucket({
            "inbox/1/job.json": job,
            "inbox/1/1.pdf": "",
            "inbox/2/job.json": job,
            "build-status/2.json": json.dumps({"state": "failed"}),
            "inbox/3/job.json": job,
            "build-status/3.json": json.dumps({"state": "queued"}),
            "inbox/4/job.json": job,
            "build-status/4.json": json.dumps({"state": "verifying"}),  # its run died
        })
        jobs = sb.queued_jobs(bucket)
        self.assertEqual([j.id for j in jobs], ["1", "3", "4"])
        self.assertEqual((jobs[0].section, jobs[0].kelompok), ("TRACK", "EXCAVATOR"))


class PathsTest(unittest.TestCase):
    def test_unit_folder_by_layout(self):
        root = Path("/s")
        self.assertEqual(sb.unit_folder(root, "PC500", "TRACK", ""), root / "PC500")
        self.assertEqual(sb.unit_folder(root, "HD785", "WHEEL", "HD"), root / "SECTION WHEEL" / "HD" / "HD785")

    def test_apl_folder_follows_the_pc_layout(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.assertEqual(sb.apl_folder(root, "WHEEL", "HD785"), root / "SECTION WHEEL" / "APL" / "HD785")
            (root / "APL").mkdir()  # the old layout: no section folder means TRACK
            self.assertEqual(sb.apl_folder(root, "TRACK", "PC210"), root / "APL" / "PC210")

    def test_restore_path(self):
        self.assertEqual(sb.restore_path({"source_path": "TESTING AND ADJUSTING.pdf", "title": "x"}),
                         "TESTING AND ADJUSTING.pdf")
        self.assertEqual(sb.restore_path({"title": "Wiring", "group": "Diagram / Electric"}),
                         "Diagram/Electric/Wiring.pdf")
        self.assertEqual(sb.restore_path({"title": "SM PC210"}), "SM PC210.pdf")

    def test_safe_path_refuses_escapes(self):
        folder = Path("/s/PC210")
        self.assertEqual(sb.safe_path(folder, "Diagram/a.pdf"), folder / "Diagram" / "a.pdf")
        for bad in ("../x.pdf", "/etc/x.pdf", "a.txt", "a/../../b.pdf"):
            with self.assertRaises(sb.JobError):
                sb.safe_path(folder, bad)

    def test_only_settings_and_apl_are_read_from_source(self):
        self.assertTrue(sb.is_setting("source/SECTION TRACK/EXCAVATOR/PC210/spek-hapus.txt"))
        self.assertTrue(sb.is_setting("source/SECTION TRACK/APL/PC210/apl.xlsx"))
        self.assertFalse(sb.is_setting("source/SECTION TRACK/EXCAVATOR/CAT395/T&A/susunan.txt"))
        self.assertFalse(sb.is_setting("source/PC210/manual.pdf"))


class ApplyActionsTest(unittest.TestCase):
    def test_put_delete_settings(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "PC210"
            folder.mkdir()
            (folder / "Old.pdf").write_text("old")
            fetched = []

            def fetch(key, target, password):
                fetched.append(key)
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(key)

            sb.apply_actions(folder, [
                {"op": "put", "path": "Diagram/New.pdf", "object": "inbox/1/1.pdf"},
                {"op": "delete", "path": "Old.pdf"},
                {"op": "settings", "spek_hapus": "Foo\nBar*", "name": "PC210-10M0"},
            ], fetch)
            self.assertEqual(fetched, ["inbox/1/1.pdf"])
            self.assertTrue((folder / "Diagram" / "New.pdf").exists())
            self.assertFalse((folder / "Old.pdf").exists())
            self.assertEqual((folder / "spek-hapus.txt").read_text(), "Foo\nBar*\n")
            self.assertEqual(json.loads((folder / "unit.json").read_text())["name"], "PC210-10M0")

    def test_apl_jobs_take_sheets_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            (folder / "Old.xlsx").write_text("old")
            sb.apply_actions(folder, [{"op": "delete", "path": "Old.xlsx"}], None, ".xlsx")
            self.assertFalse((folder / "Old.xlsx").exists())
            for bad in ("x.pdf", "Sub/x.xlsx"):
                with self.assertRaises(sb.JobError):
                    sb.apply_actions(folder, [{"op": "delete", "path": bad}], None, ".xlsx")

    def test_a_locked_pdf_needs_its_password(self):
        import pymupdf

        with tempfile.TemporaryDirectory() as tmp:
            locked = Path(tmp) / "locked.pdf"
            doc = pymupdf.open()
            doc.new_page()
            doc.save(locked, encryption=pymupdf.PDF_ENCRYPT_AES_256, user_pw="a", owner_pw="b")

            class Bucket:
                def download(self, key, target):
                    Path(target).write_bytes(Path(key).read_bytes())

            run = sb.Run(Bucket(), Path(tmp) / "work")
            with self.assertRaisesRegex(sb.JobError, "dikunci password"):
                run.fetch_upload(str(locked), Path(tmp) / "SM.pdf")
            with self.assertRaisesRegex(sb.JobError, "Password SM.pdf salah"):
                run.fetch_upload(str(locked), Path(tmp) / "SM.pdf", "x")
            run.fetch_upload(str(locked), Path(tmp) / "SM.pdf", "a")

    def test_passwords_come_from_the_uploads_only(self):
        jobs = [
            sb.Job("j1", "PC210", "TRACK", "", [{"op": "put", "path": "T/a.pdf", "object": "o", "password": "p"},
                                                {"op": "put", "path": "b.pdf", "object": "o"}]),
            sb.Job("j2", "PC210", "TRACK", "", [{"op": "delete", "path": "c.pdf"}]),
        ]
        self.assertEqual(sb.job_passwords(jobs), {"PC210/T/a.pdf": "p"})

    def test_deleting_a_missing_file_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(sb.JobError):
                sb.apply_actions(Path(tmp), [{"op": "delete", "path": "x.pdf"}], None)

    def test_a_failing_job_fails_alone_and_changes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            folders = {u: Path(tmp) / u for u in ("PC210", "PC500", "D85")}
            (folders["PC500"]).mkdir()
            (folders["PC500"] / "a.pdf").write_text("a")
            bucket = FakeBucket({})
            jobs = [
                # deletes a.pdf, then fails: a.pdf must stay for j3
                sb.Job("j1", "PC500", "TRACK", "", [{"op": "delete", "path": "a.pdf"},
                                                    {"op": "delete", "path": "x.pdf"}]),
                sb.Job("j2", "PC210", "TRACK", "", [{"op": "settings", "spek_hapus": "Foo"}]),
                sb.Job("j3", "PC500", "TRACK", "", [{"op": "settings", "spek_hapus": "Bar"}]),
                sb.Job("j4", "D85", "TRACK", "", [{"op": "delete", "path": "x.pdf"}]),
            ]
            built = {"PC210", "PC500", "D85"}
            left = sb.apply_jobs(bucket, jobs, folders, built, None)
            self.assertEqual([j.id for j in left], ["j2", "j3"])
            self.assertEqual(built, {"PC210", "PC500"})  # D85 has nothing left to build
            for job in ("j1", "j4"):
                status = json.loads(bucket.objects[f"build-status/{job}.json"])
                self.assertEqual((status["state"], status["step"]), ("failed", "building"))
            self.assertTrue((folders["PC500"] / "a.pdf").exists())
            self.assertEqual((folders["PC500"] / "spek-hapus.txt").read_text(), "Bar\n")


class CatalogChecksTest(unittest.TestCase):
    def test_other_units_must_stay_the_same(self):
        sheets = [sheet("PC210", "a.xlsx"), sheet("D85", "b.xlsx")]
        old = {"units": [unit("PC210", ("sm", "a")), unit("D85", ("sm", "b"))], "apl": sheets}
        good = {"units": [unit("PC210", ("sm", "c")), unit("D85", ("sm", "b"))], "apl": sheets}
        self.assertEqual(sb.catalog_problems(old, good, {"PC210"}), [])

        bad = {"units": [unit("PC210"), unit("D85", ("sm", "x"))], "apl": sheets[:1]}
        problems = sb.catalog_problems(old, bad, {"PC210"})
        self.assertEqual(len(problems), 3)  # D85 changed, PC210 empty, APL dropped

    def test_apl_sheets_change_only_as_asked(self):
        old = {"units": [], "apl": [sheet("PC210", "a.xlsx"), sheet("PC210", "b.xlsx")]}
        new = {"units": [], "apl": [sheet("PC210", "a.xlsx"), sheet("PC210", "c.xlsx")]}
        asked = {("TRACK", "PC210", "b.xlsx"): "delete", ("TRACK", "PC210", "c.xlsx"): "put"}
        self.assertEqual(sb.catalog_problems(old, new, set(), asked), [])
        # c.xlsx did not convert, and nobody asked to delete b.xlsx
        problems = sb.catalog_problems(old, {"units": [], "apl": old["apl"][:1]}, set(),
                                       {("TRACK", "PC210", "c.xlsx"): "put"})
        self.assertEqual(problems, ["APL b.xlsx hilang dari katalog", "c.xlsx tidak bisa dibaca sebagai APL"])

    def test_removed_and_replaced(self):
        old = {"units": [unit("PC210", ("sm", "a"), ("omm", "b"), ("pb", "c")), unit("D85", ("sm", "d"))]}
        new = {"units": [unit("PC210", ("sm", "a"), ("omm", "e")), unit("D85", ("sm", "d"))]}
        removed, replaced = sb.removed_and_replaced(old, new, {"PC210"})
        self.assertEqual(removed, ["units/PC210/pb.pdf", "units/PC210/pb.sqlite"])
        self.assertEqual(sorted(replaced), ["units/PC210/omm.pdf", "units/PC210/pb.pdf"])
        self.assertEqual(replaced["units/PC210/pb.pdf"]["source_path"], "pb.pdf")


if __name__ == "__main__":
    unittest.main()
