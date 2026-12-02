"""A failed upload opens one issue. A later upload closes that same issue."""

import importlib.util
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location(
    "testflight_follow_up",
    HERE.parent.parent / ".github" / "scripts" / "testflight_follow_up.py",
)
follow = importlib.util.module_from_spec(spec)
spec.loader.exec_module(follow)


class TestFlightFollowUpTests(unittest.TestCase):
    def test_failure_and_a_missing_secret_open_an_issue(self):
        self.assertEqual(follow.action("failed"), "open")
        self.assertEqual(follow.action("skipped"), "open")

    def test_a_finished_upload_closes_the_issue(self):
        self.assertEqual(follow.action("uploaded"), "close")
        self.assertEqual(follow.action("cancelled"), "none")
        self.assertEqual(follow.action("started"), "none")

    def test_the_body_names_the_tag_and_tells_an_agent_to_pick_it_up(self):
        body = follow.issue_body("v0.1.4", "failed", "https://example.test/run/1", "88")
        self.assertIn("agent: pickup", body)
        self.assertIn("testflight-follow-up: v0.1.4", body)
        self.assertIn("Re-run the TestFlight workflow on the same tag `v0.1.4`", body)
        self.assertNotIn("ASC_KEY", body)

    def test_an_open_issue_for_the_tag_is_reused(self):
        issues = [
            {"number": 7, "body": "something else"},
            {"number": 9, "body": "testflight-follow-up: v0.1.4\n"},
        ]
        self.assertEqual(follow.open_issue_number(issues, "v0.1.4"), 9)
        self.assertIsNone(follow.open_issue_number(issues, "v0.1.5"))
