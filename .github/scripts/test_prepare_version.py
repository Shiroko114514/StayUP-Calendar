import unittest
from prepare_version import MAX_BUILD, next_version


class VersionTests(unittest.TestCase):
    def test_release_patch(self):
        self.assertEqual(next_version("0.3.1", 126, "release"), ("0.3.2", 127))

    def test_nightly(self):
        self.assertEqual(next_version("0.3.1", 126, "nightly"), ("0.3.1", 127))

    def test_manual_and_retry(self):
        self.assertEqual(next_version("0.3.1", 126, "release", "v0.3.1", "128"), ("0.3.1", 128))
        self.assertEqual(next_version("0.3.1", 126, "release", "1.0.0", "130"), ("1.0.0", 130))

    def test_manual_correction_of_reserved_version(self):
        self.assertEqual(next_version("0.3.1", 126, "release", "0.2.3"), ("0.2.3", 127))
        self.assertEqual(next_version("0.2.3", 127, "release"), ("0.2.4", 128))

    def test_invalid_versions(self):
        for version in ("0.3.2-rc", "01.0.0", "1.0", "1.2.3\ninjection", "1.2.3; echo hi"):
            with self.subTest(version=version), self.assertRaises(ValueError):
                next_version("0.3.1", 126, "release", version)

    def test_invalid_builds(self):
        for number in ("0", "126", "125", "0127", "-1", "0.2.3", "127\nx", str(MAX_BUILD + 1)):
            with self.subTest(number=number), self.assertRaises(ValueError):
                next_version("0.3.1", 126, "nightly", requested_build=number)
        with self.assertRaises(ValueError):
            next_version("0.3.1", MAX_BUILD, "nightly")


if __name__ == "__main__":
    unittest.main()
