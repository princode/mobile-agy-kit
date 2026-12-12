#!/usr/bin/env python3
"""Unit tests for bin/brain-remind."""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

KIT_ROOT = Path(__file__).resolve().parent.parent
BIN_REMIND = KIT_ROOT / "bin" / "brain-remind"


class TestBrainRemind(unittest.TestCase):
    def setUp(self) -> None:
        self.tmpdir = tempfile.TemporaryDirectory()
        self.rem_file = Path(self.tmpdir.name) / "reminders.json"

    def tearDown(self) -> None:
        self.tmpdir.cleanup()

    def run_cli(
        self,
        *args: str,
        today: str = "2026-12-12",
        stdin_text: str | None = None,
    ) -> subprocess.CompletedProcess:
        cmd = [
            "python3",
            str(BIN_REMIND),
            "--file",
            str(self.rem_file),
            "--today",
            today,
            "--no-color",
            *args,
        ]
        return subprocess.run(
            cmd,
            input=stdin_text,
            text=True,
            capture_output=True,
            check=False,
        )

    def list_json(self, today: str = "2026-12-12") -> list[dict]:
        p = self.run_cli("list", "--json", today=today)
        self.assertEqual(p.returncode, 0, p.stderr)
        return json.loads(p.stdout)["reminders"]

    def test_daily_done_undo_and_next_day(self) -> None:
        p = self.run_cli("add", "喝水拉伸", "--schedule", "daily", "--id", "stretch", today="2026-12-12")
        self.assertEqual(p.returncode, 0, p.stderr)

        items = self.list_json("2026-12-12")
        self.assertEqual(items[0]["status"], "due")
        self.assertTrue(items[0]["alert"])

        # Check off -> muted
        p = self.run_cli("done", "stretch", today="2026-12-12")
        self.assertEqual(p.returncode, 0, p.stderr)
        items = self.list_json("2026-12-12")
        self.assertEqual(items[0]["status"], "done")
        self.assertFalse(items[0]["alert"])

        # Undo -> due again
        p = self.run_cli("undo", "stretch", today="2026-12-12")
        self.assertEqual(p.returncode, 0, p.stderr)
        items = self.list_json("2026-12-12")
        self.assertEqual(items[0]["status"], "due")

        # Done today, due again tomorrow
        self.run_cli("done", "stretch", today="2026-12-12")
        items_next = self.list_json("2026-12-13")
        self.assertEqual(items_next[0]["status"], "due")
        self.assertTrue(items_next[0]["alert"])

    def test_monthly_overdue_leap_year_and_year_boundary(self) -> None:
        # Created on 2026-12-01, due day 10, checked on 2026-12-12 -> overdue 2 days
        p = self.run_cli(
            "add", "还信用卡", "--schedule", "monthly", "--day", "10", "--lead", "3", "--id", "card",
            today="2026-12-01",
        )
        self.assertEqual(p.returncode, 0, p.stderr)

        items = self.list_json("2026-12-12")
        self.assertEqual(items[0]["status"], "overdue")
        self.assertEqual(items[0]["days_delta"], -2)
        self.assertEqual(items[0]["period_key"], "2026-12")

        # Check off overdue -> muted
        self.run_cli("done", "card", today="2026-12-12")
        items = self.list_json("2026-12-12")
        self.assertEqual(items[0]["status"], "done")
        self.assertFalse(items[0]["alert"])

        # Month-end clamping: day 31 in non-leap Feb 2026 -> Feb 28; leap Feb 2028 -> Feb 29
        self.run_cli(
            "add", "月末结账", "--schedule", "monthly", "--day", "31", "--lead", "2", "--id", "eom",
            today="2026-01-01",
        )
        # Mark Jan done so Feb is active
        self.run_cli("done", "eom", "--period", "2026-01", today="2026-01-31")
        feb26 = {r["id"]: r for r in self.list_json("2026-02-28")}["eom"]
        self.assertEqual(feb26["status"], "due")
        self.assertEqual(feb26["due_date"], "2026-02-28")

        self.run_cli("done", "eom", "--period", "2028-01", today="2028-01-31")
        feb28 = {r["id"]: r for r in self.list_json("2028-02-29")}["eom"]
        self.assertEqual(feb28["status"], "due")
        self.assertEqual(feb28["due_date"], "2028-02-29")

        # Year boundary lookahead: day 1, lead 3 checked on Dec 30 -> upcoming 2027-01-01
        self.run_cli(
            "add", "房租", "--schedule", "monthly", "--day", "1", "--lead", "3", "--id", "rent",
            today="2026-12-01",
        )
        self.run_cli("done", "rent", "--period", "2026-12", today="2026-12-01")
        dec30 = {r["id"]: r for r in self.list_json("2026-12-30")}["rent"]
        self.assertEqual(dec30["status"], "upcoming")
        self.assertEqual(dec30["due_date"], "2027-01-01")
        self.assertEqual(dec30["days_delta"], 2)
        self.assertEqual(dec30["period_key"], "2027-01")

        # Early check-in during lead window silences 2027-01 immediately
        self.run_cli("done", "rent", today="2026-12-30")
        dec30_after = {r["id"]: r for r in self.list_json("2026-12-30")}["rent"]
        self.assertEqual(dec30_after["status"], "done")
        self.assertFalse(dec30_after["alert"])

    def test_weekly_cn_alias_overdue_and_creation_guard(self) -> None:
        # 2026-12-12 is Saturday (weekday 6)
        # Added on Saturday for Monday (weekday 1): should NOT falsely mark past Monday overdue
        p = self.run_cli(
            "add", "周一晨会", "--schedule", "weekly", "--weekday", "周一", "--lead", "2", "--id", "mon-sync",
            today="2026-12-12",
        )
        self.assertEqual(p.returncode, 0, p.stderr)
        sat = self.list_json("2026-12-12")[0]
        self.assertEqual(sat["status"], "upcoming")
        self.assertEqual(sat["due_date"], "2026-12-14")
        self.assertEqual(sat["days_delta"], 2)

        # On Wednesday 2026-12-16 if not done -> overdue by 2 days
        wed = self.list_json("2026-12-16")[0]
        self.assertEqual(wed["status"], "overdue")
        self.assertEqual(wed["days_delta"], -2)

        # Done silences it
        self.run_cli("done", "mon-sync", today="2026-12-16")
        wed_done = self.list_json("2026-12-16")[0]
        self.assertEqual(wed_done["status"], "done")
        self.assertFalse(wed_done["alert"])

    def test_once_lifecycle_and_remove(self) -> None:
        p = self.run_cli(
            "add", "续费域名", "--schedule", "once", "--date", "2026-12-15", "--lead", "3", "--id", "domain",
            today="2026-12-01",
        )
        self.assertEqual(p.returncode, 0, p.stderr)

        self.assertEqual(self.list_json("2026-12-10")[0]["status"], "future")
        self.assertEqual(self.list_json("2026-12-12")[0]["status"], "upcoming")
        self.assertEqual(self.list_json("2026-12-15")[0]["status"], "due")
        self.assertEqual(self.list_json("2026-12-18")[0]["status"], "overdue")
        self.assertEqual(self.list_json("2026-12-18")[0]["days_delta"], -3)

        self.run_cli("done", "domain", today="2026-12-18")
        self.assertEqual(self.list_json("2026-12-20")[0]["status"], "done")

        self.run_cli("undo", "domain", today="2026-12-20")
        self.assertEqual(self.list_json("2026-12-20")[0]["status"], "overdue")

        p = self.run_cli("rm", "domain", today="2026-12-20")
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertEqual(self.list_json("2026-12-20"), [])

    def test_banner_and_sessionstart_hook_contract(self) -> None:
        self.run_cli(
            "add", "缴电费", "--schedule", "monthly", "--day", "10", "--lead", "2", "--id", "power",
            today="2026-12-01",
        )

        # Banner shows overdue alert & check-in hint
        b = self.run_cli("banner", "--width", "48", today="2026-12-12")
        self.assertEqual(b.returncode, 0, b.stderr)
        self.assertIn("超期2天", b.stdout)
        self.assertIn("power", b.stdout)
        self.assertIn("brain-remind done", b.stdout)

        # SessionStart hook returns strict protojson camelCase payload
        stdin_payload = json.dumps({
            "conversationId": "test-conv",
            "cwd": str(self.rem_file.parent),
            "workspacePaths": [str(self.rem_file.parent)],
            "hookEventName": "SessionStart",
        })
        h = self.run_cli("hook", today="2026-12-12", stdin_text=stdin_payload)
        self.assertEqual(h.returncode, 0, h.stderr)
        out = json.loads(h.stdout)
        self.assertEqual(set(out.keys()), {"injectSteps"})
        self.assertEqual(len(out["injectSteps"]), 1)
        sys_msg = out["injectSteps"][0]["systemMessage"]["systemMessage"]
        self.assertIn("缴电费", sys_msg)
        self.assertIn("超期 2 天", sys_msg)

        # After done, hook returns {} and --quiet-if-empty banner outputs nothing
        self.run_cli("done", "power", today="2026-12-12")
        h2 = self.run_cli("hook", today="2026-12-12", stdin_text=stdin_payload)
        self.assertEqual(h2.returncode, 0)
        self.assertEqual(json.loads(h2.stdout), {})

        b2 = self.run_cli("banner", "--quiet-if-empty", today="2026-12-12")
        self.assertEqual(b2.returncode, 0)
        self.assertEqual(b2.stdout.strip(), "")

        # Malformed stdin never crashes hook (fail-open exit 0)
        h3 = self.run_cli("hook", today="2026-12-12", stdin_text="{broken-json")
        self.assertEqual(h3.returncode, 0)
        self.assertEqual(json.loads(h3.stdout), {})


if __name__ == "__main__":
    unittest.main()
