#!/usr/bin/env python3
"""Pull TestFlight crashes, tester feedback, and diagnostic signatures.

The daily workflow files a GitHub issue for each new id. A crash issue carries
its build, exception, and crashed-thread frames; an older crash issue that has
no crash log yet gets it as one comment. Tester email and name, IP addresses,
and user names in paths are never written to the report or the issue. The repo
is public. The .p8 never leaves this process.
"""

import base64
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / ".github" / "scripts" / "testflight-distribute.py"
API_HOST = "https://api.appstoreconnect.apple.com"
ENDPOINTS = (
    ("crash", "/v1/apps/{app}/betaFeedbackCrashSubmissions?limit=20&include=build&fields[builds]=version"),
    ("feedback", "/v1/apps/{app}/betaFeedbackScreenshotSubmissions?limit=20"),
)
# Apple lists diagnostic signatures (hangs, disk writes, launches) for one build, never for an app.
BUILDS_PATH = "/v1/builds?filter[app]={app}&sort=-uploadedDate&limit=5&fields[builds]=version"
SIGNATURES_PATH = "/v1/builds/{build}/diagnosticSignatures?limit=20"
PRIVATE = {"tester", "firstname", "lastname", "contact"}
CRASH_LOG_PATH = "/v1/betaFeedbackCrashSubmissions/{id}/crashLog"
BUILD_PATH = "/v1/builds/{id}?include=preReleaseVersion&fields[builds]=version&fields[preReleaseVersions]=version"
LOG_MARKER = "apple-portal-crash-log:"
SHOT_MARKER = "apple-portal-screenshots:"
SHOT_TYPES = {"image/png": "png", "image/jpeg": "jpg", "image/heic": "heic", "image/webp": "webp"}
MAX_SHOT_BYTES = 15_000_000
LOG_KEYS = (
    "Exception Type",
    "Exception Subtype",
    "Exception Codes",
    "Termination Reason",
    "Triggered by Thread",
    "Triggered by Queue",
)
MAX_FRAMES = 30
MAX_LINE = 200
MAX_HEAD = 6000
MAX_BODY = 16000
EMAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")
IPV4_OCTET = r"(?:25[0-5]|2[0-4]\d|1?\d?\d)"
IPV4 = re.compile(rf"\b(?:{IPV4_OCTET}\.){{3}}{IPV4_OCTET}\b")
HEX4 = r"[0-9A-Fa-f]{1,4}"
IPV6 = re.compile(
    rf"(?<![\w:])(?:(?:{HEX4}:){{7}}{HEX4}"
    rf"|(?:{HEX4}:){{1,7}}:(?:{HEX4}(?::{HEX4}){{0,6}})?"
    rf"|::(?:{HEX4}(?::{HEX4}){{0,6}})?)(?![\w:])"
)
HOME_PATH = re.compile(r"/(Users|home)/[^/\s:]+")
MOBILE_PATH = re.compile(r"/var/mobile/\S*")
UUID = re.compile(r"[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}")


def load_client():
    spec = importlib.util.spec_from_file_location("testflight_distribute", DIST)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def is_private(key: str) -> bool:
    folded = key.lower()
    return "email" in folded or folded in PRIVATE


def public_value(value):
    if isinstance(value, str) and len(value) > 4000:
        return value[:4000] + "…"
    if isinstance(value, dict):
        return {key: public_value(item) for key, item in value.items() if not is_private(key)}
    if isinstance(value, list):
        return [public_value(item) for item in value[:40]]
    return value


def public_attributes(attributes: dict) -> dict:
    return {
        key: public_value(value)
        for key, value in attributes.items()
        if not is_private(key) and key != "screenshots"
    }


def build_id_of(item: dict) -> str:
    data = ((item.get("relationships") or {}).get("build") or {}).get("data") or {}
    return str(data["id"]) if data.get("id") else ""


def rows_from(payload: dict, kind: str) -> list:
    rows = []
    for item in payload.get("data") or []:
        if not isinstance(item, dict) or not item.get("id"):
            continue
        rows.append({
            "kind": kind,
            "id": str(item["id"]),
            "attributes": public_attributes(item.get("attributes") or {}),
            "build_id": build_id_of(item),
            "shots": screenshot_urls(item.get("attributes") or {}),
        })
    return rows


def screenshot_urls(attributes: dict) -> list:
    """Signed https urls of a feedback's screenshots. They expire, so they are only downloaded, never written out."""
    urls = []
    for shot in attributes.get("screenshots") or []:
        url = shot.get("url") if isinstance(shot, dict) else None
        if isinstance(url, str) and url.startswith("https://"):
            urls.append(url)
    return urls


def fetch(url: str) -> tuple:
    with urllib.request.urlopen(url, timeout=30) as response:  # noqa: S310 - https only, checked above
        return response.headers.get_content_type(), response.read(MAX_SHOT_BYTES + 1)


def download_shots(rows: list, directory: Path, get=fetch) -> list:
    """Save each row's screenshots as <id>-<n>.<ext>. Sets row['saved']; returns notes for failures."""
    notes = []
    for row in rows:
        row["saved"] = 0
        for number, url in enumerate(row.get("shots") or [], 1):
            try:
                kind, data = get(url)
            except Exception as error:  # a dead or expired link must not stop the run
                notes.append(f"screenshot {row['id']} {type(error).__name__}")
                continue
            if kind not in SHOT_TYPES or not data or len(data) > MAX_SHOT_BYTES:
                notes.append(f"screenshot {row['id']} unusable ({kind})")
                continue
            directory.mkdir(parents=True, exist_ok=True)
            safe = re.sub(r"[^A-Za-z0-9_-]", "_", row["id"])
            (directory / f"{safe}-{number}.{SHOT_TYPES[kind]}").write_bytes(data)
            row["saved"] += 1
    return notes


def shot_line(row: dict, run_url: str) -> str:
    where = f"workflow run {run_url}, artifact apple-portal-screenshots" if run_url else "the workflow run artifacts"
    return f"{SHOT_MARKER} {row['saved']} file(s) in {where} (kept 7 days, files named {row['id']}-N)"


def api_path(url: str) -> str:
    if url.startswith(API_HOST):
        return url[len(API_HOST):]
    return url


def pending(rows: list, filed_ids: set) -> list:
    return [row for row in rows if row["id"] not in filed_ids]


def issue_title(row: dict) -> str:
    attributes = row["attributes"]
    hint = (
        attributes.get("comment")
        or attributes.get("signature")
        or attributes.get("diagnosticType")
        or attributes.get("deviceModel")
        or row["kind"]
    )
    hint = " ".join(str(hint).split())[:80]
    return sanitize(f"{row['kind']}(testflight): {hint}")


def sanitize(text: str) -> str:
    """Remove what must not reach a public issue: emails, IPs, user names in paths."""
    text = EMAIL.sub("<email>", text)
    text = HOME_PATH.sub(r"/\1/<user>", text)
    text = MOBILE_PATH.sub(lambda match: UUID.sub("<id>", match.group(0)), text)
    text = IPV4.sub("<ip>", text)
    return IPV6.sub("<ip>", text)


def cap(text: str, limit: int) -> str:
    if len(text) <= limit:
        return text
    return text[: limit - 16].rstrip() + "\n...(truncated)"


def tidy(line: str) -> str:
    """One clean line: spaces collapsed, no backticks, short, nothing personal."""
    return sanitize(" ".join(line.replace("`", "'").split()))[:MAX_LINE]


def parse_crash_log(text: str) -> dict:
    """Pick the header lines and the crashed thread's first frames out of a crash log."""
    lines = text.splitlines()
    headers = {}
    version = ""
    for line in lines:
        key, _, value = line.partition(":")
        if key == "Version" and not version:
            version = value.strip()
        elif key in LOG_KEYS and key not in headers and value.strip():
            headers[key] = value.strip()
    triggered = re.match(r"\d+", headers.get("Triggered by Thread", ""))
    start = next((i for i, line in enumerate(lines) if re.match(r"Thread \d+ Crashed:", line)), None)
    if start is None and triggered:
        wanted = f"Thread {triggered.group(0)}:"
        start = next((i for i, line in enumerate(lines) if line.strip() == wanted), None)
    frames = []
    for line in lines[start + 1:] if start is not None else []:
        if not line.strip() or line.startswith("Thread "):
            break
        frames.append(line)
    return {
        "version": version,
        "headers": [(key, headers[key]) for key in LOG_KEYS if key in headers],
        "thread": lines[start].strip().rstrip(":") if start is not None else "",
        "frames": frames[:MAX_FRAMES],
    }


def build_label(payload: dict) -> str:
    """The version and build number of a build response, like "0.1.2 (45)"."""
    number = ((payload.get("data") or {}).get("attributes") or {}).get("version") or ""
    short = ""
    for item in payload.get("included") or []:
        if isinstance(item, dict) and item.get("type") == "preReleaseVersions":
            short = (item.get("attributes") or {}).get("version") or ""
    if short and number:
        return f"{short} ({number})"
    return short or number


def crash_extra(call, auth: str, row: dict) -> dict:
    """The build and crash log for one crash row. A failed call is a note, not a stop."""
    extra = {"build": "", "log": "", "notes": []}
    if row["build_id"]:
        code, payload = call(auth, "GET", BUILD_PATH.format(id=row["build_id"]))
        if code == 200 and isinstance(payload, dict):
            extra["build"] = build_label(payload)
        else:
            extra["notes"].append(f"build {row['build_id']} {code}")
    code, payload = call(auth, "GET", CRASH_LOG_PATH.format(id=row["id"]))
    if code == 200 and isinstance(payload, dict):
        attributes = (payload.get("data") or {}).get("attributes") or {}
        extra["log"] = attributes.get("logText") or ""
    else:
        extra["notes"].append(f"crash log {row['id']} {code}")
    return extra


def crash_section(extra: dict) -> str:
    """Markdown for the build and crash log. The marker line is only written with a log."""
    parsed = parse_crash_log(extra["log"])
    build = extra["build"] or parsed["version"]
    lines = ["## Crash log", ""]
    if extra["log"]:
        lines += [f"{LOG_MARKER} attached", ""]
    lines.append(f"build: {tidy(build) or 'unknown'}")
    if not extra["log"]:
        lines.append("crash log: not available from App Store Connect yet")
        return "\n".join(lines)
    lines += [f"{key}: {tidy(value)}" for key, value in parsed["headers"]]
    if parsed["frames"]:
        lines += ["", f"{tidy(parsed['thread']) or 'Triggering thread'}, first {MAX_FRAMES} frames:", "", "```"]
        lines += [tidy(frame) for frame in parsed["frames"]]
        lines.append("```")
    else:
        lines.append("crashed thread: not found in the log")
    return "\n".join(lines)


def issue_body(row: dict, extra: dict = None) -> str:
    lines = [f"apple-portal-id: {row['id']}", f"kind: {row['kind']}", ""]
    for key in sorted(row["attributes"]):
        lines.append(f"- {key}: {row['attributes'][key]}")
    lines.append("")
    lines.append("Filed from App Store Connect. No tester email or name is included.")
    body = cap("\n".join(lines), MAX_HEAD)
    if extra:
        body += "\n\n" + crash_section(extra)
    return cap(sanitize(body), MAX_BODY)


def ids_in_issues(issues: list) -> set:
    found = set()
    for issue in issues:
        for line in (issue.get("body") or "").splitlines():
            if line.startswith("apple-portal-id:"):
                found.add(line.split(":", 1)[1].strip())
    return found


def collect(call, auth: str, app_id: str) -> tuple:
    rows = []
    errors = []
    for kind, template in ENDPOINTS:
        path = template.format(app=app_id)
        pages = 0
        while path and pages < 3:
            code, payload = call(auth, "GET", path)
            if code != 200 or not isinstance(payload, dict):
                errors.append(f"{kind} {code}")
                break
            rows.extend(rows_from(payload, kind))
            nxt = (payload.get("links") or {}).get("next")
            path = api_path(nxt) if nxt else ""
            pages += 1
    signatures, failed = collect_signatures(call, auth, app_id)
    return rows + signatures, errors + failed


def collect_signatures(call, auth: str, app_id: str) -> tuple:
    """The signatures of the newest builds. Apple gives the same backtrace a new id in every build, so the id here comes
    from the backtrace, and the newest build that has it speaks for the others."""
    code, payload = call(auth, "GET", BUILDS_PATH.format(app=app_id))
    if code != 200 or not isinstance(payload, dict):
        return [], [f"diagnostic builds {code}"]
    found = {}
    errors = []
    for build in payload.get("data") or []:
        code, page = call(auth, "GET", SIGNATURES_PATH.format(build=build["id"]))
        number = (build.get("attributes") or {}).get("version") or build["id"]
        if code != 200 or not isinstance(page, dict):
            errors.append(f"diagnostic build {number} {code}")
            continue
        for row in rows_from(page, "diagnostic"):
            attributes = row["attributes"]
            text = f"{attributes.get('diagnosticType')} {attributes.get('signature')}"
            row["id"] = "signature-" + hashlib.sha256(text.encode()).hexdigest()[:16]
            attributes["build"] = number
            found.setdefault(row["id"], row)
    return list(found.values()), errors


def key_file() -> tuple:
    given = os.environ.get("ASC_KEY_PATH")
    if given:
        return given, False
    raw = os.environ.get("ASC_KEY_P8_BASE64")
    if not raw:
        return "", False
    handle, path = tempfile.mkstemp(prefix="asc-", suffix=".p8")
    os.write(handle, base64.b64decode(raw))
    os.close(handle)
    os.chmod(path, 0o600)
    return path, True


def gh_output(*args: str) -> str:
    return subprocess.check_output(["gh", *args], text=True)


def gh_run(*args: str) -> None:
    subprocess.run(["gh", *args], check=True)


def filed_issues(repo: str) -> list:
    raw = gh_output(
        "search", "issues", "apple-portal-id",
        "--repo", repo, "--limit", "100", "--json", "number,body",
    )
    return json.loads(raw)


def issue_comments(repo: str, number: int) -> list:
    raw = gh_output("issue", "view", str(number), "--repo", repo, "--json", "comments")
    return [comment.get("body") or "" for comment in json.loads(raw).get("comments") or []]


def has_crash_log(text: str) -> bool:
    return any(line.startswith(LOG_MARKER) for line in text.splitlines())


def issues_by_id(issues: list) -> dict:
    found = {}
    for issue in issues:
        for known in ids_in_issues([issue]):
            found[known] = issue
    return found


def file_new(repo: str, rows: list, call, auth: str, run_url: str = "") -> tuple:
    """Open an issue per new id. Add the crash log once to a crash issue that lacks it."""
    filed = issues_by_id(filed_issues(repo))
    opened = []
    commented = []
    notes = []
    for row in pending(rows, set(filed)):
        extra = crash_extra(call, auth, row) if row["kind"] == "crash" else None
        notes += extra["notes"] if extra else []
        body = issue_body(row, extra)
        if row.get("saved"):
            body += "\n\n" + shot_line(row, run_url)
        gh_run(
            "issue", "create", "--repo", repo,
            "--title", issue_title(row), "--body", body,
        )
        opened.append(row["id"])
    for row in rows:
        issue = filed.get(row["id"])
        if issue is not None and row.get("saved") and SHOT_MARKER not in (issue.get("body") or ""):
            if not any(SHOT_MARKER in text for text in issue_comments(repo, issue["number"])):
                gh_run(
                    "issue", "comment", str(issue["number"]), "--repo", repo,
                    "--body", shot_line(row, run_url),
                )
                commented.append(row["id"])
        if issue is None or row["kind"] != "crash" or has_crash_log(issue.get("body") or ""):
            continue
        if any(has_crash_log(text) for text in issue_comments(repo, issue["number"])):
            continue
        extra = crash_extra(call, auth, row)
        notes += extra["notes"]
        if extra["log"]:
            gh_run(
                "issue", "comment", str(issue["number"]), "--repo", repo,
                "--body", cap(sanitize(crash_section(extra)), MAX_BODY),
            )
            commented.append(row["id"])
    return opened, commented, notes


def report(rows: list, errors: list) -> str:
    lines = [f"{len(rows)} reports"]
    for error in errors:
        lines.append(f"endpoint failed: {error}")
    for row in rows:
        lines.append(f"{row['kind']} {row['id']}")
    return "\n".join(lines)


def main() -> int:
    if not os.environ.get("ASC_KEY_ID") or not os.environ.get("ASC_ISSUER_ID"):
        print("skipped: App Store Connect key is not set")
        return 0
    path, temporary = key_file()
    if not path:
        print("skipped: App Store Connect key is not set")
        return 0
    try:
        client = load_client()
        auth = client.token(path, os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"])
        rows, errors = collect(client.call, auth, client.APP_ID)
        call = client.call
    finally:
        if temporary:
            os.remove(path)
    print(report(rows, errors))
    if "--file-issues" in sys.argv:
        repo = os.environ.get("GITHUB_REPOSITORY") or "AnyRouterHQ/AnyRouterApp"
        run_id = os.environ.get("GITHUB_RUN_ID")
        run_url = f"{os.environ.get('GITHUB_SERVER_URL', 'https://github.com')}/{repo}/actions/runs/{run_id}" if run_id else ""
        shots_dir = os.environ.get("APPLE_PORTAL_SHOTS_DIR")
        shot_notes = download_shots([r for r in rows if r.get("shots")], Path(shots_dir)) if shots_dir else []
        opened, commented, notes = file_new(repo, rows, call, auth, run_url)
        notes += shot_notes
        for note in notes:
            print(f"crash detail failed: {note}")
        print(f"opened {len(opened)}, added crash log to {len(commented)}")
    if errors and not rows:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
