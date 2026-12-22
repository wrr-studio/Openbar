# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

"""Tests for verify-update-signature.py, with throwaway keys in the app's formats.

  python3 -m unittest discover -s Tools -p "test_verify_update_signature.py"
"""

import base64
import hashlib
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

SCRIPT = Path(__file__).resolve().parent / "verify-update-signature.py"


def raw_public(key: Ed25519PrivateKey) -> bytes:
    return key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)


def minisign_pubkey(key: Ed25519PrivateKey, key_id: bytes) -> str:
    text = (f"untrusted comment: minisign public key: {key_id[::-1].hex().upper()}\n"
            + base64.b64encode(b"Ed" + key_id + raw_public(key)).decode() + "\n")
    return base64.b64encode(text.encode()).decode()


def minisign_sig(key: Ed25519PrivateKey, key_id: bytes, data: bytes, comment: str = "timestamp:1\tfile:a.exe",
                 prehash: bool = True) -> str:
    """What `tauri signer sign` writes into <file>.sig."""
    signed = hashlib.blake2b(data, digest_size=64).digest() if prehash else data
    signature = key.sign(signed)
    global_signature = key.sign(signature + comment.encode())
    text = ("untrusted comment: signature from tauri secret key\n"
            + base64.b64encode((b"ED" if prehash else b"Ed") + key_id + signature).decode() + "\n"
            + f"trusted comment: {comment}\n"
            + base64.b64encode(global_signature).decode() + "\n")
    return base64.b64encode(text.encode()).decode()


class VerifyUpdateSignatureTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.root = Path(self.dir.name)
        self.file = self.root / "update.bin"
        self.file.write_bytes(os.urandom(4096))
        self.sig = self.root / "update.bin.sig"
        self.key = Ed25519PrivateKey.generate()
        self.key_id = os.urandom(8)

    def run_script(self, kind: str, env: dict) -> subprocess.CompletedProcess:
        return subprocess.run([sys.executable, str(SCRIPT), kind, str(self.file), str(self.sig)],
                              env={**os.environ, **env}, capture_output=True, text=True)

    def mac_env(self, key=None) -> dict:
        return {"OPENBAR_MAC_PUBLIC_KEY": base64.b64encode(raw_public(key or self.key)).decode()}

    def tauri_env(self, key=None, key_id=None) -> dict:
        return {"OPENBAR_TAURI_PUBKEY": minisign_pubkey(key or self.key, key_id or self.key_id)}

    # Mac: Ed25519 over the whole file, base64 and a newline (Tools/sign-update.swift).

    def test_mac_signature_passes(self):
        self.sig.write_text(base64.b64encode(self.key.sign(self.file.read_bytes())).decode() + "\n")
        result = self.run_script("mac", self.mac_env())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_mac_changed_file_fails(self):
        self.sig.write_text(base64.b64encode(self.key.sign(self.file.read_bytes())).decode() + "\n")
        with self.file.open("ab") as out:
            out.write(b"x")
        result = self.run_script("mac", self.mac_env())
        self.assertEqual(result.returncode, 1)
        self.assertIn("does not match", result.stderr)

    def test_mac_other_key_fails(self):
        self.sig.write_text(base64.b64encode(self.key.sign(self.file.read_bytes())).decode())
        result = self.run_script("mac", self.mac_env(Ed25519PrivateKey.generate()))
        self.assertEqual(result.returncode, 1)

    def test_mac_garbage_signature_fails_cleanly(self):
        for text in ("not base64!", base64.b64encode(b"short").decode(), ""):
            self.sig.write_text(text)
            result = self.run_script("mac", self.mac_env())
            self.assertEqual(result.returncode, 1, text)
            self.assertNotIn("Traceback", result.stderr)

    # Windows: minisign, prehashed with BLAKE2b-512 (`tauri signer sign`).

    def test_tauri_signature_passes(self):
        self.sig.write_text(minisign_sig(self.key, self.key_id, self.file.read_bytes()))
        result = self.run_script("tauri", self.tauri_env())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_tauri_legacy_unhashed_signature_passes(self):
        self.sig.write_text(minisign_sig(self.key, self.key_id, self.file.read_bytes(), prehash=False))
        result = self.run_script("tauri", self.tauri_env())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_tauri_changed_file_fails(self):
        self.sig.write_text(minisign_sig(self.key, self.key_id, self.file.read_bytes()))
        self.file.write_bytes(b"something else")
        result = self.run_script("tauri", self.tauri_env())
        self.assertEqual(result.returncode, 1)
        self.assertIn("does not match", result.stderr)

    def test_tauri_other_key_id_fails(self):
        self.sig.write_text(minisign_sig(self.key, self.key_id, self.file.read_bytes()))
        result = self.run_script("tauri", self.tauri_env(key_id=os.urandom(8)))
        self.assertEqual(result.returncode, 1)
        self.assertIn("was made with key", result.stderr)

    def test_tauri_other_key_same_id_fails(self):
        self.sig.write_text(minisign_sig(self.key, self.key_id, self.file.read_bytes()))
        result = self.run_script("tauri", self.tauri_env(key=Ed25519PrivateKey.generate()))
        self.assertEqual(result.returncode, 1)

    def test_tauri_edited_trusted_comment_fails(self):
        text = base64.b64decode(minisign_sig(self.key, self.key_id, self.file.read_bytes())).decode()
        text = text.replace("file:a.exe", "file:b.exe")
        self.sig.write_text(base64.b64encode(text.encode()).decode())
        result = self.run_script("tauri", self.tauri_env())
        self.assertEqual(result.returncode, 1)
        self.assertIn("trusted comment", result.stderr)

    def test_tauri_garbage_signature_fails_cleanly(self):
        for text in ("not base64!", base64.b64encode(b"one line").decode(), ""):
            self.sig.write_text(text)
            result = self.run_script("tauri", self.tauri_env())
            self.assertEqual(result.returncode, 1, text)
            self.assertNotIn("Traceback", result.stderr)

    def test_binary_signature_and_bad_key_fail_cleanly(self):
        self.sig.write_bytes(b"\xff\xfe\x00garbage")
        for kind, env in (("mac", self.mac_env()), ("tauri", self.tauri_env())):
            result = self.run_script(kind, env)
            self.assertEqual(result.returncode, 1, kind)
            self.assertNotIn("Traceback", result.stderr)
        self.sig.write_text(base64.b64encode(self.key.sign(self.file.read_bytes())).decode())
        result = self.run_script("mac", {"OPENBAR_MAC_PUBLIC_KEY": base64.b64encode(b"short").decode()})
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("Traceback", result.stderr)

    def test_missing_files_and_usage(self):
        result = self.run_script("mac", self.mac_env())  # no .sig written
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing", result.stderr)
        usage = subprocess.run([sys.executable, str(SCRIPT), "linux", "a", "b"], capture_output=True, text=True)
        self.assertEqual(usage.returncode, 2)


if __name__ == "__main__":
    unittest.main()
