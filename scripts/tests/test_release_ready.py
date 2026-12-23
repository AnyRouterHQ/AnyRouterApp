"""A release is ready only when no TestFlight upload is on its way. Run: python3 -m unittest discover -s scripts/tests -p 'test_release_ready.py'"""

import contextlib
import importlib.util
import io
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("release_ready", HERE.parent / "release-ready.py")
ready = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ready)

TITLE = "chore(main): release 0.1.9"
BODY = "## 0.1.9\n\n### Features\n\n* **ui:** a new screen\n"


class ReleaseReadyTests(unittest.TestCase):
    def test_an_upload_that_has_not_finished_holds_the_release(self):
        for status, words in (("queued", "queued"), ("waiting", "waiting"), ("pending", "pending"),
                              ("requested", "requested"), ("in_progress", "in progress")):
            with self.subTest(status):
                self.assertEqual(ready.decide(TITLE, BODY, "success", status),
                                 (False, f"A TestFlight upload is {words}. Wait until it finishes."))

    def test_no_upload_or_a_finished_one_does_not_hold_it(self):
        for status in ("", "completed"):
            with self.subTest(status):
                self.assertTrue(ready.decide(TITLE, BODY, "success", status)[0])

    def run_main(self, uploads):
        def gh_json(args):
            if args[0] == "pr":
                return [{"number": 1, "title": TITLE, "body": BODY, "headRefName": "release-please--branches--main"}]
            if "ci.yml" in args:
                return [{"status": "completed", "conclusion": "success"}]
            # Newest first and cut at --limit, like gh.
            return [{"status": status} for status in uploads][:int(args[args.index("--limit") + 1])]
        out = io.StringIO()
        with mock.patch.object(ready, "gh_json", gh_json), contextlib.redirect_stdout(out):
            code = ready.main()
        return code, out.getvalue()

    def test_an_older_upload_that_still_waits_holds_the_release(self):
        code, out = self.run_main(["completed", "queued"])
        self.assertEqual(code, 1)
        self.assertIn("NOT READY", out)
        self.assertIn("A TestFlight upload is queued.", out)

    def test_ready_when_every_upload_finished(self):
        code, out = self.run_main(["completed", "completed"])
        self.assertEqual(code, 0)
        self.assertTrue(out.startswith("READY"))


if __name__ == "__main__":
    unittest.main()
