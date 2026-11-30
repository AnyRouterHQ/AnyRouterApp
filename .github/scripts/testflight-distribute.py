#!/usr/bin/env python3
"""After an upload, wait until the build is valid, write What to Test, and add it to both groups.

Internal testers can install as soon as the build is valid. External testers wait for Beta App Review.
The account holder fills an empty review contact. A phone number is never invented.
"""

import base64
import json
import os
import re
import subprocess
import time
import urllib.error
import urllib.request

APP_ID = "6840879956"
GROUPS = {
    "2304612a-4fbb-4bba-959e-6e2f7761f0d4": "Internal",
    "50b5ee65-3562-48ff-9a12-7cc060e03e52": "External",
}
API = "https://api.appstoreconnect.apple.com"


def whats_new(changelog: str, version: str) -> str:
    """Tester-facing notes for one version. Links and commit ids are dropped."""
    start = changelog.find(f"## [{version}]")
    if start < 0:
        return f"What to try in {version}."
    rest = changelog[start:]
    nxt = rest.find("\n## [", 1)
    section = rest[:nxt] if nxt > 0 else rest
    bullets = []
    for line in section.splitlines():
        line = line.strip()
        if not line.startswith("*") and not line.startswith("-"):
            continue
        text = line[2:].strip() if line[:2] in {"* ", "- "} else line.lstrip("*-").strip()
        text = re.sub(r"\*\*[^*]+:\*\*\s*", "", text)
        text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
        text = re.sub(r"\(#\d+\)", "", text)
        text = re.sub(r"\([0-9a-f]{7,}\)", "", text)
        text = re.sub(r"\s+", " ", text).strip(" .")
        if text:
            bullets.append(text[0].upper() + text[1:] + ".")
    body = f"What to try in {version}."
    if bullets:
        body += "\n\n" + "\n".join(f"- {item}" for item in bullets)
    return body[:4000]


def b64url(data: bytes) -> bytes:
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def der_to_raw(der: bytes) -> bytes:
    """OpenSSL ES256 signatures are DER. App Store Connect wants the raw 64 bytes."""
    if der[0] != 0x30:
        raise ValueError("not a DER signature")
    index = 2
    def read_int(buf, i):
        if buf[i] != 0x02:
            raise ValueError("not an integer")
        length = buf[i + 1]
        start = i + 2
        value = buf[start:start + length].lstrip(b"\x00")
        return value.rjust(32, b"\x00"), start + length
    r, index = read_int(der, index)
    s, _ = read_int(der, index)
    return r + s


def token(key_path: str, key_id: str, issuer: str) -> str:
    now = int(time.time())
    header = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    payload = b64url(json.dumps({"iss": issuer, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}).encode())
    signing = header + b"." + payload
    der = subprocess.check_output(["openssl", "dgst", "-sha256", "-sign", key_path], input=signing)
    return (signing + b"." + b64url(der_to_raw(der))).decode()


def call(auth: str, method: str, path: str, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        API + path, data=data, method=method,
        headers={"Authorization": f"Bearer {auth}", "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            raw = resp.read().decode()
            return resp.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as err:
        raw = err.read().decode()
        try:
            parsed = json.loads(raw)
        except json.JSONDecodeError:
            parsed = {"errors": [{"detail": raw[:300]}]}
        return err.code, parsed


def wait_for_build(auth: str, build_number: str) -> str:
    deadline = time.time() + 25 * 60
    while True:
        code, data = call(auth, "GET", f"/v1/builds?filter[app]={APP_ID}&filter[version]={build_number}&limit=1")
        if code != 200:
            raise SystemExit(f"Could not list builds ({code})")
        rows = data.get("data") or []
        if rows:
            state = rows[0]["attributes"].get("processingState")
            print(f"build {build_number} {state}")
            if state == "VALID":
                return rows[0]["id"]
            if state in {"FAILED", "INVALID"}:
                raise SystemExit(f"Build {build_number} is {state}")
        if time.time() > deadline:
            raise SystemExit(f"Build {build_number} was not ready after 25 minutes")
        time.sleep(30)


def set_whats_new(auth: str, build_id: str, text: str):
    code, data = call(auth, "GET", f"/v1/builds/{build_id}/betaBuildLocalizations")
    rows = data.get("data") or []
    if rows:
        loc_id = rows[0]["id"]
        code, data = call(auth, "PATCH", f"/v1/betaBuildLocalizations/{loc_id}", {
            "data": {"type": "betaBuildLocalizations", "id": loc_id, "attributes": {"whatsNew": text}},
        })
    else:
        code, data = call(auth, "POST", "/v1/betaBuildLocalizations", {
            "data": {
                "type": "betaBuildLocalizations",
                "attributes": {"locale": "en-US", "whatsNew": text},
                "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
            },
        })
    if code not in {200, 201}:
        detail = (data.get("errors") or [{}])[0].get("detail", "")
        print(f"What to Test was not saved ({code}) {detail[:180]}")
    else:
        print("What to Test saved")


def add_to_group(auth: str, group_id: str, name: str, build_id: str):
    code, data = call(auth, "POST", f"/v1/betaGroups/{group_id}/relationships/builds", {
        "data": [{"type": "builds", "id": build_id}],
    })
    if code in {204, 200, 201, 409}:
        print(f"{name} group has the build")
        return
    detail = (data.get("errors") or [{}])[0].get("detail", "")
    print(f"{name} group was not updated ({code}) {detail[:180]}")


def ensure_description(auth: str):
    code, data = call(auth, "GET", f"/v1/apps/{APP_ID}/betaAppLocalizations")
    rows = data.get("data") or []
    description = "AnyRouter is a chat app for iPhone and iPad. This beta is the current 0.1 build. Tell us what broke."
    if rows:
        loc = rows[0]
        if loc["attributes"].get("description"):
            print("Beta description is already set")
            return
        code, data = call(auth, "PATCH", f"/v1/betaAppLocalizations/{loc['id']}", {
            "data": {"type": "betaAppLocalizations", "id": loc["id"], "attributes": {"description": description}},
        })
    else:
        code, data = call(auth, "POST", "/v1/betaAppLocalizations", {
            "data": {
                "type": "betaAppLocalizations",
                "attributes": {"locale": "en-US", "description": description},
                "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}},
            },
        })
    if code in {200, 201}:
        print("Beta description saved")
    else:
        detail = (data.get("errors") or [{}])[0].get("detail", "")
        print(f"Beta description was not saved ({code}) {detail[:180]}")


def ensure_contact(auth: str):
    code, detail = call(auth, "GET", f"/v1/apps/{APP_ID}/betaAppReviewDetail")
    if code != 200:
        print("Beta review contact was not read")
        return
    attrs = detail["data"]["attributes"]
    if attrs.get("contactEmail") and attrs.get("contactFirstName"):
        print("Beta review contact is already set")
        return
    code, users = call(auth, "GET", "/v1/users?limit=20")
    holder = next((u["attributes"] for u in users.get("data", []) if "ACCOUNT_HOLDER" in (u["attributes"].get("roles") or [])), None)
    if not holder or not holder.get("username"):
        print("No account holder to use as the review contact")
        return
    patch = {
        "contactFirstName": holder.get("firstName") or "AnyRouter",
        "contactLastName": holder.get("lastName") or "Team",
        "contactEmail": holder["username"],
    }
    code, data = call(auth, "PATCH", f"/v1/betaAppReviewDetails/{detail['data']['id']}", {
        "data": {"type": "betaAppReviewDetails", "id": detail["data"]["id"], "attributes": patch},
    })
    if code == 200:
        print("Beta review contact filled from the account holder")
        return
    message = (data.get("errors") or [{}])[0].get("detail", "")
    if "contactPhone" in message:
        print("External review still needs a phone number on the TestFlight beta contact. Set it once in App Store Connect. Internal testers are not blocked.")
        return
    print(f"Beta review contact was not saved ({code}) {message[:180]}")


def submit_external(auth: str, build_id: str):
    code, data = call(auth, "POST", "/v1/betaAppReviewSubmissions", {
        "data": {
            "type": "betaAppReviewSubmissions",
            "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
        },
    })
    if code in {201, 200, 409}:
        print("External review submitted")
        return
    detail = (data.get("errors") or [{}])[0].get("detail", "")
    print(f"External review was not submitted ({code}) {detail[:240]}")


def main():
    key = os.environ["ASC_KEY_PATH"]
    auth = token(key, os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"])
    build_number = os.environ["BUILD_NUMBER"]
    version = os.environ.get("TAG", "").removeprefix("v") or "this build"
    changelog = ""
    path = os.environ.get("CHANGELOG", "CHANGELOG.md")
    if os.path.exists(path):
        changelog = open(path, encoding="utf-8").read()
    notes = whats_new(changelog, version)
    build_id = wait_for_build(auth, build_number)
    set_whats_new(auth, build_id, notes)
    for group_id, name in GROUPS.items():
        add_to_group(auth, group_id, name, build_id)
    ensure_description(auth)
    ensure_contact(auth)
    submit_external(auth, build_id)


if __name__ == "__main__":
    main()
