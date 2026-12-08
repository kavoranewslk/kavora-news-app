#!/usr/bin/env python3
"""Writes update.json (Flutter updater) and latest.json (legacy v1.x Tauri updater).

usage: make_manifests.py <dist-dir> <version>
(min_version comes from assets/changelog.json → "<version>".min_version, default 2.0.0)
Reads release notes from assets/changelog.json and Tauri signatures from <file>.sig.
"""
import datetime, hashlib, json, os, sys

dist, version = sys.argv[1], sys.argv[2]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = "kavoranewslk/kavora-news-app"
DL = f"https://github.com/{REPO}/releases/download/v{version}/"

def info(name):
    p = os.path.join(dist, name)
    if not os.path.exists(p):
        return None
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return {"url": DL + name, "sha256": h.hexdigest(), "size": os.path.getsize(p)}

ASSETS = {
    "android": "Kavora-News-Android.apk",
    "windows-x64": "Kavora-News-Windows-Setup.exe",
    "linux-x64-appimage": "Kavora-News-Linux-x86_64.AppImage",
    "linux-x64-deb": "Kavora-News-Linux-amd64.deb",
    "linux-x64-rpm": "Kavora-News-Linux-x86_64.rpm",
    "linux-arm64-appimage": "Kavora-News-Linux-aarch64.AppImage",
    "linux-arm64-deb": "Kavora-News-Linux-arm64.deb",
    "linux-arm64-rpm": "Kavora-News-Linux-aarch64.rpm",
}

notes = json.load(open(os.path.join(root, "assets", "changelog.json"), encoding="utf-8")).get(version, {})
min_version = notes.get("min_version", "2.0.0")
now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)

update = {
    "version": version,
    "min_version": min_version,
    "date": now.isoformat().replace("+00:00", "Z"),
    "notes": {"si": notes.get("si", []), "en": notes.get("en", [])},
    "assets": {k: v for k, v in ((k, info(n)) for k, n in ASSETS.items()) if v},
    "page": "https://kavoranewslk.github.io/app.html",
}
missing = [k for k in ASSETS if k not in update["assets"]]
if missing:
    print("WARNING: missing assets:", ", ".join(missing), file=sys.stderr)
json.dump(update, open(os.path.join(dist, "update.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)

# ---- legacy Tauri updater (v1.0/v1.1 users) → migrates them to the new app ----
LEGACY = {
    "windows-x86_64": "Kavora-News-Windows-Setup.exe",
    "windows-x86_64-nsis": "Kavora-News-Windows-Setup.exe",
    "windows-x86_64-msi": "Kavora-News-Windows-Setup.exe",
    "linux-x86_64": "Kavora-News-Linux-x86_64.AppImage",
    "linux-x86_64-appimage": "Kavora-News-Linux-x86_64.AppImage",
    "linux-x86_64-deb": "Kavora-News-Linux-amd64.deb",
    "linux-x86_64-rpm": "Kavora-News-Linux-x86_64.rpm",
    "linux-aarch64": "Kavora-News-Linux-aarch64.AppImage",
    "linux-aarch64-appimage": "Kavora-News-Linux-aarch64.AppImage",
    "linux-aarch64-deb": "Kavora-News-Linux-arm64.deb",
    "linux-aarch64-rpm": "Kavora-News-Linux-aarch64.rpm",
}
platforms = {}
for key, name in LEGACY.items():
    sig = os.path.join(dist, name + ".sig")
    if os.path.exists(sig) and os.path.exists(os.path.join(dist, name)):
        platforms[key] = {"signature": open(sig).read().strip(), "url": DL + name}
latest = {
    "version": version,
    "notes": "\n".join(notes.get("en", [])) or f"Kavora News {version}",
    "pub_date": now.isoformat().replace("+00:00", "Z"),
    "platforms": platforms,
}
json.dump(latest, open(os.path.join(dist, "latest.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)
print(f"update.json: {len(update['assets'])} assets · latest.json: {len(platforms)} platforms")
