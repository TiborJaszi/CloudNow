#!/usr/bin/env python3
"""Adds the test files to the app CI built and installs it on the Apple TVs through atvloadly.

    tools/deploy.py ARTIFACTS [NAME]     the folder `gh run download` made: ipa/ and media/; NAME = only that Apple TV
"""
import json
import subprocess
import sys
import time
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PRIVATE = ROOT / "build/private"
ATVLOADLY = "http://192.168.31.95:5533"
BUNDLE = "website.ceges.atmostester"
TIMEOUT = 600


def api(path, method="GET"):
    with urllib.request.urlopen(urllib.request.Request(ATVLOADLY + path, method=method), timeout=60) as reply:
        answer = json.load(reply)
    if answer["code"] != 200:
        sys.exit(f"atvloadly {path}: {answer['msg']}")
    return answer["data"]


def installed():
    return {a["udid"]: a for a in api("/api/apps") if a["bundle_identifier"].startswith(BUNDLE)}


def add_media(source, folders, target):
    target.write_bytes(source.read_bytes())
    with zipfile.ZipFile(target, "a", zipfile.ZIP_DEFLATED, compresslevel=1) as ipa:
        for folder in folders:
            for file in sorted(p for p in folder.rglob("*") if p.is_file()):
                ipa.write(file, f"Payload/AtmosTester.app/Media/{file.relative_to(folder)}")


def install(ipa, device, account):
    form = {"account": account, "device_id": device["id"], "signing_mode": "apple_id", "file": f"@{ipa}"}
    args = [x for key, value in form.items()
            for x in (("-F" if key == "file" else "--form-string"), f"{key}={value}")]
    reply = subprocess.run(["curl", "-s", "-m", "300", *args, f"{ATVLOADLY}/api/install"],
                           capture_output=True, text=True, check=True).stdout
    answer = json.loads(reply)
    if answer["code"] != 200:
        sys.exit(f"{device['name']}: {answer['msg']}")


def main():
    ipa = ROOT / "build/AtmosTester-full.ipa"
    artifacts = Path(sys.argv[1])
    only = sys.argv[2] if len(sys.argv) > 2 else None
    add_media(artifacts / "ipa/AtmosTester.ipa", [artifacts / "media/Media", PRIVATE], ipa)
    print(f"{ipa.name}: {ipa.stat().st_size / 1e6:.0f} MB")

    # The Apple ID that already signs CloudNow.
    account = next(a["account"] for a in api("/api/apps") if a["account"])
    for device in api("/api/devices"):
        if device["device_class"] != "AppleTV" or only not in (None, device["name"]):
            continue
        before = installed().get(device["udid"], {}).get("refreshed_date")
        install(ipa, device, account)
        # The API only queues the job; the app's date changes when it is really on the TV.
        deadline = time.time() + TIMEOUT
        while time.time() < deadline:
            time.sleep(5)
            now = installed().get(device["udid"], {})
            if now.get("refreshed_date") != before and now.get("refreshed_result"):
                print(f"{device['name']}: installed {now['version']}, signed until {now['expiration_date'][:16]}")
                break
        else:
            sys.exit(f"{device['name']}: not installed after {TIMEOUT} s, see {ATVLOADLY}")


if __name__ == "__main__":
    main()
