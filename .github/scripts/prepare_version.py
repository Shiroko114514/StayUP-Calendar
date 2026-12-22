"""Reserve a monotonically increasing build number for CI distribution."""
import argparse
import os
from pathlib import Path
import re
import subprocess

SEMVER = r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)"
VERSION_LINE = re.compile(rf"^version:[ \t]*({SEMVER})\+([1-9][0-9]*)[ \t]*$", re.M)
MAX_BUILD = 2_100_000_000


def next_version(current, current_build, mode, requested_version="", requested_build=""):
    if mode == "release":
        if requested_version:
            version = requested_version.removeprefix("v")
            if not re.fullmatch(SEMVER, version):
                raise ValueError("Release version must be X.Y.Z (optionally prefixed by v)")
        else:
            major, minor, patch = map(int, current.split("."))
            version = f"{major}.{minor}.{patch + 1}"
    elif mode == "nightly" and not requested_version:
        version = current
    else:
        raise ValueError("Invalid distribution mode or version input")

    if requested_build:
        if not re.fullmatch(r"[1-9][0-9]*", requested_build):
            raise ValueError("Build number must be a positive integer without leading zeros")
        build = int(requested_build)
    else:
        build = current_build + 1
    if not current_build < build <= MAX_BUILD:
        raise ValueError(f"Build number must be greater than {current_build} and at most {MAX_BUILD}")
    return version, build


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["release", "nightly"], required=True)
    args = parser.parse_args()
    pubspec = Path("pubspec.yaml")
    content = pubspec.read_text()
    matches = list(VERSION_LINE.finditer(content))
    if len(matches) != 1:
        raise ValueError("Expected exactly one pubspec version: X.Y.Z+N")
    match = matches[0]
    version, build = next_version(
        match[1], int(match[2]), args.mode,
        os.environ.get("REQUESTED_VERSION", ""), os.environ.get("REQUESTED_BUILD", ""),
    )
    if args.mode == "release" and tuple(map(int, version.split("."))) < tuple(map(int, match[1].split("."))):
        print(f"::warning::Manually selected version {version} is lower than the reserved pubspec version {match[1]}. Verify it is a valid upgrade from the last published version.")
    tag = f"v{version}"
    if args.mode == "release":
        existing = subprocess.run(
            ["git", "tag", "--list", tag], check=True, capture_output=True, text=True
        ).stdout.strip()
        if existing:
            raise ValueError(f"Tag {tag} already exists; published versions cannot be overwritten")
    pubspec.write_text(content[:match.start()] + f"version: {version}+{build}" + content[match.end():])
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"version={version}\nbuild_number={build}\ntag={tag}", file=output)


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        raise SystemExit(str(error)) from None
