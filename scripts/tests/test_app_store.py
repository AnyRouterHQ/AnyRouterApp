"""The App Store fill script keeps the version on 0.1.x, keeps secrets out of its log, and picks the right screenshots."""

import contextlib
import importlib.util
import io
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

    def test_a_missing_screen_of_either_device_fails(self):
        order = ["empty-chat", "hub"]
        names = [f"{device}-light-{screen}.png" for device in ("iPhone-17-Pro-Max", "iPad-Pro-13-inch-(M5)") for screen in order]
        store.check_screens(names, order)
        with self.assertRaises(SystemExit) as failed:
            store.check_screens([n for n in names if n != "iPad-Pro-13-inch-(M5)-light-hub.png"], order)
        self.assertIn("ipad hub", str(failed.exception))
        self.assertNotIn("iphone", str(failed.exception))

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
        self.assertEqual(store.locales(), ["en-US", "vi"])
        for locale in store.locales():
            self.assertTrue(store.listing_text(locale)["name"].startswith("AnyRouter: "))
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
        self.assertNotIn("demo account", missing)  # sign-in is optional, so no demo account never blocks a submission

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


class FakeClient:
    """Answers by (method, path prefix) and records every call, so a test can prove nothing was written."""

    APP_ID = "app1"

    def __init__(self, routes):
        self.routes = routes
        self.calls = []

    def call(self, auth, method, path, body=None):
        self.calls.append((method, path, body))
        for (verb, prefix), reply in self.routes.items():
            if verb == method and path.startswith(prefix):
                return reply
        return 404, {}

    @property
    def writes(self):
        return [c for c in self.calls if c[0] != "GET"]


def ok(data):
    return 200, {"data": data}


def version_row(vid="v1", state="PREPARE_FOR_SUBMISSION", string="0.1.7"):
    return {"id": vid, "attributes": {"versionString": string, "appStoreState": state}}


def build_row(bid="b1", number="42", encryption=False):
    return {"id": bid, "attributes": {"version": number, "usesNonExemptEncryption": encryption}}


def ready_routes(more=None):
    routes = {
        ("GET", "/v1/apps/app1/appStoreVersions"): ok([version_row()]),
        ("GET", "/v1/reviewSubmissions?"): ok([]),
        ("GET", "/v1/appStoreVersions/v1/build"): ok(build_row()),
        ("GET", "/v1/builds?"): ok([build_row()]),
    }
    routes.update(more or {})
    return routes


def make_store(routes, apply=True):
    client = FakeClient(routes)
    return store.Store(client, "token", apply), client


class SubmitTests(unittest.TestCase):
    def run_submit(self, routes, apply=True, problems=None, row="default"):
        shop, client = make_store(routes, apply)
        shop.problems.extend(problems or [])
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = store.submit(shop, version_row() if row == "default" else row, "0.1.7")
        self.printed = out.getvalue()
        return code, client

    def test_a_version_already_with_apple_and_the_same_build_is_done(self):
        shop, client = make_store(ready_routes({
            ("GET", "/v1/apps/app1/appStoreVersions"): ok([version_row(state="IN_REVIEW")])}))
        status, line = store.in_flight(shop, "0.1.7")
        self.assertEqual(status, "done")
        self.assertIn("nothing to submit", line)
        self.assertEqual(client.writes, [])

    def test_the_same_version_in_review_with_another_build_is_blocked(self):
        shop, _ = make_store(ready_routes({
            ("GET", "/v1/apps/app1/appStoreVersions"): ok([version_row(state="WAITING_FOR_REVIEW")]),
            ("GET", "/v1/builds?"): ok([build_row("b2", "43")])}))
        status, line = store.in_flight(shop, "0.1.7")
        self.assertEqual(status, "blocked")
        self.assertIn("in flight", line)

    def test_another_version_in_review_is_blocked_and_never_cancelled(self):
        shop, client = make_store(ready_routes({
            ("GET", "/v1/apps/app1/appStoreVersions"): ok([version_row("v0", "IN_REVIEW", "0.1.6"), version_row()])}))
        status, line = store.in_flight(shop, "0.1.7")
        self.assertEqual(status, "blocked")
        self.assertIn("0.1.6", line)
        self.assertEqual(client.writes, [])

    def test_a_submission_with_unresolved_issues_counts_as_in_flight(self):
        shop, _ = make_store(ready_routes({
            ("GET", "/v1/reviewSubmissions?"): ok([{"id": "s9", "attributes": {"state": "UNRESOLVED_ISSUES"}}])}))
        self.assertEqual(store.in_flight(shop, "0.1.7")[0], "blocked")

    def test_nothing_in_flight_is_clear(self):
        shop, _ = make_store(ready_routes())
        self.assertEqual(store.in_flight(shop, "0.1.7"), ("clear", ""))

    def test_an_unset_export_compliance_answer_blocks_without_a_write(self):
        code, client = self.run_submit(ready_routes({
            ("GET", "/v1/appStoreVersions/v1/build"): ok(build_row(encryption=None))}))
        self.assertEqual(code, 1)
        self.assertEqual(client.writes, [])

    def test_a_no_to_encryption_is_an_answer_not_a_blocker(self):
        code, client = self.run_submit(ready_routes({
            ("GET", "/v1/appStoreVersions/v1/build"): ok(build_row(encryption=False)),
            ("POST", "/v1/reviewSubmissions"): (201, {"data": {"id": "s1"}}),
            ("GET", "/v1/reviewSubmissions/s1/items"): ok([]),
            ("POST", "/v1/reviewSubmissionItems"): (201, {"data": {"id": "i1"}}),
            ("PATCH", "/v1/reviewSubmissions/s1"): ok({"id": "s1"})}))
        self.assertEqual(code, 0)

    def test_open_items_from_the_fill_block_without_a_write(self):
        code, client = self.run_submit(ready_routes(), problems=["review: contactPhone is empty"])
        self.assertEqual(code, 1)
        self.assertEqual(client.writes, [])

    def test_no_editable_version_blocks(self):
        code, client = self.run_submit(ready_routes(), row=None)
        self.assertEqual(code, 1)
        self.assertEqual(client.writes, [])

    def test_a_dry_run_checks_and_writes_nothing(self):
        code, client = self.run_submit(ready_routes(), apply=False)
        self.assertEqual(code, 0)
        self.assertEqual(client.writes, [])

    def test_a_new_submission_gets_the_version_then_is_submitted(self):
        code, client = self.run_submit(ready_routes({
            ("POST", "/v1/reviewSubmissions"): (201, {"data": {"id": "s1"}}),
            ("GET", "/v1/reviewSubmissions/s1/items"): ok([]),
            ("POST", "/v1/reviewSubmissionItems"): (201, {"data": {"id": "i1"}}),
            ("PATCH", "/v1/reviewSubmissions/s1"): ok({"id": "s1"})}))
        self.assertEqual(code, 0)
        self.assertEqual([(m, p) for m, p, _ in client.writes],
                         [("POST", "/v1/reviewSubmissions"), ("POST", "/v1/reviewSubmissionItems"),
                          ("PATCH", "/v1/reviewSubmissions/s1")])
        item = client.writes[1][2]["data"]["relationships"]["appStoreVersion"]["data"]
        self.assertEqual(item, {"type": "appStoreVersions", "id": "v1"})
        self.assertEqual(client.writes[2][2]["data"]["attributes"], {"submitted": True})

    def test_a_ready_submission_is_reused_and_a_held_version_is_not_added_twice(self):
        held = {"relationships": {"appStoreVersion": {"data": {"id": "v1"}}}}
        code, client = self.run_submit(ready_routes({
            ("GET", "/v1/reviewSubmissions?"): ok([{"id": "s5", "attributes": {"state": "READY_FOR_REVIEW"}}]),
            ("GET", "/v1/reviewSubmissions/s5/items"): ok([held]),
            ("PATCH", "/v1/reviewSubmissions/s5"): ok({"id": "s5"})}))
        self.assertEqual(code, 0)
        self.assertEqual([(m, p) for m, p, _ in client.writes], [("PATCH", "/v1/reviewSubmissions/s5")])

    def test_a_submission_holding_something_else_is_left_alone(self):
        other = {"relationships": {"appStoreVersion": {"data": {"id": "v0"}}}}
        code, client = self.run_submit(ready_routes({
            ("GET", "/v1/reviewSubmissions?"): ok([{"id": "s5", "attributes": {"state": "READY_FOR_REVIEW"}}]),
            ("GET", "/v1/reviewSubmissions/s5/items"): ok([other])}))
        self.assertEqual(code, 1)
        self.assertEqual(client.writes, [])

    def refused(self, verb, path, code, errors, capture):
        routes = ready_routes({
            ("POST", "/v1/reviewSubmissions"): (201, {"data": {"id": "s1"}}),
            ("GET", "/v1/reviewSubmissions/s1/items"): ok([]),
            ("POST", "/v1/reviewSubmissionItems"): (201, {"data": {"id": "i1"}}),
            ("PATCH", "/v1/reviewSubmissions/s1"): ok({"id": "s1"}),
            (verb, path): (code, {"errors": errors})})
        result, client = self.run_submit(routes)
        capture.append(self.printed)
        return result, client

    def test_an_agreement_error_blocks_and_prints_its_text_whole(self):
        text = "x" * 400 + " You must accept the latest Paid Apps Agreement."
        out = []
        code, client = self.refused("POST", "/v1/reviewSubmissions", 403, [{"code": "FORBIDDEN", "detail": text}], out)
        self.assertEqual(code, 1)
        self.assertIn("BLOCKED: an agreement or terms are not accepted", out[0])
        self.assertIn(text, out[0])
        self.assertEqual([m for m, _, _ in client.writes], ["POST"])

    def test_an_item_error_names_the_dsa_trader_and_nested_privacy_answers(self):
        out = []
        errors = [{"code": "STATE_ERROR", "title": "Cannot submit", "detail": "The app needs trader status."}]
        code, _ = self.refused("POST", "/v1/reviewSubmissionItems", 409, errors, out)
        self.assertEqual(code, 1)
        self.assertIn("BLOCKED: EU DSA trader status is missing", out[0])
        nested = [{"code": "STATE_ERROR", "detail": "Outer", "meta": {"associatedErrors": {
            "/v1/apps/app1/appPrivacy": [{"code": "STATE_ERROR.PRIVACY", "detail": "App Privacy is not published."}]}}}]
        out = []
        code, client = self.refused("PATCH", "/v1/reviewSubmissions/s1", 409, nested, out)
        self.assertEqual(code, 1)
        self.assertIn("BLOCKED: App Privacy is not published", out[0])
        self.assertIn("App Privacy is not published.", out[0])
        self.assertNotIn("submitted version", out[0])

    def test_any_other_state_error_is_blocked_with_its_detail_verbatim(self):
        out = []
        errors = [{"code": "STATE_ERROR", "detail": "The version is not ready: \"icon\" is missing."}]
        code, _ = self.refused("PATCH", "/v1/reviewSubmissions/s1", 409, errors, out)
        self.assertEqual(code, 1)
        self.assertIn("BLOCKED: state error", out[0])
        self.assertIn('The version is not ready: "icon" is missing.', out[0])

class WithdrawTests(unittest.TestCase):
    def routes(self, old_state="WAITING_FOR_REVIEW", more=None):
        held = {"relationships": {"appStoreVersion": {"data": {"id": "v0"}}}}
        return ready_routes({
            ("GET", "/v1/apps/app1/appStoreVersions"): ok([version_row("v0", old_state, "0.1.6")]),
            ("GET", "/v1/reviewSubmissions?"): ok([{"id": "s0", "attributes": {"state": "WAITING_FOR_REVIEW"}}]),
            ("GET", "/v1/reviewSubmissions/s0/items"): ok([held]),
            ("PATCH", "/v1/reviewSubmissions/s0"): ok({"id": "s0"}), **(more or {})})

    def run_withdraw(self, routes, apply=True, old="0.1.6", after="DEVELOPER_REJECTED"):
        shop, client = make_store(routes, apply)
        waits = []

        def wait(seconds):
            waits.append(seconds)
            routes[("GET", "/v1/apps/app1/appStoreVersions")] = ok([version_row("v0", after, "0.1.6")])

        with contextlib.redirect_stdout(io.StringIO()):
            stopped = store.withdraw(shop, old, "0.1.7", wait)
        return stopped, client, waits

    def test_the_named_waiting_version_is_cancelled_and_waited_for(self):
        stopped, client, waits = self.run_withdraw(self.routes())
        self.assertEqual(stopped, "")
        self.assertEqual([(m, p) for m, p, _ in client.writes], [("PATCH", "/v1/reviewSubmissions/s0")])
        self.assertEqual(client.writes[0][2]["data"]["attributes"], {"canceled": True})
        self.assertEqual(waits, [10])

    def test_a_dry_run_cancels_nothing(self):
        stopped, client, _ = self.run_withdraw(self.routes(), apply=False)
        self.assertEqual((stopped, client.writes), ("", []))

    def test_a_review_that_has_begun_is_left_alone(self):
        stopped, client, _ = self.run_withdraw(self.routes("IN_REVIEW"))
        self.assertIn("IN_REVIEW", stopped)
        self.assertEqual(client.writes, [])

    def test_the_old_version_keeps_its_place_until_the_new_build_can_go(self):
        for builds in ([], [build_row(encryption=None)]):
            stopped, client, _ = self.run_withdraw(self.routes(more={("GET", "/v1/builds?"): ok(builds)}))
            self.assertIn("keeps its place", stopped)
            self.assertEqual(client.writes, [])

    def test_a_submission_with_other_items_is_left_alone(self):
        other = {"relationships": {"appStoreVersion": {"data": {"id": "v9"}}}}
        stopped, client, _ = self.run_withdraw(self.routes(more={("GET", "/v1/reviewSubmissions/s0/items"): ok([other])}))
        self.assertIn("does not hold only", stopped)
        self.assertEqual(client.writes, [])

    def test_a_version_that_does_not_wait_needs_nothing(self):
        for old in ("0.1.5", "0.1.7"):
            stopped, client, _ = self.run_withdraw(self.routes(), old=old)
            self.assertEqual((stopped, client.writes), ("", []))


class WaitingTests(unittest.TestCase):
    """While a version is with Apple only the promo text and unsubmitted library art may be written."""

    def run_waiting(self, apply, art=()):
        client = FakeClient({
            ("GET", "/v1/apps/app1/appStoreVersions"): ok([version_row(state="WAITING_FOR_REVIEW")]),
            ("GET", "/v1/appStoreVersions/v1/appStoreVersionLocalizations"): ok(
                [{"id": "l1", "attributes": {"locale": "en-US", "description": "old", "promotionalText": "old"}}]),
            ("GET", "/v1/apps/app1/assetLibrary"): ok({"id": "lib1"}),
            ("GET", "/v1/appAssetLibraries/lib1/images"): ok(
                [{"id": "i1", "attributes": {"referenceName": name, "state": "PREPARE_FOR_SUBMISSION"}} for name in art]),
            ("PATCH", "/v1/appStoreVersionLocalizations/l1"): ok({}),
        })
        target = store.Store(client, "auth", apply)
        texts = {"en-US": {"name": "n", "subtitle": "s", "description": "new", "keywords": "k", "promotionalText": "new"}}
        with contextlib.redirect_stdout(io.StringIO()):
            store.fill_waiting(target, {"privacyPolicyUrl": "p", "supportUrl": "s", "marketingUrl": "m"}, texts)
        return client

    def test_a_dry_run_writes_nothing(self):
        self.assertEqual(self.run_waiting(apply=False).writes, [])

    def test_apply_writes_the_promo_text_alone_and_submits_nothing(self):
        writes = self.run_waiting(apply=True).writes
        self.assertEqual(writes[0][2]["data"]["attributes"], {"promotionalText": "new"})
        self.assertFalse([path for _, path, _ in writes if "reviewSubmission" in path or "Placement" in path])

    def test_art_already_in_the_library_is_not_uploaded_again(self):
        art = store.STORE / "art" / "universal.png"
        client = self.run_waiting(apply=True, art=[store.art_name(art, art.read_bytes())])
        self.assertFalse([path for _, path, _ in client.writes if "appAssetLibraryImages" in path])


class AvailabilityTests(unittest.TestCase):
    """The owner keeps the app out of some territories (China); every run must hold that, not reopen it."""

    def territory(self, tid, code, available):
        return {"id": tid, "attributes": {"available": available},
                "relationships": {"territory": {"data": {"type": "territories", "id": code}}}}

    def run_fill(self, rows):
        client = FakeClient({
            ("GET", "/v1/apps/app1/appAvailabilityV2"): ok({"id": "av1"}),
            ("GET", "/v2/appAvailabilities/av1/territoryAvailabilities"): ok(rows),
            ("PATCH", "/v1/territoryAvailabilities/"): ok({}),
        })
        with contextlib.redirect_stdout(io.StringIO()):
            store.fill_availability(store.Store(client, "token", True), frozenset({"CHN"}))
        return client.writes

    def test_existing_availability_turns_off_an_excluded_territory(self):
        writes = self.run_fill([self.territory("ta1", "CHN", True), self.territory("ta2", "USA", True)])
        self.assertEqual(writes, [("PATCH", "/v1/territoryAvailabilities/ta1",
                                   {"data": {"type": "territoryAvailabilities", "id": "ta1",
                                             "attributes": {"available": False}}})])

    def test_already_excluded_territory_writes_nothing(self):
        self.assertEqual(self.run_fill([self.territory("ta1", "CHN", False), self.territory("ta2", "USA", True)]), [])

    def test_new_availability_leaves_excluded_territories_out(self):
        client = FakeClient({
            ("GET", "/v1/territories"): ok([{"id": "CHN"}, {"id": "USA"}]),
            ("POST", "/v2/appAvailabilities"): ok({}),
        })
        with contextlib.redirect_stdout(io.StringIO()):
            store.fill_availability(store.Store(client, "token", True), frozenset({"CHN"}))
        body = client.writes[0][2]
        available = {item["relationships"]["territory"]["data"]["id"]: item["attributes"]["available"]
                     for item in body["included"]}
        self.assertEqual(available, {"CHN": False, "USA": True})


class LanguageTests(unittest.TestCase):
    CFG = {"copyright": "c", "releaseType": "MANUAL", "supportUrl": "s", "marketingUrl": "m"}

    def fill(self, apply):
        client = FakeClient({
            ("GET", "/v1/appStoreVersions/v1/appStoreVersionLocalizations"): ok([{"id": "en", "attributes": {"locale": "en-US"}}]),
            ("PATCH", "/v1/"): ok({}),
            ("POST", "/v1/appStoreVersionLocalizations"): (201, {"data": {"id": "vi"}}),
        })
        texts = {locale: store.listing_text(locale) for locale in store.locales()}
        with contextlib.redirect_stdout(io.StringIO()):
            main = store.fill_version(store.Store(client, "token", apply), version_row(), self.CFG, texts)
        return main, client.writes

    def test_each_language_gets_its_own_text_and_screenshots_stay_on_the_main_one(self):
        main, writes = self.fill(apply=True)
        self.assertEqual(main["id"], "en")
        english, vietnamese = (w for w in writes if "Localizations" in w[1])
        self.assertEqual(english[:2], ("PATCH", "/v1/appStoreVersionLocalizations/en"))
        self.assertEqual(english[2]["data"]["attributes"]["keywords"], store.listing_text("en-US")["keywords"])
        self.assertEqual(vietnamese[0], "POST")
        self.assertEqual(vietnamese[2]["data"]["attributes"]["locale"], "vi")
        self.assertEqual(vietnamese[2]["data"]["attributes"]["keywords"], store.listing_text("vi")["keywords"])

    def test_a_dry_run_adds_no_language(self):
        self.assertEqual(self.fill(apply=False)[1], [])


class PriceTests(unittest.TestCase):
    """A schedule with no price in it still blocks review (APP_PRICING_REQUIRED), so only a schedule with a price counts."""

    def run_fill(self, schedule):
        client = FakeClient({
            ("GET", "/v1/apps/app1/appPriceSchedule"): ok(schedule),
            ("GET", "/v1/apps/app1/appPricePoints"): ok([{"id": "pp0", "attributes": {"customerPrice": "0.0"}}]),
            ("POST", "/v1/appPriceSchedules"): ok({}),
        })
        with contextlib.redirect_stdout(io.StringIO()):
            store.fill_price(store.Store(client, "token", True))
        return client.writes

    def test_an_empty_schedule_gets_the_free_price(self):
        writes = self.run_fill({"id": "s1", "relationships": {"manualPrices": {"data": []}}})
        self.assertEqual([(w[0], w[1]) for w in writes], [("POST", "/v1/appPriceSchedules")])

    def test_a_schedule_with_a_price_is_left_alone(self):
        self.assertEqual(self.run_fill({"id": "s1", "relationships": {"manualPrices": {"data": [{"type": "appPrices", "id": "p1"}]}}}), [])


if __name__ == "__main__":
    unittest.main()
