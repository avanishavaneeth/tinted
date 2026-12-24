#!/usr/bin/env python3
"""Self-contained tests for scripts/focusctl.py (fake vault, documents and Zen history)."""
import datetime as dt, json, os, sqlite3, subprocess, sys, tempfile, unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "focusctl.py"


class FocusCtl(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        (self.tmp / "vault").mkdir(); (self.tmp / "docs/sub").mkdir(parents=True)
        (self.tmp / "docs/maths.md").write_text("integral calculus\n")
        (self.tmp / "focus.json").write_text(json.dumps({"vault": str(self.tmp / "vault"), "documents": [str(self.tmp / "docs")], "catchUpRatio": 0.5}))
        con = sqlite3.connect(self.tmp / "places.sqlite")
        con.execute("create table moz_places(id integer primary key,url text)")
        con.execute("create table moz_historyvisits(id integer primary key,place_id integer,visit_date integer)")
        con.execute("insert into moz_places values(1,'https://www.youtube.com/watch?v=1')")
        base = dt.datetime(2026, 12, 20, 9, 0)
        for i in range(30):   # 30 visits, 8 minutes apart = 240 min of YouTube
            con.execute("insert into moz_historyvisits(place_id,visit_date) values(1,?)", (int((base + dt.timedelta(minutes=8 * i)).timestamp() * 1e6),))
        con.commit(); con.close()
        self.env = dict(os.environ, IRODORI_FOCUS_DIR=str(self.tmp / "state"), IRODORI_FOCUS_CONFIG=str(self.tmp / "focus.json"),
                        IRODORI_ZEN_DB=str(self.tmp / "places.sqlite"), IRODORI_NOW="2026-12-20T15:00:00", IRODORI_NO_OPEN="1")

    def run_cmd(self, *args, env=None):
        out = subprocess.run([sys.executable, str(SCRIPT), *args], env=env or self.env, capture_output=True, text=True)
        return json.loads(out.stdout)

    def test_log_and_stats(self):
        self.run_cmd("log", "--kind", "focus", "--seconds", "1500", "--label", "Maths")
        self.run_cmd("log", "--kind", "break", "--seconds", "300")
        self.assertTrue(self.run_cmd("log", "--seconds", "2")["skipped"])
        (self.tmp / "state/sessions.jsonl").open("a").write("not json\n")
        s = self.run_cmd("stats")
        self.assertEqual(s["todayMinutes"], 25)            # breaks do not count, bad lines ignored
        self.assertEqual(s["hours"][14], 25)
        self.assertEqual(s["labels"][0]["label"], "Maths")

    def test_coach_uses_youtube(self):
        s = self.run_cmd("stats")
        self.assertTrue(s["screen"]["available"])
        self.assertGreater(s["screen"]["youtubeMinutes"], 200)
        c = s["coach"]
        self.assertGreater(c["targetMinutes"], 120)         # extra study for the YouTube time
        self.assertLessEqual(c["targetMinutes"], 360)
        self.assertIn("YouTube", c["message"])

    def test_coach_without_history(self):
        env = dict(self.env, IRODORI_ZEN_DB=str(self.tmp / "missing.sqlite"))
        c = self.run_cmd("stats", env=env)["coach"]
        self.assertEqual(c["targetMinutes"], 120)

    def test_notes(self):
        r = self.run_cmd("note-add", "first idea")
        self.assertTrue(r["ok"] and r["created"])
        self.run_cmd("note-add", "second\nline two")
        text = Path(r["file"]).read_text()
        self.assertIn("- 15:00 first idea", text); self.assertIn("  line two", text)
        self.assertEqual(len(self.run_cmd("note-list")["notes"][0]["items"]), 2)
        self.assertIn("obsidian://open?vault=vault", self.run_cmd("note-open")["opened"])

    def test_files_stay_inside_documents(self):
        self.assertEqual(self.run_cmd("search", "maths")["items"][0]["name"], "maths.md")
        self.assertEqual(self.run_cmd("search", "calculus", "--content")["items"][0]["match"], "content")
        self.assertFalse(self.run_cmd("ls", "/etc")["ok"])
        self.assertFalse(self.run_cmd("open", "/etc/passwd")["ok"])
        self.assertFalse(self.run_cmd("ls", str(self.tmp / "docs/../..") )["ok"])


if __name__ == "__main__":
    unittest.main()
