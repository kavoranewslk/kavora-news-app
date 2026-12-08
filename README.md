<p align="center">
  <img src="assets/brand/logo-light.png" alt="Kavora News" height="64">
</p>

<h3 align="center">Kavora News — Sri Lanka's trusted news</h3>
<p align="center">Native app for <b>Android</b>, <b>Windows</b> and <b>Linux</b> · Sinhala & English · built with Flutter</p>

<p align="center">
  <a href="https://kavoranewslk.github.io/app.html"><b>Download</b></a> ·
  <a href="https://github.com/kavoranewslk/kavora-news-app/releases/latest">Latest release</a> ·
  <a href="https://kavoranewslk.github.io/kavora-news-app/">Linux repository</a> ·
  <a href="https://kavoranewslk.github.io">Website</a>
</p>

---

## Install

| Platform | How |
|---|---|
| **Android** 7.0+ | [`Kavora-News-Android.apk`](https://github.com/kavoranewslk/kavora-news-app/releases/latest/download/Kavora-News-Android.apk) |
| **Windows** 10/11 x64 | [`Kavora-News-Windows-Setup.exe`](https://github.com/kavoranewslk/kavora-news-app/releases/latest/download/Kavora-News-Windows-Setup.exe) · [portable zip](https://github.com/kavoranewslk/kavora-news-app/releases/latest/download/Kavora-News-Windows-Portable.zip) |
| **Linux** x64 / arm64 | one command (adds the signed APT/DNF repo, updates with your system):<br>`curl -fsSL https://kavoranewslk.github.io/kavora-news-app/install.sh \| sudo sh` |
| | or download `.deb` / `.rpm` / `.AppImage` from the [latest release](https://github.com/kavoranewslk/kavora-news-app/releases/latest) |

### Linux repository (manual)

**Debian / Ubuntu**
```sh
curl -fsSL https://kavoranewslk.github.io/kavora-news-app/kavora-news.gpg | sudo tee /usr/share/keyrings/kavora-news.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/kavora-news.gpg] https://kavoranewslk.github.io/kavora-news-app/apt stable main" | sudo tee /etc/apt/sources.list.d/kavora-news.list
sudo apt update && sudo apt install kavora-news
```

**Fedora / RHEL / openSUSE**
```sh
sudo curl -fsSL -o /etc/yum.repos.d/kavora-news.repo https://kavoranewslk.github.io/kavora-news-app/kavora-news.repo
sudo dnf install kavora-news        # openSUSE: sudo zypper ar /etc/yum.repos.d/kavora-news.repo && sudo zypper in kavora-news
```

Signing key fingerprint: `66AF 7C46 99FE C589 0BDE  E7B5 F217 E131 F18C 8AC6`

## Features

- Home with top-story carousel, breaking-news ticker and **Lanka today** (weather, USD rate)
- Categories, search, related stories, comments, in-app YouTube videos
- Save for offline reading, reading history, adjustable text size, light/dark theme
- Breaking-news notifications (Android FCM-free polling + Windows toasts + Linux desktop notifications)
- Android home-screen widget, App Links (`/news/…`) and `kavoranews://` deep links
- **Updater**: popup with release notes, one-tap download + install, SHA-256 verified,
  and **forced updates** via `min_version` in `update.json`

## How updates work

`update.json` (published to GitHub Pages and attached to every release):

```json
{ "version": "2.0.0", "min_version": "2.0.0", "notes": { "si": "…", "en": "…" },
  "assets": { "android": { "url": "…", "sha256": "…", "size": 0 }, "windows-x64": {}, "linux-x64-deb": {} } }
```

- `version` > installed → update popup with changelog.
- installed < `min_version` → blocking “update required” screen.
- Set `min_version` for a release in `assets/changelog.json` → `"x.y.z": { "min_version": "…" }`.
- v1 (Tauri) apps migrate automatically through the legacy minisign-signed `latest.json`.

## Releasing

1. Bump `version:` in `pubspec.yaml` (e.g. `2.1.0+2010000`).
2. Add the `"2.1.0"` entry (`si` / `en` lists) to `assets/changelog.json`.
3. `git tag v2.1.0 && git push origin v2.1.0`

GitHub Actions builds and signs everything (APK + AAB, NSIS installer + portable zip + store MSIX,
deb/rpm/AppImage for x64 and arm64), creates the release, rebuilds the signed APT/RPM repository and
publishes `update.json` to Pages.

Store-ready artifacts: `Kavora-News-Android.aab` (Play) and the `store-msix` workflow artifact (Microsoft Store —
set `msix_config.publisher` to your Partner Center identity first).

### Required secrets

`ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`TAURI_SIGNING_PRIVATE_KEY` (+ `_PASSWORD`, minisign key for legacy v1 updates), `REPO_GPG_PRIVATE_KEY`.

## Development

```sh
flutter pub get
flutter run -d linux        # or windows / an Android device
flutter test
```

Layout: `lib/src` (data, state, updater, native bridges), `lib/src/ui` (screens), `android/` (widget, notifications, installer),
`linux/` + `windows/` (single-instance runners), `packaging/` (installers, desktop files, repo), `scripts/` (release tooling).

© Kavora News · Made in Sri Lanka 🇱🇰
