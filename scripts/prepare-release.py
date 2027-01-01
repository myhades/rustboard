#!/usr/bin/env python3
"""Prepare Cargo versions and release notes from the checked-out commit."""
import argparse
from pathlib import Path
import re
import subprocess
import tomllib


VERSION = re.compile(r"((?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2})(?:-(beta|rc)\.([1-9][0-9]*))?")


def version_key(version):
    base, stage, number = VERSION.fullmatch(version).groups()
    return (*map(int, base.split(".")), ("beta", "rc", None).index(stage), int(number or 0))


def release_notes(previous, tag):
    subjects = subprocess.check_output(
        ["git", "log", "--reverse", "--no-merges", "--format=%s", f"{previous}..HEAD"],
        encoding="utf-8",
    ).splitlines()
    sections = {"New": [], "Fixes": [], "Maintenance": []}
    for subject in subjects:
        if re.fullmatch(r"Update release package manifests(?: \(#[0-9]+\))?", subject):
            continue
        if subject.startswith("chore(release): prepare v"):
            continue
        kind = re.split(r"[(:!]", subject, maxsplit=1)[0]
        section = {"feat": "New", "fix": "Fixes"}.get(kind, "Maintenance")
        sections[section].append(f"- {subject}")

    lines = []
    for heading, items in sections.items():
        if items:
            lines.extend([f"## {heading}", "", *items, ""])
    if not lines:
        raise SystemExit(f"No changes since {previous}")
    lines.append(f"**Full Changelog**: https://github.com/myhades/rustboard/compare/{previous}...{tag}")
    return "\n".join(lines) + "\n"


def prepare(tag, notes_path, notice, override, pushed):
    version = tag.removeprefix("v")
    if tag != f"v{version}" or not VERSION.fullmatch(version):
        raise SystemExit("Expected vX.Y.Z, vX.Y.Z-beta.N or vX.Y.Z-rc.N")
    tags = subprocess.check_output(["git", "tag", "--list", "v*"], text=True).splitlines()
    if pushed:
        commit = subprocess.check_output(["git", "rev-parse", f"{tag}^{{commit}}", "HEAD"], text=True).splitlines()
        if commit[0] != commit[1]:
            raise SystemExit("Pushed tag must point to HEAD")
    elif tag in tags:
        raise SystemExit(f"Tag {tag} already exists")
    versions = [t for t in tags if t != tag and VERSION.fullmatch(t[1:])]
    stable = [t for t in versions if "-" not in t]
    if not stable:
        raise SystemExit("No release tags found. Fetch the repository tags first.")
    latest = max(versions, key=lambda t: version_key(t[1:]))
    manifest = Path("Cargo.toml")
    lock = Path("Cargo.lock")
    package = tomllib.loads(manifest.read_text(encoding="utf-8"))["package"]
    current = package["version"]
    if pushed and current != version:
        raise SystemExit("Pushed tag must match the Cargo package version")
    if version_key(version) <= version_key(latest[1:]) or version_key(version) < version_key(current):
        raise SystemExit(f"Version must be newer than {latest} and at least {current}")
    old = f'name = "{package["name"]}"\nversion = "{current}"'
    new = f'name = "{package["name"]}"\nversion = "{version}"'
    files = {path: path.read_text(encoding="utf-8") for path in (manifest, lock)}
    for path, data in files.items():
        if data.count(old) != 1:
            raise SystemExit(f"Expected one {package['name']} {current} package in {path}")
    for path, data in files.items():
        path.write_text(data.replace(old, new), encoding="utf-8", newline="\n")
    if notes_path:
        notes = override
        if not override.strip():
            previous = max(stable, key=lambda t: version_key(t[1:]))
            notes = release_notes(previous, tag)
            if notice.strip():
                notes = notice.strip() + "\n\n" + notes
        notes_path.write_text(notes, encoding="utf-8", newline="\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("--notes", type=Path)
    parser.add_argument("--notice", default="")
    parser.add_argument("--override", default="")
    parser.add_argument("--pushed", action="store_true")
    args = parser.parse_args()
    prepare(args.tag, args.notes, args.notice, args.override, args.pushed)
