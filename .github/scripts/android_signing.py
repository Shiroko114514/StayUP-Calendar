"""Prepare the existing Gradle signing config without logging credentials."""
import argparse
import base64
import os
from pathlib import Path
import subprocess


def property_value(value):
    # Java Properties.load(InputStream) expects ISO-8859-1 plus Unicode escapes.
    result = []
    for char in value:
        if char in "\\ :=#!":
            result.append("\\" + char)
        elif char in "\n\r\t\f" or not 32 <= ord(char) <= 126:
            encoded = char.encode("utf-16-be")
            result.extend("\\u" + encoded[i:i + 2].hex() for i in range(0, len(encoded), 2))
        else:
            result.append(char)
    return "".join(result)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--required", action="store_true")
    args = parser.parse_args()
    names = ("ANDROID_KEYSTORE_BASE64", "ANDROID_STORE_PASSWORD", "ANDROID_KEY_ALIAS")
    values = [os.environ.get(name, "") for name in names]
    if not any(values) and not args.required:
        print("No signing secrets configured; using Android debug signing.")
        return
    if not all(values):
        raise SystemExit("Android signing secrets are incomplete")
    data, password, alias = values
    os.umask(0o077)
    keystore = Path("android/upload-keystore.jks")
    try:
        keystore.write_bytes(base64.b64decode("".join(data.split()), validate=True))
    except ValueError:
        raise SystemExit("Invalid Android keystore Base64") from None
    # Listing certificates alone cannot tell whether the private key is usable.
    result = subprocess.run(
        ["keytool", "-certreq", "-file", os.devnull, "-keystore", str(keystore),
         "-storepass:env", "ANDROID_STORE_PASSWORD", "-alias", alias,
         "-keypass:env", "ANDROID_STORE_PASSWORD"],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    if result.returncode:
        raise SystemExit("Cannot sign with the Android key. Check the keystore, alias and store password.")
    properties = {
        "storePassword": password,
        "keyPassword": password,
        "keyAlias": alias,
        "storeFile": "../upload-keystore.jks",
    }
    Path("android/key.properties").write_text(
        "".join(f"{key}={property_value(value)}\n" for key, value in properties.items()),
        encoding="ascii",
    )


if __name__ == "__main__":
    main()
