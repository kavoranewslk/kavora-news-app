#!/usr/bin/env python3
"""Markdown release notes for GitHub from assets/changelog.json.  usage: release_notes.py <version>"""
import json, os, sys
v = sys.argv[1]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
n = json.load(open(os.path.join(root, "assets", "changelog.json"), encoding="utf-8")).get(v, {})
D = f"https://github.com/kavoranewslk/kavora-news-app/releases/download/v{v}/"
out = [f"## Kavora News {v}", ""]
if n.get("si"):
    out += ["### අලුත් දේ", *[f"- {x}" for x in n["si"]], ""]
if n.get("en"):
    out += ["### What's new", *[f"- {x}" for x in n["en"]], ""]
out += [
    "### Downloads · බාගන්න",
    "",
    "| Platform | File |",
    "|---|---|",
    f"| 📱 Android 7+ | [Kavora-News-Android.apk]({D}Kavora-News-Android.apk) |",
    f"| 🪟 Windows 10/11 (64-bit) | [Kavora-News-Windows-Setup.exe]({D}Kavora-News-Windows-Setup.exe) · [portable .zip]({D}Kavora-News-Windows-Portable.zip) |",
    f"| 🐧 Ubuntu / Debian / Mint | [amd64 .deb]({D}Kavora-News-Linux-amd64.deb) · [arm64 .deb]({D}Kavora-News-Linux-arm64.deb) |",
    f"| 🐧 Fedora / RHEL / openSUSE | [x86_64 .rpm]({D}Kavora-News-Linux-x86_64.rpm) · [aarch64 .rpm]({D}Kavora-News-Linux-aarch64.rpm) |",
    f"| 🐧 Any Linux | [x86_64 AppImage]({D}Kavora-News-Linux-x86_64.AppImage) · [aarch64 AppImage]({D}Kavora-News-Linux-aarch64.AppImage) |",
    "",
    "**Linux — one command (adds the signed repo, updates come with system updates):**",
    "```sh",
    "curl -fsSL https://kavoranewslk.github.io/kavora-news-app/install.sh | sudo sh",
    "```",
    "",
    "SHA-256 checksums: `SHA256SUMS.txt`. The app updates itself — you'll see an update prompt with the changes.",
]
print("\n".join(out))
