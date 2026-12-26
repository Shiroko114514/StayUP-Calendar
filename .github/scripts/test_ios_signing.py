from datetime import datetime, timezone
import unittest

from ios_signing import BUNDLE_ID, validate_profile


class ProfileTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime(2026, 12, 25, tzinfo=timezone.utc)
        self.info = {
            "Name": "App Store Profile",
            "UUID": "12345678-1234-5678-abcd-123456789abc",
            "TeamIdentifier": ["TEAM123456"],
            "Entitlements": {
                "application-identifier": f"TEAM123456.{BUNDLE_ID}",
                "get-task-allow": False,
            },
            "ExpirationDate": datetime(2027, 1, 1),
        }

    def validate(self, name=""):
        return validate_profile(self.info, "TEAM123456", name, self.now)

    def test_name_is_optional_and_extracted(self):
        self.assertEqual(self.validate(), (
            "App Store Profile", "12345678-1234-5678-ABCD-123456789ABC"))
        self.assertEqual(self.validate("App Store Profile"), self.validate())

    def test_mismatched_name_and_team(self):
        with self.assertRaisesRegex(ValueError, "PROFILE_NAME"):
            self.validate("Wrong profile")
        with self.assertRaisesRegex(ValueError, "TEAM_ID"):
            validate_profile(self.info, "OTHERTEAM", now=self.now)

    def test_wrong_app(self):
        self.info["Entitlements"]["application-identifier"] = "TEAM123456.com.other.app"
        with self.assertRaisesRegex(ValueError, "bundle identifier"):
            self.validate()

    def test_expired(self):
        self.info["ExpirationDate"] = datetime(2026, 12, 24)
        with self.assertRaisesRegex(ValueError, "expired"):
            self.validate()

    def test_not_app_store(self):
        self.info["ProvisionedDevices"] = ["device"]
        with self.assertRaisesRegex(ValueError, "App Store distribution"):
            self.validate()


if __name__ == "__main__":
    unittest.main()
