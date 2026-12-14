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


def _read_packs(root):
    packs = {}
    for path in sorted((root / "Sources/Resources/Localization").glob("*.json")):
        if not re.fullmatch(r"[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*", path.stem):
            raise ValueError(f"Invalid language identifier: {path.stem}")
        packs[path.stem] = json.loads(path.read_text(), object_pairs_hook=unique_keys)
    if "en" not in packs:
        raise ValueError("Sources/Resources/Localization/en.json is required as the fallback language")
    return packs


def _has_text(value):
    return isinstance(value, str) and bool(value.strip())


def _validate_pack(language, pack, english_strings=None):
    if not isinstance(pack, dict) or pack.keys() - {"name", "strings", "guide", "changelog"}:
        raise ValueError(f"{language}: expected name, strings, guide and changelog fields")
    if not _has_text(pack.get("name")):
        raise ValueError(f"{language}: a native language name is required")
    strings = pack.get("strings")
    if not isinstance(strings, dict) or not all(map(_has_text, strings.values())):
        raise ValueError(f"{language}: strings must contain nonempty text")
    if english_strings is not None:
        _validate_translations(language, strings, english_strings)
    _validate_guide(language, pack.get("guide"))
    _validate_changelog(language, pack.get("changelog", []))


def _validate_translations(language, strings, english):
    for key, value in strings.items():
        if key not in english:
            raise ValueError(f"{language}: unknown text key {key}")
        if set(re.findall(r"\{\d+\}", value)) != set(re.findall(r"\{\d+\}", english[key])):
            raise ValueError(f"{language}: parameters differ for {key}")


def _validate_guide(language, guide):
    if guide is None:
        return
    if (not isinstance(guide, dict) or not isinstance(guide.get("source"), str)
            or not isinstance(guide.get("chapters"), list) or not guide["chapters"]):
        raise ValueError(f"{language}: guide needs a source and chapters")
    for chapter in guide["chapters"]:
        if not isinstance(chapter, dict) or not all(_has_text(chapter.get(key)) for key in ("title", "markdown")):
            raise ValueError(f"{language}: empty guide chapter")


def _validate_version(language, release, index, versions):
    version, date = release["version"], release["date"]
    if version is not None and (not isinstance(version, str) or not re.fullmatch(r"\d+\.\d+\.\d+", version)):
        raise ValueError(f"{language}: invalid changelog version {version}")
    if version in versions or (version is None and (index != 0 or date is not None)):
        raise ValueError(f"{language}: duplicate or misplaced current-build changelog")
    if version is not None:
        if not isinstance(date, str):
            raise ValueError(f"{language}: a released version needs a date")
        datetime.date.fromisoformat(date)


def _validate_changelog(language, entries):
    if not isinstance(entries, list):
        raise ValueError(f"{language}: changelog must be an array")
    versions = set()
    for index, release in enumerate(entries):
        if not isinstance(release, dict) or not {"version", "date", "changes"} <= release.keys():
            raise ValueError(f"{language}: each release needs version, date and changes")
        _validate_version(language, release, index, versions)
        changes = release["changes"]
        if not isinstance(changes, list) or not changes or not all(map(_has_text, changes)):
            raise ValueError(f"{language}: changelog needs completed changes")
        versions.add(release["version"])


def load_packs(root=ROOT):
    """Load and validate the editable catalogs; partial new languages use English."""
    packs = _read_packs(root)
    base = packs["en"]
    _validate_pack("en", base)
    if not base.get("guide") or not base.get("changelog") or not base["strings"].get("app.name"):
        raise ValueError("English must supply the app name, guide and changelog fallbacks")
    dates = {entry["version"]: entry["date"] for entry in base["changelog"]}
    for language, pack in packs.items():
        if language == "en":
            continue
        _validate_pack(language, pack, base["strings"])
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
