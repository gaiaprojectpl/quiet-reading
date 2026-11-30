#!/usr/bin/env python3
"""Copies the app keys from Secrets.env into ios/QuietReading/Secrets.plist (git-ignored), so the iOS app can use them.

Only keys that are safe in an app go here, and only when locked in their console (Google Books: iOS bundle ID
app.quietreading + Books API only). The Hardcover token never goes into the app.
Run after changing Secrets.env:  python3 tools/make_secrets.py
"""
import pathlib, plistlib
root = pathlib.Path(__file__).resolve().parent.parent
env = {}
for line in (root / "Secrets.env").read_text().splitlines():
    if "=" in line and not line.strip().startswith("#"):
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip().strip('"')
keys = {"GoogleBooksKey": env.get("GOOGLE_BOOKS_API_KEY", "")}
out = root / "ios/QuietReading/Secrets.plist"
out.write_bytes(plistlib.dumps({k: v for k, v in keys.items() if v}))
print("Wrote", out.relative_to(root), "with", ", ".join(k for k, v in keys.items() if v) or "no keys")
