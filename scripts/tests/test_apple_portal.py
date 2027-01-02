"""The portal report never keeps a tester's email, an id already filed is not filed again,
and a crash issue carries its crash log without anything personal."""

import importlib.util
import json
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("apple_portal", HERE.parent / "apple_portal.py")
portal = importlib.util.module_from_spec(spec)
spec.loader.exec_module(portal)


class ApplePortalTests(unittest.TestCase):
    def test_email_is_dropped_and_the_id_is_kept(self):
        payload = {
            "data": [{
                "id": "crash-1",
                "attributes": {
                    "comment": "Quit on the download banner",
                    "email": "person@example.com",
                    "deviceModel": "iPhone17,1",
                    "testerEmail": "other@example.com",
                },
            }]
        }
        row = portal.rows_from(payload, "crash")[0]
        self.assertEqual(row["id"], "crash-1")
        self.assertNotIn("email", row["attributes"])
        self.assertNotIn("testerEmail", row["attributes"])
        self.assertEqual(row["attributes"]["deviceModel"], "iPhone17,1")
        self.assertNotIn("person@example.com", portal.issue_body(row))
        self.assertIn("apple-portal-id: crash-1", portal.issue_body(row))

    def test_a_screenshot_url_is_not_written_into_the_issue(self):
        payload = {
            "data": [{
                "id": "note-1",
                "attributes": {
                    "comment": "Title is overflow",
                    "email": "person@example.com",
                    "screenshots": [{"url": "https://example.invalid/signed?token=secret"}],
                },
            }]
        }
        row = portal.rows_from(payload, "feedback")[0]
        body = portal.issue_body(row)
        self.assertIn("Title is overflow", body)
        self.assertNotIn("screenshots", body)
        self.assertNotIn("token=secret", body)
        self.assertIn("betaFeedbackScreenshotSubmissions", portal.ENDPOINTS[1][1])

    def test_an_id_already_on_an_issue_is_not_opened_again(self):
        rows = [{"kind": "crash", "id": "crash-1", "attributes": {"comment": "Quit"}}]
        known = portal.ids_in_issues([{"body": "apple-portal-id: crash-1\nkind: crash\n"}])
        self.assertEqual(portal.pending(rows, known), [])
        self.assertEqual(
            portal.pending(rows + [{"kind": "feedback", "id": "note-2", "attributes": {}}], known),
            [{"kind": "feedback", "id": "note-2", "attributes": {}}],
        )

    def test_a_feedback_comment_is_not_titled_as_a_crash(self):
        title = portal.issue_title({"kind": "feedback", "id": "n", "attributes": {"comment": "The picker clips"}})
        self.assertTrue(title.startswith("feedback(testflight):"))
        self.assertIn("picker clips", title)


def crash_log(frames: int = 3) -> str:
    stack = "\n".join(
        f"{n}   AnyRouter   \t0x000000010{n:04x}  frame{n} + {n * 4}" for n in range(frames)
    )
    return (
        "Incident Identifier: 11111111-2222-3333-4444-555555555555\n"
        "Hardware Model:      iPhone17,1\n"
        "Version:             0.1.2 (45)\n"
        "Exception Type:  EXC_BAD_ACCESS (SIGSEGV)\n"
        "Exception Codes: KERN_INVALID_ADDRESS at 0x0000000000000010\n"
        "Termination Reason: SIGNAL 11 Segmentation fault: 11\n"
        "Triggered by Thread:  0\n"
        "\n"
        "Thread 0 name:  Dispatch queue: com.apple.main-thread\n"
        "Thread 0 Crashed:\n"
        f"{stack}\n"
        "\n"
        "Thread 1:\n"
        "0   libsystem_kernel.dylib   0x1 mach_msg + 8\n"
    )


def fake_call(log_code=200, build_code=200, text=None):
    def call(auth, method, path):
        assert method == "GET"
        if path.endswith("/crashLog"):
            body = {"data": {"type": "betaCrashLogs", "attributes": {"logText": crash_log() if text is None else text}}}
            return log_code, body if log_code == 200 else {}
        body = {
            "data": {"type": "builds", "attributes": {"version": "45"}},
            "included": [{"type": "preReleaseVersions", "attributes": {"version": "0.1.2"}}],
        }
        return build_code, body if build_code == 200 else {}
    return call


class SanitizerTests(unittest.TestCase):
    def test_personal_values_are_removed(self):
        text = (
            "mail jane@example.com from 10.0.0.12 and 2001:db8::1 and ::1 and "
            "fe80:0:0:0:1:2:3:4 at /Users/jane/Dev/App.swift and "
            "/var/mobile/Containers/Data/Application/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE/Documents/x"
        )
        clean = portal.sanitize(text)
        for leaked in ("jane", "example.com", "10.0.0.12", "2001:db8", "fe80", "AAAAAAAA"):
            self.assertNotIn(leaked, clean)
        self.assertIn("/Users/<user>/Dev/App.swift", clean)
        self.assertIn("/var/mobile/Containers/Data/Application/<id>/Documents/x", clean)
        self.assertEqual(clean.count("<ip>"), 4)

    def test_times_versions_and_symbols_are_kept(self):
        text = "2026-12-03T10:11:12.123+00:00 build 0.1.2 (45) iOS 26.0.1 std::vector Foo::bar 999.1.1.1"
        self.assertEqual(portal.sanitize(text), text)

    def test_cap_keeps_the_head_and_says_it_cut(self):
        self.assertEqual(portal.cap("short", 10), "short")
        cut = portal.cap("x" * 100, 40)
        self.assertLessEqual(len(cut), 40)
        self.assertTrue(cut.startswith("xxxx"))
        self.assertTrue(cut.endswith("(truncated)"))


class CrashLogTests(unittest.TestCase):
    def test_header_and_crashed_thread_frames_are_picked(self):
        parsed = portal.parse_crash_log(crash_log())
        self.assertEqual(parsed["version"], "0.1.2 (45)")
        self.assertIn(("Exception Type", "EXC_BAD_ACCESS (SIGSEGV)"), parsed["headers"])
        self.assertIn(("Triggered by Thread", "0"), parsed["headers"])
        self.assertEqual(parsed["thread"], "Thread 0 Crashed")
        self.assertEqual(len(parsed["frames"]), 3)
        self.assertNotIn("mach_msg", " ".join(parsed["frames"]))

    def test_only_the_first_thirty_frames_are_kept(self):
        self.assertEqual(len(portal.parse_crash_log(crash_log(60))["frames"]), portal.MAX_FRAMES)

    def test_the_triggered_thread_is_used_when_no_thread_says_crashed(self):
        text = "Triggered by Thread: 2\n\nThread 1:\n0 a 0x1 one + 1\n\nThread 2:\n0 b 0x2 two + 2\n"
        parsed = portal.parse_crash_log(text)
        self.assertEqual(parsed["frames"], ["0 b 0x2 two + 2"])
        self.assertEqual(parsed["thread"], "Thread 2")

    def test_a_log_without_a_crashed_thread_has_no_frames(self):
        parsed = portal.parse_crash_log("Exception Type: EXC_CRASH\n")
        self.assertEqual(parsed["frames"], [])
        self.assertEqual(parsed["thread"], "")
        self.assertEqual(portal.parse_crash_log("")["headers"], [])

    def test_build_label(self):
        both = {"data": {"attributes": {"version": "45"}}, "included": [{"type": "preReleaseVersions", "attributes": {"version": "0.1.2"}}]}
        self.assertEqual(portal.build_label(both), "0.1.2 (45)")
        self.assertEqual(portal.build_label({"data": {"attributes": {"version": "45"}}}), "45")
        self.assertEqual(portal.build_label({"included": ["x", {"type": "preReleaseVersions", "attributes": {"version": "0.1.2"}}]}), "0.1.2")
        self.assertEqual(portal.build_label({}), "")

    def test_build_id_comes_from_the_build_relationship(self):
        item = {"id": "c1", "relationships": {"build": {"data": {"type": "builds", "id": "b9"}}}}
        self.assertEqual(portal.rows_from({"data": [item]}, "crash")[0]["build_id"], "b9")
        self.assertEqual(portal.rows_from({"data": [{"id": "c2"}]}, "crash")[0]["build_id"], "")

    def test_extra_reads_the_build_and_the_log(self):
        extra = portal.crash_extra(fake_call(), "t", {"id": "c1", "build_id": "b9"})
        self.assertEqual(extra["build"], "0.1.2 (45)")
        self.assertIn("EXC_BAD_ACCESS", extra["log"])
        self.assertEqual(extra["notes"], [])

    def test_a_failed_call_is_a_note_and_the_rest_still_works(self):
        extra = portal.crash_extra(fake_call(build_code=404), "t", {"id": "c1", "build_id": "b9"})
        self.assertEqual(extra["build"], "")
        self.assertEqual(extra["notes"], ["build b9 404"])
        self.assertIn("EXC_BAD_ACCESS", extra["log"])
        extra = portal.crash_extra(fake_call(log_code=404), "t", {"id": "c1", "build_id": ""})
        self.assertEqual(extra["log"], "")
        self.assertEqual(extra["notes"], ["crash log c1 404"])

    def test_the_issue_body_carries_the_log_and_nothing_personal(self):
        row = {"kind": "crash", "id": "c1", "attributes": {"comment": "mail jane@example.com"}, "build_id": "b9"}
        text = crash_log() + "Thread 0 Crashed:\n"
        extra = {"build": "0.1.2 (45)", "log": text.replace("frame1", "/Users/jane/App 10.1.2.3"), "notes": []}
        body = portal.issue_body(row, extra)
        self.assertIn("apple-portal-id: c1", body)
        self.assertTrue(any(line.startswith(portal.LOG_MARKER) for line in body.splitlines()))
        self.assertIn("build: 0.1.2 (45)", body)
        self.assertIn("Exception Type: EXC_BAD_ACCESS (SIGSEGV)", body)
        self.assertIn("Triggered by Thread: 0", body)
        self.assertIn("Thread 0 Crashed, first 30 frames:", body)
        self.assertIn("frame2 + 8", body)
        for leaked in ("jane", "10.1.2.3", "Incident Identifier", "iPhone17,1"):
            self.assertNotIn(leaked, body)

    def test_a_crash_without_a_log_is_marked_as_waiting(self):
        row = {"kind": "crash", "id": "c1", "attributes": {}, "build_id": ""}
        body = portal.issue_body(row, {"build": "", "log": "", "notes": []})
        self.assertIn("build: unknown", body)
        self.assertIn("not available", body)
        self.assertNotIn(portal.LOG_MARKER, body)

    def test_a_log_with_no_crashed_thread_says_so_and_uses_the_log_version(self):
        section = portal.crash_section({"build": "", "log": "Version: 1.0 (2)\nException Type: EXC_CRASH\n", "notes": []})
        self.assertIn("build: 1.0 (2)", section)
        self.assertIn("crashed thread: not found", section)

    def test_the_body_is_capped(self):
        row = {"kind": "crash", "id": "c1", "attributes": {"comment": "x" * 4000, "note": "y" * 4000}, "build_id": ""}
        body = portal.issue_body(row, {"build": "1", "log": crash_log(60), "notes": []})
        self.assertLessEqual(len(body), portal.MAX_BODY)
        self.assertIn("(truncated)", body)
        self.assertIn(portal.LOG_MARKER, body)
        long_frame = {"build": "1", "log": "Triggered by Thread: 0\nThread 0 Crashed:\n" + "a" * 900 + "\n", "notes": []}
        self.assertLessEqual(max(len(line) for line in portal.crash_section(long_frame).splitlines()), portal.MAX_LINE + 1)


class FileNewTests(unittest.TestCase):
    CRASHES = [
        {"kind": "crash", "id": "c1", "attributes": {}, "build_id": "b9"},
        {"kind": "feedback", "id": "f1", "attributes": {}, "build_id": ""},
    ]

    def run_file(self, issues, comments=None, call=None, rows=None):
        created = []
        with mock.patch.object(portal, "filed_issues", return_value=issues), \
             mock.patch.object(portal, "issue_comments", return_value=comments or []) as read, \
             mock.patch.object(portal, "gh_run", side_effect=lambda *args: created.append(args)):
            result = portal.file_new("o/r", rows or self.CRASHES, call or fake_call(), "t")
        return result, created, read

    def test_new_crash_and_new_feedback_are_opened_and_only_the_crash_has_a_log(self):
        (opened, commented, notes), created, _ = self.run_file([])
        self.assertEqual((opened, commented, notes), (["c1", "f1"], [], []))
        bodies = [args[args.index("--body") + 1] for args in created]
        self.assertIn(portal.LOG_MARKER, bodies[0])
        self.assertNotIn(portal.LOG_MARKER, bodies[1])

    def test_an_old_crash_issue_without_a_log_gets_one_comment(self):
        issues = [{"number": 82, "body": "apple-portal-id: c1\nkind: crash\n"}]
        (opened, commented, _), created, read = self.run_file(issues, rows=self.CRASHES[:1])
        self.assertEqual((opened, commented), ([], ["c1"]))
        self.assertEqual(created[0][:3], ("issue", "comment", "82"))
        self.assertIn("frame2 + 8", created[0][-1])
        read.assert_called_once_with("o/r", 82)

    def test_a_second_run_does_not_comment_again(self):
        issues = [{"number": 82, "body": "apple-portal-id: c1\nkind: crash\n"}]
        first, created, _ = self.run_file(issues, rows=self.CRASHES[:1])
        posted = created[0][-1]
        (_, commented, _), created, _ = self.run_file(issues, comments=["hello", posted], rows=self.CRASHES[:1])
        self.assertEqual((commented, created), ([], []))

    def test_an_issue_that_already_holds_the_log_is_left_alone(self):
        issues = [{"number": 7, "body": f"apple-portal-id: c1\n{portal.LOG_MARKER} attached\n"}]
        (opened, commented, _), created, read = self.run_file(issues, rows=self.CRASHES[:1])
        self.assertEqual((opened, commented, created), ([], [], []))
        read.assert_not_called()

    def test_feedback_issues_are_never_commented_and_a_missing_body_counts_as_empty(self):
        issues = [{"number": 8, "body": "apple-portal-id: f1\nkind: feedback\n"}, {"number": 9, "body": None}]
        (opened, commented, _), created, _ = self.run_file(issues, rows=self.CRASHES[1:])
        self.assertEqual((opened, commented, created), ([], [], []))

    def test_no_log_yet_means_no_comment_and_a_note(self):
        issues = [{"number": 82, "body": "apple-portal-id: c1\n"}]
        (_, commented, notes), created, _ = self.run_file(issues, call=fake_call(log_code=404), rows=self.CRASHES[:1])
        self.assertEqual((commented, created), ([], []))
        self.assertEqual(notes, ["crash log c1 404"])


class ScreenshotTests(unittest.TestCase):
    def test_only_https_urls_are_taken_and_they_stay_out_of_attributes(self):
        payload = {"data": [{"id": "n1", "attributes": {"screenshots": [
            {"url": "https://example.invalid/a"}, {"url": "http://x/b"}, {}]}}]}
        row = portal.rows_from(payload, "feedback")[0]
        self.assertEqual(row["shots"], ["https://example.invalid/a"])
        self.assertNotIn("screenshots", row["attributes"])

    def test_download_saves_files_and_a_dead_link_is_a_note(self):
        import tempfile
        rows = [{"id": "n/1", "shots": ["u1", "u2", "u3"]}]
        replies = {"u1": ("image/png", b"png"), "u2": ("text/html", b"x")}

        def get(url):
            if url not in replies:
                raise OSError("gone")
            return replies[url]

        with tempfile.TemporaryDirectory() as tmp:
            notes = portal.download_shots(rows, Path(tmp), get)
            self.assertEqual([p.name for p in Path(tmp).iterdir()], ["n_1-1.png"])
        self.assertEqual(rows[0]["saved"], 1)
        self.assertEqual(len(notes), 2)

    def test_existing_issue_gets_one_screenshot_comment_and_never_a_second(self):
        rows = [{"kind": "feedback", "id": "f1", "attributes": {}, "saved": 2}]
        issues = [{"number": 90, "body": "apple-portal-id: f1\n"}]
        created = []
        with mock.patch.object(portal, "filed_issues", return_value=issues), \
             mock.patch.object(portal, "issue_comments", return_value=[]), \
             mock.patch.object(portal, "gh_run", side_effect=lambda *a: created.append(a)):
            _, commented, _ = portal.file_new("o/r", rows, None, "t", "https://run")
        self.assertEqual(commented, ["f1"])
        self.assertIn("https://run", created[0][-1])
        with mock.patch.object(portal, "filed_issues", return_value=issues), \
             mock.patch.object(portal, "issue_comments", return_value=[created[0][-1]]), \
             mock.patch.object(portal, "gh_run", side_effect=lambda *a: created.append(a)):
            _, commented, _ = portal.file_new("o/r", rows, None, "t", "https://run")
        self.assertEqual((commented, len(created)), ([], 1))

    def test_a_new_issue_body_names_the_artifact(self):
        rows = [{"kind": "feedback", "id": "f2", "attributes": {}, "saved": 1}]
        created = []
        with mock.patch.object(portal, "filed_issues", return_value=[]), \
             mock.patch.object(portal, "gh_run", side_effect=lambda *a: created.append(a)):
            portal.file_new("o/r", rows, None, "t", "https://run")
        self.assertIn(portal.SHOT_MARKER, created[0][created[0].index("--body") + 1])


class SignatureTests(unittest.TestCase):
    """Apple answers 404 for the signatures of an app, so they are read build by build."""

    @staticmethod
    def call(auth, method, path):
        def hang(row_id, signature):
            return {"id": row_id, "attributes": {"diagnosticType": "HANGS", "signature": signature, "weight": 0.5}}
        if path.startswith("/v1/builds?"):
            return 200, {"data": [{"id": f"b{n}", "attributes": {"version": str(n)}} for n in (3, 2, 1)]}
        if path.startswith("/v1/builds/b3/diagnosticSignatures"):
            return 200, {"data": [hang("x3", "AnyRouter: draw + 1")]}
        if path.startswith("/v1/builds/b2/diagnosticSignatures"):
            return 200, {"data": [hang("x2", "AnyRouter: draw + 1"), hang("y2", "AnyRouter: load + 8")]}
        return (404, {}) if path.startswith("/v1/builds/") else (200, {"data": []})

    def test_one_backtrace_in_two_builds_is_one_report_of_the_newest(self):
        rows, errors = portal.collect(self.call, "t", "app")
        self.assertEqual([(r["attributes"]["signature"], r["attributes"]["build"]) for r in rows],
                         [("AnyRouter: draw + 1", "3"), ("AnyRouter: load + 8", "2")])
        self.assertEqual(len({r["id"] for r in rows}), 2)
        self.assertEqual(errors, ["diagnostic build 1 404"])
        self.assertEqual(portal.issue_title(rows[0]), "diagnostic(testflight): AnyRouter: draw + 1")

    def test_builds_that_cannot_be_listed_are_an_error(self):
        rows, errors = portal.collect(lambda *_: (500, {}), "t", "app")
        self.assertEqual((rows, errors[-1]), ([], "diagnostic builds 500"))


class GhTests(unittest.TestCase):
    def test_filed_issues_and_comments_read_json_from_gh(self):
        with mock.patch.object(portal, "gh_output", return_value='[{"number": 1, "body": "b"}]') as out:
            self.assertEqual(portal.filed_issues("o/r"), [{"number": 1, "body": "b"}])
            self.assertIn("number,body", out.call_args.args)
        comments = '{"comments": [{"body": "a"}, {"body": null}]}'
        with mock.patch.object(portal, "gh_output", return_value=comments):
            self.assertEqual(portal.issue_comments("o/r", 3), ["a", ""])
        with mock.patch.object(portal, "gh_output", return_value="{}"):
            self.assertEqual(portal.issue_comments("o/r", 3), [])

    def test_gh_helpers_call_the_gh_cli(self):
        with mock.patch.object(portal.subprocess, "check_output", return_value="out") as run:
            self.assertEqual(portal.gh_output("a", "b"), "out")
            run.assert_called_once_with(["gh", "a", "b"], text=True)
        with mock.patch.object(portal.subprocess, "run") as run:
            portal.gh_run("a")
            run.assert_called_once_with(["gh", "a"], check=True)


if __name__ == "__main__":
    unittest.main()
