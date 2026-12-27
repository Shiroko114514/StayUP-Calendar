import base64
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


@unittest.skipUnless(shutil.which("keytool"), "JDK required")
class AndroidSigningTests(unittest.TestCase):
    def test_release_uses_store_password_and_checks_private_key(self):
        script = Path(__file__).resolve().with_name("android_signing.py")
        for kind, same_password in (("PKCS12", True), ("JKS", True), ("JKS", False)):
            with self.subTest(kind=kind, same_password=same_password), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                (root / "android").mkdir()
                env = dict(os.environ, ANDROID_KEY_ALIAS="fixture",
                           ANDROID_STORE_PASSWORD="test-store", ANDROID_KEY_PASSWORD="stale-key")
                subprocess.run([
                    "keytool", "-genkeypair", "-keystore", "test.ks", "-storetype", kind,
                    "-alias", "fixture", "-dname", "CN=Fixture", "-validity", "1",
                    "-keyalg", "RSA", "-storepass", "test-store",
                    "-keypass", "test-store" if same_password else "different-key",
                ], check=True, capture_output=True, cwd=root)
                env["ANDROID_KEYSTORE_BASE64"] = base64.b64encode((root / "test.ks").read_bytes()).decode()
                result = subprocess.run([sys.executable, str(script), "--required"],
                                        cwd=root, env=env, capture_output=True)
                properties = root / "android/key.properties"
                self.assertEqual(result.returncode == 0, same_password)
                self.assertEqual(properties.exists(), same_password)
                if same_password:
                    self.assertIn("keyPassword=test-store\n", properties.read_text())
                self.assertNotIn(b"test-store", result.stdout + result.stderr)
