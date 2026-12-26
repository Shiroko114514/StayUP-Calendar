"""Install and validate the App Store provisioning profile for CI signing."""
import base64
from datetime import datetime, timezone
import os
from pathlib import Path
import plistlib
import subprocess
import uuid

BUNDLE_ID = "com.stayup.schedule"


def validate_profile(info, team, requested_name="", now=None):
    """Return the profile identity, rejecting mismatched/expired/non-store profiles."""
    name = info.get("Name")
    if not isinstance(name, str) or not name.strip():
        raise ValueError("Provisioning profile has no name")
    if requested_name and name != requested_name:
        raise ValueError("IOS_APPSTORE_PROFILE_NAME does not match the provisioning profile")
    if team not in info.get("TeamIdentifier", []):
        raise ValueError("IOS_TEAM_ID does not match the provisioning profile")
    entitlements = info.get("Entitlements", {})
    app_id = entitlements.get("application-identifier", "")
    if app_id.partition(".")[2] != BUNDLE_ID:
        raise ValueError("Provisioning profile does not match the app bundle identifier")
    if (entitlements.get("get-task-allow") is True or info.get("ProvisionedDevices")
            or info.get("ProvisionsAllDevices")):
        raise ValueError("An App Store distribution provisioning profile is required")
    expiration = info.get("ExpirationDate")
    if not isinstance(expiration, datetime):
        raise ValueError("Provisioning profile has no expiration date")
    if expiration.tzinfo is None:
        expiration = expiration.replace(tzinfo=timezone.utc)
    if expiration <= (now or datetime.now(timezone.utc)):
        raise ValueError("Provisioning profile has expired")
    try:
        profile_id = str(uuid.UUID(info["UUID"])).upper()
    except (KeyError, ValueError, AttributeError, TypeError):
        raise ValueError("Provisioning profile has an invalid UUID") from None
    return name, profile_id


def main():
    profile = os.environ.get("PROFILE_BASE64", "")
    team = os.environ.get("TEAM_ID", "").strip()
    requested_name = os.environ.get("PROFILE_NAME", "").strip()
    if not profile.strip():
        raise SystemExit("Missing secret IOS_APPSTORE_PROFILE_BASE64")
    if not team:
        raise SystemExit("Missing secret IOS_TEAM_ID")
    temp = Path(os.environ["RUNNER_TEMP"])
    profile_path = temp / "appstore.mobileprovision"
    os.umask(0o077)
    try:
        profile_path.write_bytes(base64.b64decode("".join(profile.split()), validate=True))
    except ValueError:
        raise SystemExit("Invalid IOS_APPSTORE_PROFILE_BASE64") from None
    try:
        info = plistlib.loads(subprocess.check_output(
            ["security", "cms", "-D", "-i", str(profile_path)]))
        name, profile_id = validate_profile(info, team, requested_name)
    except (ValueError, plistlib.InvalidFileException, subprocess.CalledProcessError) as error:
        raise SystemExit(f"Invalid iOS provisioning profile: {error}") from None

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
            "signingCertificate": "Apple Distribution",
            "provisioningProfiles": {BUNDLE_ID: name},
        }, file)

    # Use the installed distribution profile for the archive as well as export.
    # This changes only the ephemeral checkout on the macOS release runner.
    subprocess.run(
        ["ruby", str(Path(__file__).with_name("configure_ios_archive.rb")), "ios/Runner.xcodeproj"],
        env={**os.environ, "STAYUP_SIGNING_TEAM": team, "STAYUP_PROFILE_UUID": profile_id},
        check=True,
    )
    print("App Store provisioning profile validated and archive signing configured.")


if __name__ == "__main__":
    main()
