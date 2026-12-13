#!/usr/bin/env python3
"""Validate language packs and derive macOS bundle names from the same text."""
import argparse
import datetime
import json
from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parents[1]


def unique_keys(pairs):
    """Reject duplicate JSON keys before they silently discard a translation."""
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate JSON key: {key}")
        result[key] = value
    return result


def load_packs(root=ROOT):
    """Load and validate the editable catalogs; partial new languages use English."""
    packs = {}
    for path in sorted((root / "Sources/Resources/Localization").glob("*.json")):
        if not re.fullmatch(r"[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*", path.stem):
            raise ValueError(f"Invalid language identifier: {path.stem}")
        packs[path.stem] = json.loads(path.read_text(), object_pairs_hook=unique_keys)
    if "en" not in packs:
        raise ValueError("Sources/Resources/Localization/en.json is required as the fallback language")
    for language, pack in packs.items():
        if not isinstance(pack, dict) or pack.keys() - {"name", "strings", "guide", "changelog"}:
            raise ValueError(f"{language}: expected name, strings, guide and changelog fields")
        if not isinstance(pack.get("name"), str) or not pack["name"].strip():
            raise ValueError(f"{language}: a native language name is required")
        strings = pack.get("strings")
        if not isinstance(strings, dict) or not all(isinstance(v, str) and v.strip() for v in strings.values()):
            raise ValueError(f"{language}: strings must contain nonempty text")
        for key, value in strings.items():
            original = packs["en"]["strings"].get(key)
            if original is None:
                raise ValueError(f"{language}: unknown text key {key}")
            if set(re.findall(r"\{\d+\}", value)) != set(re.findall(r"\{\d+\}", original)):
                raise ValueError(f"{language}: parameters differ for {key}")
        guide = pack.get("guide")
        if guide is not None:
            if not isinstance(guide, dict) or not isinstance(guide.get("source"), str) or not isinstance(guide.get("chapters"), list) or not guide["chapters"]:
                raise ValueError(f"{language}: guide needs a source and chapters")
            for chapter in guide["chapters"]:
                if not isinstance(chapter, dict) or not all(isinstance(chapter.get(key), str) and chapter[key].strip() for key in ("title", "markdown")):
                    raise ValueError(f"{language}: empty guide chapter")
        versions = set()
        if not isinstance(pack.get("changelog", []), list):
            raise ValueError(f"{language}: changelog must be an array")
        for index, release in enumerate(pack.get("changelog", [])):
            if not isinstance(release, dict) or not {"version", "date", "changes"} <= release.keys():
                raise ValueError(f"{language}: each release needs version, date and changes")
            version, date = release["version"], release["date"]
            if version is not None and (not isinstance(version, str) or not re.fullmatch(r"\d+\.\d+\.\d+", version)):
                raise ValueError(f"{language}: invalid changelog version {version}")
            if version in versions or (version is None and (index != 0 or date is not None)):
                raise ValueError(f"{language}: duplicate or misplaced current-build changelog")
            if version is not None:
                if not isinstance(date, str):
                    raise ValueError(f"{language}: a released version needs a date")
                datetime.date.fromisoformat(date)
            changes = release["changes"]
            if not isinstance(changes, list) or not changes or not all(isinstance(item, str) and item.strip() for item in changes):
                raise ValueError(f"{language}: changelog needs completed changes")
            versions.add(version)
    base = packs["en"]
    if not base.get("guide") or not base.get("changelog") or not base["strings"].get("app.name"):
        raise ValueError("English must supply the app name, guide and changelog fallbacks")
    dates = {entry["version"]: entry["date"] for entry in base["changelog"]}
    for language, pack in packs.items():
        for entry in pack.get("changelog", []):
            if entry["version"] not in dates or entry["date"] != dates[entry["version"]]:
                raise ValueError(f"{language}: changelog versions and dates must match English")
    return packs


def bundle_info(packs, root=ROOT):
    """Read fixed app metadata and discover supported languages from their files."""
    info = plistlib.loads((root / "Configuration/Info.plist").read_bytes())
    info["CFBundleLocalizations"] = sorted(packs)
    info["CFBundleName"] = info["CFBundleDisplayName"] = packs["en"]["strings"]["app.name"]
    return info


def write_bundle(app, packs, root=ROOT):
    """Write generated Info.plist and localized system names into a built app."""
    resources = app / "Contents/Resources"
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps(bundle_info(packs, root)))
    for file in resources.glob("*.lproj/InfoPlist.strings"):
        if file.parent.stem not in packs:
            file.unlink()
            if not any(file.parent.iterdir()):
                file.parent.rmdir()
    for language, pack in packs.items():
        directory = resources / f"{language}.lproj"
        directory.mkdir(parents=True, exist_ok=True)
        name = pack["strings"].get("app.name", packs["en"]["strings"]["app.name"])
        (directory / "InfoPlist.strings").write_bytes(plistlib.dumps({"CFBundleName": name, "CFBundleDisplayName": name}))


def main():
    """Check source catalogs, optionally generating the app's system resources."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, help="built app to receive generated metadata")
    args = parser.parse_args()
    packs = load_packs()
    # Cabinet ships bilingual release notes. Other languages can rely on English.
    chinese = packs.get("zh-Hans", {}).get("changelog", [])
    if not chinese or chinese[0]["version"] != packs["en"]["changelog"][0]["version"]:
        parser.error("zh-Hans.json needs a first changelog entry matching en.json")
    if args.bundle:
        write_bundle(args.bundle, packs)
    print(f"Localization: {', '.join(packs)}; {len(packs['en']['strings'])} text keys")


if __name__ == "__main__":
    main()
