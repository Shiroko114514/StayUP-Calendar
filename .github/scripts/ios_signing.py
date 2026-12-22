"""Install the App Store provisioning profile and write export options."""
import base64
import os
from pathlib import Path
import plistlib
import subprocess
import uuid


def main():
    profile, team, name = (os.environ.get(key, "") for key in
                           ("PROFILE_BASE64", "TEAM_ID", "PROFILE_NAME"))
    if not all((profile, team, name)):
        raise SystemExit("iOS provisioning secrets are incomplete")
    temp = Path(os.environ["RUNNER_TEMP"])
    profile_path = temp / "appstore.mobileprovision"
    os.umask(0o077)
    try:
        profile_path.write_bytes(base64.b64decode("".join(profile.split()), validate=True))
    except ValueError:
        raise SystemExit("Invalid provisioning profile Base64") from None
    info = plistlib.loads(subprocess.check_output(["security", "cms", "-D", "-i", str(profile_path)]))
    if info.get("Name") != name or team not in info.get("TeamIdentifier", []):
        raise SystemExit("Provisioning profile does not match the configured name and team")
    profile_id = str(uuid.UUID(info["UUID"])).upper()
    for relative in ("Library/MobileDevice/Provisioning Profiles",
                     "Library/Developer/Xcode/UserData/Provisioning Profiles"):
        folder = Path.home() / relative
        folder.mkdir(parents=True, exist_ok=True)
        (folder / f"{profile_id}.mobileprovision").write_bytes(profile_path.read_bytes())
    with (temp / "ExportOptions.plist").open("wb") as file:
        plistlib.dump({
            "method": "app-store-connect",
            "signingStyle": "manual",
            "teamID": team,
            "provisioningProfiles": {"com.stayup.schedule": name},
        }, file)


if __name__ == "__main__":
    main()
