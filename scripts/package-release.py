#!/usr/bin/env python3
"""Validate release metadata and prepare a signed DMG locally; never publish."""
import argparse
import base64
import datetime
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from localization import load_packs, bundle_info

ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "https://github.com/Q1ngSong/Cabinet"


def run(*command, **kwargs):
    return subprocess.run(command, cwd=ROOT, check=True, **kwargs)


def metadata():
    packs = load_packs(ROOT)
    info = bundle_info(packs, ROOT)
    version = info["CFBundleShortVersionString"]
    if (info.get("SUFeedURL") != REPOSITORY + "/releases/latest/download/appcast.xml"
            or len(base64.b64decode(info.get("SUPublicEDKey", ""), validate=True)) != 32
            or info.get("SURequireSignedFeed") is not True
            or info.get("SUVerifyUpdateBeforeExtraction") is not True):
        raise ValueError("Release requires the Cabinet HTTPS feed and signed update verification")
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or info["CFBundleVersion"] != version:
        raise ValueError("Bundle versions must match X.Y.Z")
    swift = (ROOT / "Sources/CabinetApp.swift").read_text()
    app_version = re.search(r'static let version = "([^"]+)"', swift)
    if not app_version or app_version.group(1) != version:
        raise ValueError("App and bundle versions differ")
    if os.environ.get("GITHUB_REF_TYPE") == "tag" and os.environ.get("GITHUB_REF_NAME") != "v" + version:
        raise ValueError("Release tag does not match the App version")
    history = packs["en"]["changelog"]
    if not history or history[0]["version"] != version or any(item["version"] is None for item in history):
        raise ValueError("Finalize the current bilingual changelog before packaging")
    if len({item["version"] for item in history}) != len(history):
        raise ValueError("Duplicate changelog version")
    datetime.date.fromisoformat(history[0]["date"])
    notes = [f"# Cabinet {version}", "", "macOS 27 · Apple Silicon (arm64)", ""]
    for language, title in [("zh-Hans", "更新内容"), ("en", "Changes")]:
        localized = packs[language]["changelog"]
        if localized[0]["version"] != version:
            raise ValueError(f"Finalize the {language} changelog before packaging")
        changes = localized[0]["changes"]
        if not changes or not all(isinstance(item, str) and item.strip() for item in changes):
            raise ValueError("Both changelog languages must contain completed changes")
        notes.extend([f"## {title}", "", *[f"- {item}" for item in changes], ""])
    notes.extend(["## 安装 / Install", "", "打开 DMG，将 Cabinet 拖入应用程序；在诊断页授予辅助功能权限。此构建使用固定签名，尚未经过 Apple 公证。", "", "Open the DMG and drag Cabinet into Applications. Grant Accessibility access in Diagnostics. This build uses a fixed signing certificate and is not notarized by Apple.", "", "[Website and demo](https://q1ngsong.github.io/Cabinet/#demo) · [Source](https://github.com/Q1ngSong/Cabinet)", ""])
    return info, version, "\n".join(notes)


def write_appcast(output, dmg, info, notes, *, critical=False):
    """Generate and verify the signed feed for the same DMG used for first installs."""
    tools = ROOT / ".build/artifacts/sparkle/Sparkle/bin"
    key_file = os.environ.get("SPARKLE_PRIVATE_KEY_FILE")
    key = ["--ed-key-file", key_file] if key_file else ["--account", info["CFBundleIdentifier"]]
    if key_file and not Path(key_file).is_file():
        raise ValueError("SPARKLE_PRIVATE_KEY_FILE does not exist")
    version = info["CFBundleVersion"]
    critical_args = ["--critical-update-version", version] if critical else []
    prefix = f"{REPOSITORY}/releases/download/v{version}/"
    release_notes = dmg.with_suffix(".md")
    release_notes.write_text(notes)
    try:
        run(str(tools / "generate_appcast"), *key, *critical_args, "--download-url-prefix", prefix,
            "--link", REPOSITORY, "--maximum-deltas", "0", "--embed-release-notes", str(output))
    finally:
        release_notes.unlink()
    feed = output / "appcast.xml"
    namespace = {"s": "http://www.andymatuschak.org/xml-namespaces/sparkle"}
    items = ET.parse(feed).findall("./channel/item")
    if len(items) != 1 or items[0].findtext("s:version", namespaces=namespace) != version:
        raise ValueError("Update feed version differs from the packaged app")
    marker = items[0].find("s:criticalUpdate", namespace)
    marked_version = None if marker is None else marker.get("{" + namespace["s"] + "}version", "")
    if marked_version != (version if critical else None):
        raise ValueError("Update feed critical marker differs from the requested release")
    enclosure = items[0].find("enclosure")
    if (enclosure is None or enclosure.get("url") != prefix + dmg.name
            or enclosure.get("length") != str(dmg.stat().st_size)):
        raise ValueError("Update feed does not describe the verified release DMG")
    signature = enclosure.get("{" + namespace["s"] + "}edSignature")
    if not signature:
        raise ValueError("Update signature missing; the private key must match SUPublicEDKey")
    run(str(tools / "sign_update"), "--verify", *key, str(dmg), signature)
    run(str(tools / "sign_update"), "--verify", *key, str(feed))
    return feed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="check versions and notes without building")
    args = parser.parse_args()
    info, version, notes = metadata()
    # Match one release exactly so a stale CI setting cannot mark subsequent releases.
    critical = os.environ.get("CABINET_CRITICAL_RELEASE") == version
    print(f"Sparkle update for {version} is {'critical' if critical else 'regular'}")
    if args.check:
        print(f"Cabinet {version}: App, bundle and bilingual changelog agree")
        return
    pin = ROOT / "Configuration/signing.json"
    identity = os.environ.get("CABINET_SIGNING_IDENTITY") or (json.loads(pin.read_text())["certificateSHA1"] if pin.exists() else "")
    if not re.fullmatch(r"[0-9A-Fa-f]{40}", identity):
        raise ValueError("Release packaging requires the fixed certificate fingerprint; ad-hoc signing is not allowed")
    output = ROOT / "dist/release"
    if output.exists() and any(output.iterdir()):
        raise ValueError("dist/release is not empty; move the previous artifacts aside first")
    # Snapshot public credits before building; a failed fetch leaves the previous snapshot intact.
    run("python3", "scripts/contributors.py", "--refresh")
    if (ROOT / "Tests/CabinetTests").is_dir():
        run("sh", "scripts/check.sh")
    run("sh", "scripts/build.sh")
    app = ROOT / "dist/Cabinet.app"
    requirement = f'=identifier "{info["CFBundleIdentifier"]}" and certificate leaf = H"{identity}"'
    run("codesign", "--verify", "--deep", "--strict", "-R", requirement, str(app))
    built = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if built != info:
        raise ValueError("Packaged App metadata differs from the source")
    arches = run("lipo", "-archs", str(app / "Contents/MacOS/Cabinet"), capture_output=True, text=True).stdout.strip()
    if arches != "arm64" or info["LSMinimumSystemVersion"] != "27.0":
        raise ValueError("This release target is macOS 27 / arm64")
    for file in app.rglob("*"):
        if file.is_file():
            data = file.read_bytes()
            if any(marker.encode(encoding) in data for marker in ["/Users/", "-----BEGIN PRIVATE KEY", "-----BEGIN RSA PRIVATE KEY"] for encoding in ["utf-8", "utf-16le", "utf-16be"]):
                raise ValueError(f"Private build data in {file.relative_to(app)}")
    output.mkdir(parents=True, exist_ok=True)
    dmg = output / f"Cabinet_{version}_arm64.dmg"
    with tempfile.TemporaryDirectory(prefix="cabinet-release-", dir=ROOT / ".build") as temporary:
        stage = Path(temporary) / "image"
        stage.mkdir()
        run("ditto", "--norsrc", "--noextattr", str(app), str(stage / "Cabinet.app"))
        (stage / "Applications").symlink_to("/Applications")
        run("hdiutil", "create", "-volname", "Cabinet", "-srcfolder", str(stage), "-format", "UDZO", str(dmg))
        run("hdiutil", "verify", str(dmg))
        mount = Path(temporary) / "mounted"
        mount.mkdir()
        run("hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", str(mount), str(dmg))
        try:
            run("codesign", "--verify", "--deep", "--strict", "-R", requirement, str(mount / "Cabinet.app"))
            for file in app.rglob("*"):
                if file.is_file() and file.read_bytes() != (mount / "Cabinet.app" / file.relative_to(app)).read_bytes():
                    raise ValueError("Mounted DMG differs from the verified App")
        finally:
            run("hdiutil", "detach", str(mount))
    feed = write_appcast(output, dmg, info, notes, critical=critical)
    (output / "SHA256SUMS").write_text("".join(
        f"{hashlib.sha256(file.read_bytes()).hexdigest()}  {file.name}\n" for file in (dmg, feed)))
    (output / "release-notes.md").write_text(notes)
    print(f"Prepared {dmg.name}, signed appcast.xml, SHA256SUMS and bilingual release notes in {output}")


if __name__ == "__main__":
    main()
