"""The App Store fill script keeps the version on 0.1.x, keeps secrets out of its log, and picks the right screenshots."""

import importlib.util
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("app_store", HERE.parent / "app_store.py")
store = importlib.util.module_from_spec(spec)
spec.loader.exec_module(store)


class AppStoreTests(unittest.TestCase):
    def test_the_version_stays_on_0_1(self):
        self.assertEqual(store.marketing_version("MARKETING_VERSION = 0.1.6 // x"), "0.1.6")
        with self.assertRaises(SystemExit):
            store.marketing_version("MARKETING_VERSION = 1.0.0")
        with self.assertRaises(SystemExit):
            store.marketing_version("nothing here")

    def test_only_changed_fields_are_written(self):
        self.assertEqual(store.differing({"a": 1, "b": 2}, {"a": 1, "b": 3}), {"b": 3})
        self.assertEqual(store.differing(None, {"a": 1}), {"a": 1})

    def test_secrets_never_reach_the_log(self):
        line = store.shown({"demoAccountPassword": "hunter2", "contactPhone": "+1 555", "notes": "hello"})
        self.assertNotIn("hunter2", line)
        self.assertNotIn("555", line)
        self.assertIn("notes='hello'", line)

    def test_screens_follow_the_listing_order_per_device(self):
        names = [
            "iPhone-17-Pro-Max-light-hub.png", "iPhone-17-Pro-Max-dark-hub.png", "iPhone-17-Pro-Max-light-empty-chat.png",
            "iPad-Pro-13-inch-(M5)-light-empty-chat.png", "iPad-mini-(A17-Pro)-light-empty-chat.png",
        ]
        self.assertEqual(store.pick_screens(names, ["empty-chat", "hub", "apps"], "iphone"),
                         ["iPhone-17-Pro-Max-light-empty-chat.png", "iPhone-17-Pro-Max-light-hub.png"])
        self.assertEqual(store.pick_screens(names, ["empty-chat"], "ipad"), ["iPad-Pro-13-inch-(M5)-light-empty-chat.png"])

    def test_png_size_reads_the_header(self):
        header = b"\x89PNG\r\n\x1a\n" + b"\x00\x00\x00\rIHDR" + (1320).to_bytes(4, "big") + (2868).to_bytes(4, "big")
        self.assertEqual(store.png_size(header), (1320, 2868))
        with self.assertRaises(ValueError):
            store.png_size(b"GIF89a" + b"\x00" * 20)

    def test_pricing_words_and_long_text_are_refused(self):
        good = {"name": "AnyRouter", "subtitle": "AI chat", "description": "x", "keywords": "ai,chat", "promotionalText": "p"}
        self.assertEqual(store.check_text(good), good)
        with self.assertRaises(SystemExit):
            store.check_text({**good, "subtitle": "Free AI chat"})
        with self.assertRaises(SystemExit):
            store.check_text({**good, "keywords": "a" * 101})

    def test_the_committed_listing_passes_its_own_checks(self):
        text = store.listing_text()
        self.assertEqual(text["name"], "AnyRouter")
        self.assertTrue(store.screen_order())
        self.assertNotIn("model-picker", store.screen_order(), "the picker shows prices and the word Free (2.3.7)")

    def test_age_rating_answers_only_known_fields_and_names_the_rest(self):
        usable, unknown, missing = store.age_rating_change(
            {"violenceRealistic": None, "gambling": False, "newQuestion": None},
            {"_comment": "x", "violenceRealistic": "NONE", "gambling": False, "lootBox": False})
        self.assertEqual(usable, {"violenceRealistic": "NONE", "gambling": False})
        self.assertEqual(unknown, ["lootBox"])
        self.assertEqual(missing, ["newQuestion"])

    def test_review_details_prefer_secrets_and_never_invent_a_phone(self):
        env = {"ASC_REVIEW_FIRST_NAME": "Ada", "ASC_REVIEW_DEMO_USER": "demo@example.com", "ASC_REVIEW_DEMO_PASSWORD": "pw"}
        beta = {"contactFirstName": "Beta", "contactEmail": "beta@example.com"}
        wanted, missing = store.review_fields(env, beta, "notes")
        self.assertEqual(wanted["contactFirstName"], "Ada")
        self.assertEqual(wanted["contactEmail"], "beta@example.com")
        self.assertNotIn("contactPhone", wanted)
        self.assertIn("contactPhone", missing)
        self.assertTrue(wanted["demoAccountRequired"])
        wanted, missing = store.review_fields({}, {}, "notes")
        self.assertFalse(wanted["demoAccountRequired"])
        self.assertIn("demo account", missing)

    def test_the_account_holder_fills_name_and_email_only(self):
        users = [{"attributes": {"roles": ["DEVELOPER"], "firstName": "Dev", "username": "dev@example.com"}},
                 {"attributes": {"roles": ["ACCOUNT_HOLDER", "ADMIN"], "firstName": "Ada", "lastName": "L",
                                 "username": "ada@example.com"}}]
        self.assertEqual(store.account_holder(users), {"contactFirstName": "Ada", "contactLastName": "L",
                                                       "contactEmail": "ada@example.com"})
        self.assertEqual(store.account_holder([]), {})

    def test_optional_age_rating_fields_are_not_reported_missing(self):
        _, _, missing = store.age_rating_change({"developerAgeRatingInfoUrl": None, "sharedLocation": None}, {})
        self.assertEqual(missing, ["sharedLocation"])

    def test_created_resources_use_local_ids(self):
        self.assertEqual(store.ref("price"), "$" + "{price}")


if __name__ == "__main__":
    unittest.main()
