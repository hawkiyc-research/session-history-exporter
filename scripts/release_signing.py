#!/usr/bin/env python3
"""Sign release builds with one fixed self-signed certificate.

Usage:   scripts/release_signing.py init         create the certificate (once per project)
         scripts/release_signing.py sign <app>   sign a release build with it
         scripts/release_signing.py test <app>…  sign with one throwaway certificate

macOS and Homebrew recognize an update by its signing identity. An ad hoc signature
changes with every build, so each update looks like a different app and has to be
allowed again. Builds signed with the same certificate keep the same identity.

What is stored where:
  packaging/ReleaseSigner.sha256   public fingerprint of the certificate (in Git)
  KEY_FILE below                   the encrypted private key (never in Git)
  login keychain                   the password of that key file

Losing the key file or its password means a new identity, and every user has to allow
the app once more. Keep a backup of both.
"""
import hashlib
import os
from pathlib import Path
import plistlib
import re
import secrets
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE_ID = "local.sessionhistory.exporter"
FINGERPRINT_FILE = ROOT / "packaging/ReleaseSigner.sha256"
# Not named after the app, so that tools which remove an app's leftovers do not match it.
KEY_FOLDER = Path.home() / "Library/Application Support/Release Signing Keys"
KEY_FILE = KEY_FOLDER / "session-history-exporter.p12"
KEY_NOTE = KEY_FOLDER / "DO NOT DELETE.txt"
SIGNER_SOURCE = ROOT / "scripts/release_signer.m"
SIGNER = ROOT / ".build/release-signer/release_signer"
OPENSSL = "/usr/bin/openssl"
VALID_DAYS = 7300  # 20 years


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*args, data=None, pass_fds=()):
    result = subprocess.run([str(a) for a in args], input=data, stdout=subprocess.PIPE,
                            pass_fds=pass_fds, timeout=120)
    require(result.returncode == 0, f"{Path(args[0]).name} failed")
    return result.stdout


def build_signer():
    # The keychain asks again when a different build of the helper reads the password,
    # so only rebuild it when its source changed.
    if SIGNER.exists() and SIGNER.stat().st_mtime >= SIGNER_SOURCE.stat().st_mtime:
        return
    SIGNER.parent.mkdir(parents=True, exist_ok=True)
    run("/usr/bin/xcrun", "clang", "-fobjc-arc", "-Wall", "-Werror", "-mmacosx-version-min=15.0",
        SIGNER_SOURCE, "-framework", "Foundation", "-framework", "Security", "-o", SIGNER)


def create_identity(name, days):
    """Return (fingerprint, password, encrypted PKCS#12). Nothing unencrypted touches the disk."""
    key = run(OPENSSL, "genrsa", "3072")
    pem = run(OPENSSL, "req", "-x509", "-new", "-key", "/dev/stdin", "-sha256",
              "-days", days, "-subj", f"/CN={name}",
              "-addext", "basicConstraints=critical,CA:FALSE",
              "-addext", "keyUsage=critical,digitalSignature",
              "-addext", "extendedKeyUsage=critical,codeSigning", data=key)
    certificate = run(OPENSSL, "x509", "-outform", "der", data=pem)
    password = secrets.token_hex(32).encode("ascii")
    # Pass the password through a pipe so it never shows up in the process list.
    reader, writer = os.pipe()
    try:
        with os.fdopen(writer, "wb") as pipe:
            pipe.write(password + b"\n")
        # The macOS importer needs these older PKCS#12 algorithms. The random 256-bit
        # password is what protects the file.
        pkcs12 = run(OPENSSL, "pkcs12", "-export", "-name", name, "-passout", f"fd:{reader}",
                     "-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES", "-macalg", "sha256",
                     data=key + pem, pass_fds=(reader,))
    finally:
        os.close(reader)
    return hashlib.sha256(certificate).hexdigest(), password, pkcs12


def write_new(path, content):
    """Create a file that only this user can read. Never replace an existing one."""
    with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as file:
        file.write(content)


def initialize():
    require("CI" not in os.environ, "Create the certificate on the maintainer's Mac, not in CI.")
    for path in (KEY_FILE, FINGERPRINT_FILE):
        require(not os.path.lexists(path), f"{path} already exists. Replacing the certificate would "
                                           "make every user allow the app again.")
    KEY_FOLDER.mkdir(mode=0o700, parents=True, exist_ok=True)
    fingerprint, password, pkcs12 = create_identity("Session History Exporter Release Signing", VALID_DAYS)
    # Password first: if saving it fails, no unusable key file is left behind.
    run(SIGNER, "store", fingerprint, data=password + pkcs12)
    write_new(KEY_FILE, pkcs12)
    if not KEY_NOTE.exists():
        write_new(KEY_NOTE, (
            "這個資料夾存放發布 app 用的簽章私鑰，請勿刪除。\n"
            "遺失後無法重建，所有使用者更新時都要重新允許一次。\n\n"
            "This folder holds the private keys that sign app releases. Do not delete it.\n"
            "A lost key cannot be recreated, and every user would have to allow the app again.\n"
        ).encode())
    FINGERPRINT_FILE.write_text(fingerprint + "\n")
    print(f"==> Private key: {KEY_FILE}")
    print("==> Its password: login keychain, “Session History Exporter release signing”")
    print(f"==> Public fingerprint, commit this file: {FINGERPRINT_FILE.relative_to(ROOT)}")
    print("Back up the key file and its password now, in two different places.")


def certificate_fingerprint(app):
    with tempfile.TemporaryDirectory() as folder:
        prefix = f"{folder}/certificate"
        subprocess.run(["/usr/bin/codesign", "--display", f"--extract-certificates={prefix}", str(app)],
                       check=True, stderr=subprocess.DEVNULL, timeout=30)
        certificate = Path(prefix + "0")
        return hashlib.sha256(certificate.read_bytes()).hexdigest() if certificate.exists() else None


def bundle_id(app):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]


def verify(app, fingerprint):
    identifier = bundle_id(app)
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", f'-R=identifier "{identifier}"', app)
    require(certificate_fingerprint(app) == fingerprint, f"{app} is not signed with the expected certificate")
    print(f"==> Signed {app} ({identifier}, certificate {fingerprint[:16]}…)")


def sign(app):
    require(FINGERPRINT_FILE.is_file() and KEY_FILE.is_file(),
            f"The release certificate is missing ({KEY_FILE}).\n"
            "First release of the project: run scripts/release_signing.py init.\n"
            "Otherwise restore the key file from your backup. Do not create a new one.")
    require(bundle_id(app) == BUNDLE_ID, f"Expected the app {BUNDLE_ID}")
    fingerprint = FINGERPRINT_FILE.read_text().strip()
    require(re.fullmatch("[0-9a-f]{64}", fingerprint), f"Invalid fingerprint in {FINGERPRINT_FILE}")
    run(SIGNER, "sign", fingerprint, app, BUNDLE_ID, data=KEY_FILE.read_bytes())
    verify(app, fingerprint)


def sign_for_test(apps):
    fingerprint, password, pkcs12 = create_identity("Throwaway Test Signing", 2)
    for app in apps:
        run(SIGNER, "test", fingerprint, app, bundle_id(app), data=password + pkcs12)
        verify(app, fingerprint)


def main():
    command, paths = (sys.argv[1] if len(sys.argv) > 1 else ""), [Path(p).absolute() for p in sys.argv[2:]]
    valid = {"init": len(paths) == 0, "sign": len(paths) == 1, "test": len(paths) > 0}
    if not valid.get(command):
        print(__doc__.strip(), file=sys.stderr)
        raise SystemExit(0 if command in ("-h", "--help") else 2)
    build_signer()
    if command == "init":
        initialize()
    elif command == "sign":
        sign(paths[0])
    else:
        sign_for_test(paths)


if __name__ == "__main__":
    os.umask(0o077)
    main()
