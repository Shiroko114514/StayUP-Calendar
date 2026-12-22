"""Ensure the exported IPA has the intended iOS version and bundle identifier."""
import plistlib
import sys
from zipfile import ZipFile

filename, version, build_number = sys.argv[1:]
with ZipFile(filename) as ipa:
    candidates = [name for name in ipa.namelist()
                  if name.startswith("Payload/") and name.endswith(".app/Info.plist")
                  and name.count("/") == 2]
    if len(candidates) != 1:
        raise SystemExit("Expected exactly one main app Info.plist in IPA")
    info = plistlib.loads(ipa.read(candidates[0]))
    expected = {"CFBundleIdentifier": "com.stayup.schedule",
                "CFBundleShortVersionString": version,
                "CFBundleVersion": build_number}
    for key, value in expected.items():
        if info.get(key) != value:
            raise SystemExit(f"IPA {key} does not match the expected value {value}")
