#!/usr/bin/env python3
"""Pull TestFlight crashes, tester feedback, and diagnostic signatures.

The daily workflow files a GitHub issue for each new id. Tester email and name
are never written to the report or the issue. The .p8 never leaves this process.
"""

import base64
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / ".github" / "scripts" / "testflight-distribute.py"
API_HOST = "https://api.appstoreconnect.apple.com"
ENDPOINTS = (
    ("crash", "/v1/apps/{app}/betaFeedbackCrashSubmissions?limit=20"),
    ("feedback", "/v1/apps/{app}/betaFeedbackScreenshotSubmissions?limit=20"),
    ("diagnostic", "/v1/apps/{app}/diagnosticSignatures?limit=20"),
)
PRIVATE = {"tester", "firstname", "lastname", "contact"}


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


def rows_from(payload: dict, kind: str) -> list:
    rows = []
    for item in payload.get("data") or []:
        if not isinstance(item, dict) or not item.get("id"):
            continue
        rows.append({
            "kind": kind,
            "id": str(item["id"]),
            "attributes": public_attributes(item.get("attributes") or {}),
        })
    return rows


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
    prefix = "feedback" if row["kind"] == "feedback" else "crash"
    return f"{prefix}(testflight): {hint}"


def issue_body(row: dict) -> str:
    lines = [f"apple-portal-id: {row['id']}", f"kind: {row['kind']}", ""]
    for key in sorted(row["attributes"]):
        lines.append(f"- {key}: {row['attributes'][key]}")
    lines.append("")
    lines.append("Filed from App Store Connect. No tester email or name is included.")
    return "\n".join(lines)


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
    return rows, errors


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


def filed_issues(repo: str) -> list:
    raw = subprocess.check_output(
        [
            "gh", "search", "issues", "apple-portal-id",
            "--repo", repo, "--limit", "100", "--json", "body",
        ],
        text=True,
    )
    return json.loads(raw)


def file_new(repo: str, rows: list) -> list:
    known = ids_in_issues(filed_issues(repo))
    opened = []
    for row in pending(rows, known):
        subprocess.run(
            [
                "gh", "issue", "create", "--repo", repo,
                "--title", issue_title(row), "--body", issue_body(row),
            ],
            check=True,
        )
        opened.append(row["id"])
    return opened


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
    finally:
        if temporary:
            os.remove(path)
    print(report(rows, errors))
    if "--file-issues" in sys.argv:
        repo = os.environ.get("GITHUB_REPOSITORY") or "AnyRouterHQ/AnyRouterApp"
        opened = file_new(repo, rows)
        print(f"opened {len(opened)}")
    if errors and not rows:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
