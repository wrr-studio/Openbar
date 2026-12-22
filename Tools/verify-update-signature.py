#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

"""Checks an update's signature against the public key the app ships with.

  verify-update-signature.py mac <file> <file.sig>
      Ed25519 over the whole file (Tools/sign-update.swift), checked against
      UpdateSignature.publicKeyBase64.
  verify-update-signature.py tauri <file> <file.sig>
      A minisign signature (`tauri signer sign`), checked against
      plugins.updater.pubkey in windows/src-tauri/tauri.conf.json.

The release workflow runs it on every file it signs, so a release whose
updates the installed apps would refuse never goes out. Needs `cryptography`.
"""

import base64
import hashlib
import json
import os
import re
import sys
from pathlib import Path

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

ROOT = Path(__file__).resolve().parent.parent
MAC_KEY_SOURCE = ROOT / "Sources/Openbar/Services/Update/UpdateSignature.swift"
TAURI_CONF = ROOT / "windows/src-tauri/tauri.conf.json"


def fail(message: str) -> None:
    print(f"✗ {message}", file=sys.stderr)
    sys.exit(1)


def verify(public_key: bytes, signature: bytes, message: bytes, what: str) -> None:
    try:
        key = Ed25519PublicKey.from_public_bytes(public_key)
    except ValueError:
        fail("the app's update key is not an Ed25519 public key")
    try:
        key.verify(signature, message)
    except InvalidSignature:
        fail(f"{what}: the signature does not match the app's update key")


def mac(path: Path, sig: Path) -> None:
    # OPENBAR_MAC_PUBLIC_KEY / OPENBAR_TAURI_PUBKEY stand in for the app's keys
    # in this script's tests.
    encoded = os.environ.get("OPENBAR_MAC_PUBLIC_KEY")
    if not encoded:
        match = re.search(r'publicKeyBase64 = "([^"]+)"', MAC_KEY_SOURCE.read_text())
        if not match:
            fail(f"no publicKeyBase64 in {MAC_KEY_SOURCE}")
        encoded = match.group(1)
    try:
        signature = base64.b64decode(sig.read_text().strip(), validate=True)
    except ValueError:  # UnicodeDecodeError is one too
        fail(f"{sig.name} is not a base64 signature")
    if len(signature) != 64:
        fail(f"{sig.name} is not an Ed25519 signature")
    verify(b64(encoded, "the Mac update key"), signature, path.read_bytes(), path.name)


def b64(encoded: str, what: str) -> bytes:
    try:
        return base64.b64decode(encoded, validate=True)
    except ValueError:
        fail(f"{what} is not base64")
    return b""


def minisign_lines(encoded: str, what: str) -> list[str]:
    try:
        return base64.b64decode(encoded, validate=True).decode().splitlines()
    except ValueError:
        fail(f"{what} is not base64 minisign text")
    return []


def tauri(path: Path, sig: Path) -> None:
    pubkey = (os.environ.get("OPENBAR_TAURI_PUBKEY")
              or json.loads(TAURI_CONF.read_text())["plugins"]["updater"]["pubkey"])
    pub_lines = minisign_lines(pubkey, "the pubkey")
    if len(pub_lines) < 2:
        fail("the updater pubkey is not minisign text")
    pub = b64(pub_lines[1], "the updater pubkey")
    if len(pub) != 42 or pub[:2] != b"Ed":
        fail("the updater pubkey is not a minisign Ed25519 key")
    key_id, public_key = pub[2:10], pub[10:]

    try:
        text = sig.read_text().strip()
    except UnicodeDecodeError:
        fail(f"{sig.name} is not a minisign signature")
    lines = minisign_lines(text, sig.name)
    if len(lines) < 4 or not lines[2].startswith("trusted comment: "):
        fail(f"{sig.name} is not a minisign signature")
    blob = b64(lines[1], sig.name)
    if len(blob) != 74:
        fail(f"{sig.name} has a signature of the wrong length")
    algorithm, sig_key_id, signature = blob[:2], blob[2:10], blob[10:]
    if sig_key_id != key_id:
        fail(f"{sig.name} was made with key {sig_key_id[::-1].hex().upper()}, "
             f"the app trusts {key_id[::-1].hex().upper()}")
    data = path.read_bytes()
    if algorithm == b"ED":  # prehashed, what Tauri writes
        data = hashlib.blake2b(data, digest_size=64).digest()
    elif algorithm != b"Ed":
        fail(f"{sig.name}: unknown minisign algorithm {algorithm!r}")
    verify(public_key, signature, data, path.name)
    # The trusted comment is signed too: the signature plus the comment.
    comment = lines[2].removeprefix("trusted comment: ").encode()
    verify(public_key, b64(lines[3], sig.name), signature + comment, f"{sig.name}'s trusted comment")


def main() -> None:
    if len(sys.argv) != 4 or sys.argv[1] not in ("mac", "tauri"):
        print(__doc__.strip(), file=sys.stderr)
        sys.exit(2)
    kind, path, sig = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
    for file in (path, sig):
        if not file.is_file():
            fail(f"{file} is missing")
    (mac if kind == "mac" else tauri)(path, sig)
    print(f"✓ {path.name}: the signature matches the app's update key")


if __name__ == "__main__":
    main()
