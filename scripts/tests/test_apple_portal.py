"""The portal report never keeps a tester's email, and an id already filed is not filed again."""

import importlib.util
import unittest
from pathlib import Path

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


if __name__ == "__main__":
    unittest.main()
