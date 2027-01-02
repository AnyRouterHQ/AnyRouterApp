#!/usr/bin/env python3
"""Fill the App Store listing of the next 0.1.x version from AppStore/, up to "ready to submit".

It submits for review only when SUBMIT=1 (the workflow's `submit` input), after the fill and a preflight. Dry run
unless APPLY=1: it reads every field first and prints what it would change; SUBMIT=1 without APPLY=1 only runs the checks.
It never answers a declaration, agreement, export compliance, age rating or trader question, never changes the price and
cancels a waiting submission only for the version named in WITHDRAW: whatever blocks a submission prints a BLOCKED line
and exits 1.
WAITING=1 is for the time a version is with Apple: it reports what App Store Connect holds for that version, and with
APPLY=1 writes only its promotional text and uploads the art in AppStore/art/ to the Asset Library. It submits nothing.
Secrets (the API key, the review contact phone, the demo account) come from the environment and are never printed.
"""

import hashlib
import importlib.util
import json
import os
import re
import struct
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / ".github" / "scripts" / "testflight-distribute.py"
STORE = ROOT / "AppStore"
LOCALE = "en-US"  # the main language: it comes first and holds the screenshots
# Apple's required sizes: a 6.9-inch iPhone and a 13-inch iPad (portrait).
DISPLAYS = {
    "iphone": ("APP_IPHONE_67", {(1320, 2868), (1290, 2796), (1260, 2736)}),
    "ipad": ("APP_IPAD_PRO_3GEN_129", {(2064, 2752), (2048, 2732)}),
}
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
# A version in one of these states is with Apple; a review submission also holds the version after a rejection.
IN_FLIGHT = {"WAITING_FOR_REVIEW", "IN_REVIEW"}
SUBMISSION_BUSY = {"WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"}
# Words in an App Store Connect error that say which question the owner still has to answer. The text is always printed too.
BLOCK_REASONS = (
    ("agreement", "an agreement or terms are not accepted"),
    ("terms", "an agreement or terms are not accepted"),
    ("trader", "EU DSA trader status is missing"),
    ("digital services", "EU DSA trader status is missing"),
    ("privacy", "App Privacy is not published"),
    ("encryption", "export compliance is not answered"),
    ("export compliance", "export compliance is not answered"),
)
# Age rating fields that may stay empty: a developer info page, Korea's GRAC number, and a follow-up to socialMedia.
OPTIONAL_RATING = {"developerAgeRatingInfoUrl", "gracRatingClassificationNumber", "socialMediaAgeRestricted", "kidsAgeBand",
                   "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride"}
SECRET = {"demoAccountPassword", "demoAccountName", "contactPhone", "contactEmail"}
MANUAL_STEPS = """Left for the App Store Connect website (no API for these):
- App Privacy: answer as in docs/app-store.md, "App Privacy".
- Pricing and Availability: untick "Make this app available" on Mac and on Apple Vision Pro.
- Then press "Add for Review" yourself when the listing looks right, or run this again with submit ticked."""


def load_client():
    spec = importlib.util.spec_from_file_location("testflight_distribute", DIST)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def ref(name: str) -> str:
    """A local id for a resource created in the same request ("included")."""
    return "$" + "{" + name + "}"


def marketing_version(text: str) -> str:
    """The version in Config/Base.xcconfig. Releases stay on 0.1.x (D36, D37), so anything else is refused."""
    match = re.search(r"MARKETING_VERSION\s*=\s*([0-9.]+)", text)
    if not match:
        raise SystemExit("MARKETING_VERSION not found in Config/Base.xcconfig")
    version = match.group(1)
    if not version.startswith("0.1."):
        raise SystemExit(f"Refusing version {version}: the App Store version stays on 0.1.x")
    return version


def differing(current: dict, wanted: dict) -> dict:
    return {key: value for key, value in wanted.items() if (current or {}).get(key) != value}


def shown(fields: dict) -> str:
    return ", ".join(f"{key}=<secret>" if key in SECRET else f"{key}={str(value)[:40]!r}" for key, value in fields.items())


def png_size(data: bytes) -> tuple:
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    return struct.unpack(">II", data[16:24])


def pick_screens(names: list, order: list, kind: str) -> list:
    """Captured files are "<simulator>-light-<screen>.png"; returns the files for one device kind in listing order."""
    prefix = "iPhone" if kind == "iphone" else "iPad-Pro-13"
    picked = []
    for screen in order:
        hits = sorted(n for n in names if n.startswith(prefix) and n.endswith(f"-light-{screen}.png"))
        if hits:
            picked.append(hits[0])
    return picked


def check_screens(names: list, order: list):
    """Every screen of the listing, for both devices: a partial set would replace the complete one in App Store Connect."""
    missing = [f"{kind} {screen}" for kind in DISPLAYS for screen in order if not pick_screens(names, [screen], kind)]
    if missing:
        raise SystemExit(f"BLOCKED: screenshots missing: {', '.join(missing)}; run screenshots.yml with app_store=true")


def check_text(text: dict) -> dict:
    limits = {"name": 30, "subtitle": 30, "description": 4000, "keywords": 100, "promotionalText": 170}
    for key, limit in limits.items():
        if len(text[key]) > limit:
            raise SystemExit(f"{key} is {len(text[key])} characters, over Apple's {limit}")
    if re.search(r"\bfree\b", " ".join([text["name"], text["subtitle"], text["keywords"]]), re.I):
        raise SystemExit("Pricing words such as free are not allowed in the name, subtitle or keywords (2.3.7)")
    return text


def locales() -> list:
    """Every language folder in AppStore/, the main one first."""
    return sorted((path.parent.name for path in STORE.glob("*/name.txt")), key=lambda name: (name != LOCALE, name))


def listing_text(locale: str) -> dict:
    def read(name):
        return (STORE / locale / name).read_text(encoding="utf-8").strip()
    return check_text({
        "name": read("name.txt"),
        "subtitle": read("subtitle.txt"),
        "description": read("description.txt"),
        "keywords": read("keywords.txt"),
        "promotionalText": read("promotional_text.txt"),
    })


def screen_order() -> list:
    lines = (STORE / "screenshots.txt").read_text(encoding="utf-8").splitlines()
    return [line.strip() for line in lines if line.strip() and not line.startswith("#")]


class Store:
    def __init__(self, client, auth: str, apply: bool):
        self.client, self.auth, self.apply = client, auth, apply
        self.app = client.APP_ID
        self.problems = []

    def get(self, path: str):
        code, data = self.client.call(self.auth, "GET", path)
        if code == 404:
            return None
        if code != 200:
            raise SystemExit(f"GET {path.split('?')[0]} failed ({code}) {self.detail(data)}")
        return data.get("data")

    def send(self, method: str, path: str, body, what: str):
        if not self.apply:
            print(f"would {what}")
            return {}
        code, data = self.client.call(self.auth, method, path, body)
        if code in {200, 201, 204}:
            print(f"{what}: done")
            return data.get("data") or {}
        message = f"{what}: failed ({code}) {self.detail(data)}"
        print(message)
        self.problems.append(message)
        return None

    @staticmethod
    def detail(data) -> str:
        errors = (data or {}).get("errors") or [{}]
        return "; ".join((e.get("detail") or e.get("title") or "")[:200] for e in errors[:3])

    def patch(self, kind: str, row: dict, wanted: dict, what: str):
        change = differing(row.get("attributes") or {}, wanted)
        if not change:
            print(f"{what}: already set")
            return
        self.send("PATCH", f"/v1/{kind}/{row['id']}", {"data": {"type": kind, "id": row["id"], "attributes": change}},
                  f"{what}: {shown(change)}")


def fill_app(store: Store, cfg: dict):
    app = store.get(f"/v1/apps/{store.app}")
    store.patch("apps", app, {"contentRightsDeclaration": cfg["contentRightsDeclaration"]}, "content rights")


def fill_app_info(store: Store, cfg: dict, texts: dict):
    infos = store.get(f"/v1/apps/{store.app}/appInfos") or []
    info = next((i for i in infos if (i["attributes"].get("appStoreState") or i["attributes"].get("state")) in EDITABLE), None)
    info = info or (infos[0] if infos else None)
    if not info:
        raise SystemExit("The app has no app info record")
    full = store.client.call(store.auth, "GET", f"/v1/appInfos/{info['id']}?include=primaryCategory,secondaryCategory")[1]
    rel = (full.get("data") or {}).get("relationships") or {}
    current = {key: ((rel.get(key) or {}).get("data") or {}).get("id") for key in ("primaryCategory", "secondaryCategory")}
    wanted = {"primaryCategory": cfg["primaryCategory"], "secondaryCategory": cfg["secondaryCategory"]}
    change = differing(current, wanted)
    if change:
        store.send("PATCH", f"/v1/appInfos/{info['id']}", {"data": {"type": "appInfos", "id": info["id"], "relationships": {
            key: {"data": {"type": "appCategories", "id": value}} for key, value in change.items()}}}, f"categories: {change}")
    else:
        print("categories: already set")
    locs = store.get(f"/v1/appInfos/{info['id']}/appInfoLocalizations") or []
    for locale, text in texts.items():
        wanted = {"name": text["name"], "subtitle": text["subtitle"], "privacyPolicyUrl": cfg["privacyPolicyUrl"]}
        what = f"{locale} name, subtitle and privacy policy"
        loc = next((l for l in locs if l["attributes"].get("locale") == locale), None)
        if loc:
            store.patch("appInfoLocalizations", loc, wanted, what)
        else:
            store.send("POST", "/v1/appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
                "attributes": {"locale": locale, **wanted},
                "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}}}}, what)
    rating = store.get(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
    if rating:
        fill_age_rating(store, rating, cfg["ageRating"])


def age_rating_change(known: dict, answers: dict) -> tuple:
    """The answers App Store Connect has fields for, the ones it does not, and its fields still unanswered."""
    answers = {k: v for k, v in answers.items() if not k.startswith("_")}
    usable = {k: v for k, v in answers.items() if k in known}
    unknown = sorted(k for k in answers if k not in known)
    missing = sorted(k for k, v in known.items() if v is None and k not in answers and k not in OPTIONAL_RATING)
    return usable, unknown, missing


def fill_age_rating(store: Store, rating: dict, answers: dict):
    usable, unknown, missing = age_rating_change(rating.get("attributes") or {}, answers)
    if unknown:
        print(f"age rating: App Store Connect has no field {', '.join(unknown)}; skipped")
    if missing:
        store.problems.append(f"age rating: still unanswered: {', '.join(missing)} (add them to AppStore/app.json)")
    store.patch("ageRatingDeclarations", rating, usable, "age rating")


def find_version(store: Store, version: str):
    rows = store.get(f"/v1/apps/{store.app}/appStoreVersions?filter[platform]=IOS&limit=20") or []
    same = next((r for r in rows if r["attributes"].get("versionString") == version), None)
    if same:
        state = same["attributes"].get("appStoreState") or same["attributes"].get("appVersionState")
        if state not in EDITABLE:
            raise SystemExit(f"Version {version} is {state}; the next 0.1.x release must land before filling a new one")
        return same
    open_one = next((r for r in rows if (r["attributes"].get("appStoreState") or "") in EDITABLE), None)
    if open_one:
        store.patch("appStoreVersions", open_one, {"versionString": version},
                    f"version {open_one['attributes']['versionString']} -> {version}")
        return open_one
    return store.send("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": version},
        "relationships": {"app": {"data": {"type": "apps", "id": store.app}}}}}, f"create version {version}") or None


def fill_version(store: Store, version_row: dict, cfg: dict, texts: dict):
    """Returns the main language's localization, which holds the screenshots; the others show the same ones."""
    store.patch("appStoreVersions", version_row, {"copyright": cfg["copyright"], "releaseType": cfg["releaseType"]},
                "copyright and release type")
    locs = store.get(f"/v1/appStoreVersions/{version_row['id']}/appStoreVersionLocalizations") or []
    main = None
    for locale, text in texts.items():
        wanted = {"description": text["description"], "keywords": text["keywords"], "promotionalText": text["promotionalText"],
                  "supportUrl": cfg["supportUrl"], "marketingUrl": cfg["marketingUrl"]}
        what = f"{locale} description, keywords, promo text and URLs"
        loc = next((l for l in locs if l["attributes"].get("locale") == locale), None)
        if loc:
            store.patch("appStoreVersionLocalizations", loc, wanted, what)
        else:
            loc = store.send("POST", "/v1/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
                "attributes": {"locale": locale, **wanted},
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_row["id"]}}}}}, what)
        if locale == LOCALE:
            main = loc
    return main


def newest_valid_build(store: Store, version: str):
    builds = store.get(f"/v1/builds?filter[app]={store.app}&filter[preReleaseVersion.version]={version}"
                       f"&filter[processingState]=VALID&sort=-uploadedDate&limit=1") or []
    return builds[0] if builds else None


def attach_build(store: Store, version_row: dict, version: str):
    """The App Store listing shows the app icon once a build is attached to the version."""
    current = store.get(f"/v1/appStoreVersions/{version_row['id']}/build")
    newest = newest_valid_build(store, version)
    if not newest:
        store.problems.append(f"build: no valid TestFlight build for {version} yet; merge the release pull request, then run this again")
        return
    if current and current.get("id") == newest["id"]:
        print(f"build: {newest['attributes'].get('version')} already attached")
        return
    store.send("PATCH", f"/v1/appStoreVersions/{version_row['id']}/relationships/build",
               {"data": {"type": "builds", "id": newest["id"]}}, f"attach build {newest['attributes'].get('version')}")


def review_fields(env: dict, beta: dict, notes: str) -> tuple:
    """The review details to write and what is still missing. Secrets first, then the TestFlight beta contact."""
    keys = {"contactFirstName": "ASC_REVIEW_FIRST_NAME", "contactLastName": "ASC_REVIEW_LAST_NAME",
            "contactEmail": "ASC_REVIEW_EMAIL", "contactPhone": "ASC_REVIEW_PHONE"}
    wanted = {field: env.get(name) or beta.get(field) or "" for field, name in keys.items()}
    missing = [field for field, value in wanted.items() if not value]
    wanted = {field: value for field, value in wanted.items() if value}
    wanted["notes"] = notes
    user, password = env.get("ASC_REVIEW_DEMO_USER"), env.get("ASC_REVIEW_DEMO_PASSWORD")
    if user and password:
        wanted.update({"demoAccountRequired": True, "demoAccountName": user, "demoAccountPassword": password})
    else:
        wanted["demoAccountRequired"] = False  # sign-in is optional: the app chats on the device with no account
    return wanted, missing


def account_holder(users: list) -> dict:
    """The account holder's name and email, the last fallback for the review contact. A phone is never invented."""
    holder = next((u["attributes"] for u in users if "ACCOUNT_HOLDER" in (u["attributes"].get("roles") or [])), {})
    found = {"contactFirstName": holder.get("firstName"), "contactLastName": holder.get("lastName"),
             "contactEmail": holder.get("username")}
    return {key: value for key, value in found.items() if value}


def fill_review(store: Store, version_row: dict):
    notes = (STORE / "review_notes.txt").read_text(encoding="utf-8").strip()
    beta = (store.get(f"/v1/apps/{store.app}/betaAppReviewDetail") or {}).get("attributes") or {}
    fallback = {**account_holder(store.get("/v1/users?limit=50") or []),
                **{key: value for key, value in beta.items() if value}}
    wanted, missing = review_fields(dict(os.environ), fallback, notes)
    for item in missing:
        store.problems.append(f"review: {item} is empty (see docs/app-store.md, Secrets)")
    detail = store.get(f"/v1/appStoreVersions/{version_row['id']}/appStoreReviewDetail")
    if detail:
        store.patch("appStoreReviewDetails", detail, wanted, "review contact, notes and demo account")
    else:
        store.send("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": wanted,
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_row["id"]}}}}},
            f"review details: {shown(wanted)}")


def fill_price(store: Store):
    schedule = store.get(f"/v1/apps/{store.app}/appPriceSchedule?include=manualPrices") or {}
    if ((schedule.get("relationships") or {}).get("manualPrices") or {}).get("data"):
        print("price: a price schedule is already set")
        return
    points = store.get(f"/v1/apps/{store.app}/appPricePoints?filter[territory]=USA&limit=200") or []
    zero = next((p for p in points if float(p["attributes"].get("customerPrice") or 1) == 0), None)
    if not zero:
        store.problems.append("price: no zero price point found for USA")
        return
    store.send("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": {"data": {"type": "apps", "id": store.app}},
            "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
            "manualPrices": {"data": [{"type": "appPrices", "id": ref("price")}]}}},
        "included": [{"type": "appPrices", "id": ref("price"), "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": zero["id"]}}}}],
    }, "price: no charge in every territory")


def fill_availability(store: Store, excluded: frozenset = frozenset()):
    current = store.get(f"/v1/apps/{store.app}/appAvailabilityV2")
    if current:
        rows = store.get(f"/v2/appAvailabilities/{current['id']}/territoryAvailabilities?include=territory&limit=200") or []
        for row in rows:
            territory = (((row.get("relationships") or {}).get("territory") or {}).get("data") or {}).get("id")
            if territory in excluded:
                store.patch("territoryAvailabilities", row, {"available": False}, f"availability: {territory}")
        print("availability: already set")
        return
    ids = [t["id"] for t in store.get("/v1/territories?limit=200") or []]
    store.send("POST", "/v2/appAvailabilities", {
        "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True}, "relationships": {
            "app": {"data": {"type": "apps", "id": store.app}},
            "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": ref(t)} for t in ids]}}},
        "included": [{"type": "territoryAvailabilities", "id": ref(t), "attributes": {"available": t not in excluded},
                      "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for t in ids],
    }, f"availability: {len(ids) - len(excluded & set(ids))} of {len(ids)} territories")


def send_parts(data: bytes, operations: list):
    """The upload half of Apple's reserve, upload, commit: PUT each part to the address the reservation gave."""
    for op in operations:
        part = data[op["offset"]: op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=part, method=op["method"],
                                     headers={h["name"]: h["value"] for h in op.get("requestHeaders") or []})
        with urllib.request.urlopen(req, timeout=120):
            pass


def upload_set(store: Store, loc_id: str, display: str, files: list):
    sets = store.get(f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets?filter[screenshotDisplayType]={display}") or []
    shot_set = sets[0] if sets else store.send("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
        "attributes": {"screenshotDisplayType": display},
        "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc_id}}}}},
        f"{display}: create screenshot set")
    if not shot_set:
        return
    existing = (store.get(f"/v1/appScreenshotSets/{shot_set['id']}/appScreenshots") or []) if sets else []
    wanted = [(path.name, hashlib.md5(path.read_bytes()).hexdigest()) for path in files]
    have = [(row["attributes"].get("fileName"), row["attributes"].get("sourceFileChecksum")) for row in existing]
    if have == wanted:
        print(f"{display}: {len(files)} screenshots already up to date")
        return
    for row in existing:
        store.send("DELETE", f"/v1/appScreenshots/{row['id']}", None, f"{display}: remove {row['attributes'].get('fileName')}")
    for path in files:
        data = path.read_bytes()
        made = store.send("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
            "attributes": {"fileName": path.name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": shot_set["id"]}}}}},
            f"{display}: reserve {path.name}")
        if not made:
            continue
        send_parts(data, made["attributes"].get("uploadOperations") or [])
        store.send("PATCH", f"/v1/appScreenshots/{made['id']}", {"data": {"type": "appScreenshots", "id": made["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}},
            f"{display}: commit {path.name}")


def fill_screenshots(store: Store, loc: dict):
    folder = os.environ.get("SCREENSHOTS_DIR")
    if not folder:
        print("screenshots: SCREENSHOTS_DIR not set; skipped")
        return
    names = sorted(p.name for p in Path(folder).glob("*.png"))
    for kind, (display, sizes) in DISPLAYS.items():
        files = []
        for name in pick_screens(names, screen_order(), kind):
            path = Path(folder) / name
            size = png_size(path.read_bytes()[:32])
            if size in sizes:
                files.append(path)
            else:
                store.problems.append(f"screenshots: {name} is {size[0]}x{size[1]}, not a {display} size; skipped")
        if not files:
            store.problems.append(f"screenshots: none for {display}; run screenshots.yml with app_store=true")
        elif not store.apply:
            print(f"would upload {len(files)} {display} screenshots: {', '.join(f.name for f in files)}")
        else:
            upload_set(store, loc["id"], display, files)


def failure_text(data) -> str:
    """Every error App Store Connect returned, whole, with the errors nested under meta.associatedErrors."""
    found = []

    def collect(errors):
        for error in errors or []:
            parts = [error.get("code"), error.get("title"), error.get("detail")]
            found.append(": ".join(str(p) for p in parts if p))
            for nested in ((error.get("meta") or {}).get("associatedErrors") or {}).values():
                collect(nested)
    collect((data or {}).get("errors"))
    return " | ".join(found) or "no error text"


def block_reason(code: int, data) -> str:
    """The question the owner has to answer, named from the error text; empty when the text names none."""
    text = failure_text(data).lower()
    for word, reason in BLOCK_REASONS:
        if word in text:
            return reason
    return "state error" if code == 409 else ""


def blocked(message: str) -> int:
    print(f"BLOCKED: {message}")
    return 1


def in_flight(store: Store, version: str, rows: list = None) -> tuple:
    """Whether a review is already under way: ("clear" | "done" | "blocked", the line to print). Never cancels anything."""
    rows = rows if rows is not None else store.get(f"/v1/apps/{store.app}/appStoreVersions?filter[platform]=IOS&limit=20") or []
    for row in rows:
        attrs = row["attributes"]
        state = attrs.get("appStoreState") or attrs.get("appVersionState")
        if state not in IN_FLIGHT:
            continue
        if attrs.get("versionString") != version:
            return "blocked", f"in flight: version {attrs.get('versionString')} is {state}; wait for the review, this script never cancels one"
        attached = store.get(f"/v1/appStoreVersions/{row['id']}/build")
        newest = newest_valid_build(store, version)
        if attached and newest and attached["id"] == newest["id"]:
            return "done", f"version {version} is {state} with build {attached['attributes'].get('version')}; nothing to submit"
        return "blocked", f"in flight: version {version} is {state} with another build; this script never cancels a review"
    busy = store.get(f"/v1/reviewSubmissions?filter[app]={store.app}&filter[platform]=IOS"
                     f"&filter[state]={','.join(sorted(SUBMISSION_BUSY))}&limit=5") or []
    if busy:
        return "blocked", f"in flight: review submission {busy[0]['id']} is {busy[0]['attributes'].get('state')}"
    return "clear", ""


def state_of(row: dict) -> str:
    attrs = row["attributes"]
    return attrs.get("appStoreState") or attrs.get("appVersionState") or ""


def withdraw(store: Store, old: str, version: str, wait=time.sleep) -> str:
    """Take version `old` out of the review queue so `version` can go in. Returns what stops it, or "".

    It loses the place in the queue for good, so it acts only on the version named by the caller, only while Apple has not
    begun the review, and only when the new version has a build that can be submitted. Running it twice does no harm."""
    path = f"/v1/apps/{store.app}/appStoreVersions?filter[platform]=IOS&limit=20"
    row = next((r for r in store.get(path) or [] if r["attributes"].get("versionString") == old), None)
    if old == version or row is None or state_of(row) not in IN_FLIGHT:
        print(f"withdraw: version {old} is not waiting for review; nothing to withdraw")
        return ""
    if state_of(row) != "WAITING_FOR_REVIEW":
        return f"version {old} is {state_of(row)}; only a version that still waits is withdrawn"
    build = newest_valid_build(store, version)
    if not build or build["attributes"].get("usesNonExemptEncryption") is None:
        return f"version {version} has no build that can be submitted yet; {old} keeps its place in the queue"
    waiting = store.get(f"/v1/reviewSubmissions?filter[app]={store.app}&filter[platform]=IOS&filter[state]=WAITING_FOR_REVIEW&limit=5") or []
    if len(waiting) != 1:
        return f"{len(waiting)} review submissions wait, expected 1"
    items = store.get(f"/v1/reviewSubmissions/{waiting[0]['id']}/items?include=appStoreVersion&limit=20") or []
    held = [(((i.get("relationships") or {}).get("appStoreVersion") or {}).get("data") or {}).get("id") for i in items]
    if held != [row["id"]]:
        return f"the waiting submission does not hold only version {old}"
    sent = store.send("PATCH", f"/v1/reviewSubmissions/{waiting[0]['id']}", {"data": {"type": "reviewSubmissions",
        "id": waiting[0]["id"], "attributes": {"canceled": True}}}, f"withdraw version {old} from review")
    if sent is None:
        return f"App Store Connect refused to withdraw version {old}"
    if not store.apply:
        return ""
    for _ in range(30):
        now = next((r for r in store.get(path) or [] if r["id"] == row["id"]), None)
        if now and state_of(now) in EDITABLE:
            return ""
        wait(10)
    return f"version {old} is withdrawn but not editable yet; run this again in a few minutes"


def preflight(store: Store, version_row, version: str) -> list:
    """What stops a submission, from reads only. App Privacy and the DSA trader status have no read API: those, and any
    agreement, come back as errors from the submit calls, and are named there."""
    if not version_row:
        return ["there is no editable version yet; run with apply first"]
    reasons = list(store.problems)
    build = store.get(f"/v1/appStoreVersions/{version_row['id']}/build") or newest_valid_build(store, version)
    if not build:
        reasons.append(f"no valid build of {version} is attached")
    elif build["attributes"].get("usesNonExemptEncryption") is None:
        reasons.append(f"export compliance: usesNonExemptEncryption is not set on build {build['attributes'].get('version')}; "
                       "answer it in App Store Connect, this script never does")
    return reasons


def open_submission(store: Store) -> tuple:
    """(submission, None): the one waiting in Ready for Review, or a new one. (None, (code, body)) when it was refused."""
    found = store.get(f"/v1/reviewSubmissions?filter[app]={store.app}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW&limit=5")
    if found:
        return found[0], None
    code, data = store.client.call(store.auth, "POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions",
        "attributes": {"platform": "IOS"}, "relationships": {"app": {"data": {"type": "apps", "id": store.app}}}}})
    if code not in {200, 201}:
        return None, (code, data)
    return data["data"], None


def submit(store: Store, version_row, version: str) -> int:
    """Submit the editable version with the build it has, once the preflight is clean. Returns the exit code."""
    reasons = preflight(store, version_row, version)
    if reasons:
        return blocked("; ".join(reasons))
    if not store.apply:
        print(f"would submit version {version} for review (ticked apply as well to do it)")
        return 0
    sub, refused = open_submission(store)
    if sub is None:
        code, data = refused
        return blocked(f"{block_reason(code, data) or 'review submission refused'} (POST reviewSubmissions {code}): {failure_text(data)}")
    items = store.get(f"/v1/reviewSubmissions/{sub['id']}/items?limit=20") or []
    held = [(((i.get("relationships") or {}).get("appStoreVersion") or {}).get("data") or {}).get("id") for i in items]
    if any(item != version_row["id"] for item in held):
        return blocked(f"in flight: review submission {sub['id']} already holds other items; this script never changes them")
    if not held:
        code, data = store.client.call(store.auth, "POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems",
            "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
                              "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_row["id"]}}}}})
        if code not in {200, 201}:
            return blocked(f"{block_reason(code, data) or 'review item refused'} (POST reviewSubmissionItems {code}): {failure_text(data)}")
    code, data = store.client.call(store.auth, "PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {
        "type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}})
    if code != 200:
        return blocked(f"{block_reason(code, data) or 'submission refused'} (PATCH reviewSubmissions {code}): {failure_text(data)}")
    print(f"submitted version {version} for review ({sub['id']}); App Store Connect shows it as Waiting for Review")
    return 0


def compared(current: dict, wanted: dict) -> str:
    changed = differing(current, wanted)
    return "matches AppStore/" if not changed else f"differs in {', '.join(changed)}"


def report_listing(store: Store, cfg: dict, texts: dict, row: dict):
    """Reads only: what App Store Connect holds for one version. Review contact and demo account show as set or empty."""
    attrs = row["attributes"]
    print(f"version {attrs.get('versionString')}: {state_of(row)}")
    print(f"copyright: {attrs.get('copyright')!r}, release type: {attrs.get('releaseType')}")
    build = store.get(f"/v1/appStoreVersions/{row['id']}/build")
    print(f"build: {build['attributes'].get('version') if build else 'none'}")
    for info in store.get(f"/v1/apps/{store.app}/appInfos") or []:
        for loc in store.get(f"/v1/appInfos/{info['id']}/appInfoLocalizations") or []:
            text = texts.get(loc["attributes"].get("locale"))
            if text:
                wanted = {"name": text["name"], "subtitle": text["subtitle"], "privacyPolicyUrl": cfg["privacyPolicyUrl"]}
                print(f"{loc['attributes']['locale']} app info ({info['attributes'].get('state')}): "
                      f"{compared(loc['attributes'], wanted)}")
    for loc in store.get(f"/v1/appStoreVersions/{row['id']}/appStoreVersionLocalizations") or []:
        have = loc["attributes"]
        text = texts.get(have.get("locale"))
        if text:
            wanted = {"description": text["description"], "keywords": text["keywords"],
                      "promotionalText": text["promotionalText"], "supportUrl": cfg["supportUrl"],
                      "marketingUrl": cfg["marketingUrl"]}
            print(f"{have['locale']} version text and URLs: {compared(have, wanted)}")
        for kind, sets, items, type_key in (
                ("screenshots", "appScreenshotSets", "appScreenshots", "screenshotDisplayType"),
                ("previews", "appPreviewSets", "appPreviews", "previewType")):
            found = store.get(f"/v1/appStoreVersionLocalizations/{loc['id']}/{sets}") or []
            counts = [f"{s['attributes'].get(type_key)} {len(store.get(f'/v1/{sets}/{s['id']}/{items}') or [])}" for s in found]
            print(f"{have.get('locale')} {kind}: {', '.join(counts) or 'none'}")
    detail = (store.get(f"/v1/appStoreVersions/{row['id']}/appStoreReviewDetail") or {}).get("attributes") or {}
    notes = (STORE / "review_notes.txt").read_text(encoding="utf-8").strip()
    print("review: " + ", ".join(f"{key} {'set' if detail.get(key) else 'empty'}"
                                 for key in ("contactFirstName", "contactEmail", "contactPhone", "demoAccountName", "notes")))
    print(f"review notes: {compared(detail, {'notes': notes})}")


def art_name(path: Path, data: bytes) -> str:
    """The name in the Asset Library carries the content, so a second run uploads nothing and new art is a new asset."""
    return f"{path.stem}-{hashlib.md5(data).hexdigest()[:8]}"


def upload_art(store: Store, files: list, wait=time.sleep):
    """Put creative assets (header and search art) into the Asset Library. Never places or submits them."""
    library = store.get(f"/v1/apps/{store.app}/assetLibrary")
    if not library:
        store.problems.append("art: the app has no Asset Library")
        return
    have = {row["attributes"].get("referenceName"): row["attributes"].get("state")
            for row in store.get(f"/v1/appAssetLibraries/{library['id']}/images?limit=200") or []}
    for name, state in sorted(have.items(), key=str):
        print(f"asset library: {name}: {state}")
    for path in files:
        data = path.read_bytes()
        name, size = art_name(path, data), "x".join(map(str, png_size(data[:32])))
        if name in have:
            print(f"art {name}: already in the library ({have[name]})")
            continue
        made = store.send("POST", "/v1/appAssetLibraryImages", {"data": {"type": "appAssetLibraryImages",
            "attributes": {"fileName": path.name, "fileSize": len(data), "category": "CREATIVE_ASSETS", "referenceName": name},
            "relationships": {"assetLibrary": {"data": {"type": "appAssetLibraries", "id": library["id"]}}}}},
            f"art {name} ({size}): reserve")
        if not made:
            continue
        send_parts(data, made["attributes"].get("uploadOperations") or [])
        if store.send("PATCH", f"/v1/appAssetLibraryImages/{made['id']}", {"data": {"type": "appAssetLibraryImages",
                "id": made["id"], "attributes": {"uploaded": True}}}, f"art {name}: commit") is None:
            continue
        for _ in range(12):
            now = (store.get(f"/v1/appAssetLibraryImages/{made['id']}") or {}).get("attributes") or {}
            if now.get("state") not in {"AWAITING_UPLOAD", "UPLOAD_COMPLETE"}:
                break
            wait(5)
        print(f"art {name}: {now.get('state')} {now.get('stateDetails') or ''}".rstrip())
        if now.get("state") == "FAILED":
            store.problems.append(f"art {name}: App Store Connect could not process it")


def fill_waiting(store: Store, cfg: dict, texts: dict) -> int:
    """While a version is with Apple: report it, keep its promotional text current and stock the Asset Library."""
    rows = store.get(f"/v1/apps/{store.app}/appStoreVersions?filter[platform]=IOS&limit=20") or []
    row = next((r for r in rows if state_of(r) in IN_FLIGHT), None)
    if not row:
        print("no version is with Apple; run without waiting to fill the next one")
        return 0
    report_listing(store, cfg, texts, row)
    # Promotional text is the one store field Apple lets change in this state.
    for loc in store.get(f"/v1/appStoreVersions/{row['id']}/appStoreVersionLocalizations") or []:
        text = texts.get(loc["attributes"].get("locale"))
        if text:
            store.patch("appStoreVersionLocalizations", loc, {"promotionalText": text["promotionalText"]},
                        f"{loc['attributes']['locale']} promo text")
    upload_art(store, sorted((STORE / "art").glob("*.png")))
    for problem in store.problems:
        print(f"- {problem}")
    return 1 if store.problems else 0


def main() -> int:
    client = load_client()
    apply = os.environ.get("APPLY") == "1"
    submitting = os.environ.get("SUBMIT") == "1"
    version = marketing_version((ROOT / "Config" / "Base.xcconfig").read_text(encoding="utf-8"))
    cfg = json.loads((STORE / "app.json").read_text(encoding="utf-8"))
    texts = {locale: listing_text(locale) for locale in locales()}
    folder = os.environ.get("SCREENSHOTS_DIR")
    if folder:
        check_screens([p.name for p in Path(folder).glob("*.png")], screen_order())
    auth = client.token(os.environ["ASC_KEY_PATH"], os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"])
    store = Store(client, auth, apply)
    print(f"{'Applying' if apply else 'Dry run'} for version {version}")
    if os.environ.get("WAITING") == "1":
        return fill_waiting(store, cfg, texts)
    if submitting:
        old = os.environ.get("WITHDRAW", "").strip()
        if old:
            stopped = withdraw(store, old, version)
            if stopped:
                return blocked(stopped)
        status, line = in_flight(store, version)
        if status == "done":
            print(line)
            return 0
        if status == "blocked":
            return blocked(line)
    fill_app(store, cfg)
    fill_app_info(store, cfg, texts)
    fill_price(store)
    fill_availability(store, frozenset(cfg.get("excludedTerritories", [])))
    version_row = find_version(store, version)
    if version_row:
        loc = fill_version(store, version_row, cfg, texts)
        attach_build(store, version_row, version)
        fill_review(store, version_row)
        if loc:
            fill_screenshots(store, loc)
    print()
    print(MANUAL_STEPS)
    if store.problems:
        print("\nStill to do:")
        for problem in store.problems:
            print(f"- {problem}")
    return submit(store, version_row, version) if submitting else 0


if __name__ == "__main__":
    sys.exit(main())
