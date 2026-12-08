<p align="center"><img src="src-tauri/icons/128x128@2x.png" width="128" alt="Kavora News"></p>

<h1 align="center">Kavora News Apps</h1>
<p align="center">📱 Android · 🪟 Windows · 🐧 Linux — built from <a href="https://kavoranewslk.github.io">kavoranewslk.github.io</a> with <a href="https://tauri.app">Tauri v2</a></p>

<p align="center">
  <a href="https://github.com/kavoranewslk/kavora-news-app/releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/kavoranewslk/kavora-news-app?label=Download&color=C8102E"></a>
  <a href="https://github.com/kavoranewslk/kavora-news-app/actions/workflows/build.yml"><img alt="Build" src="https://github.com/kavoranewslk/kavora-news-app/actions/workflows/build.yml/badge.svg"></a>
</p>

---

## ⬇️ Download

**👉 [Latest release](https://github.com/kavoranewslk/kavora-news-app/releases/latest)**

| Platform | File | How to install |
|---|---|---|
| Android 7+ | `…_android.apk` | Open the APK → allow *Install unknown apps* → Install |
| Windows 10/11 | `…_x64-setup.exe` | Run it. If SmartScreen appears: **More info → Run anyway** |
| Ubuntu / Debian / Mint | `…_amd64.deb` | `sudo apt install ./Kavora*.deb` |
| Fedora / RHEL | `…x86_64.rpm` | `sudo dnf install ./Kavora*.rpm` |
| Any Linux | `…AppImage` | `chmod +x Kavora*.AppImage && ./Kavora*.AppImage` |
| Raspberry Pi / ARM Linux | `…_arm64.deb` / `aarch64.AppImage` | same as above |

## ✨ What the app does

- Opens the live website, so new articles, videos and the language switch work right away. You never need an app update to get new content.
- Shows a branded splash screen and a Sinhala/English **offline screen**. After the first visit, the site's service worker also lets you read cached pages offline.
- Links to other sites (YouTube, Facebook, WhatsApp share, mailto, tel…) open in the **system browser or app**. Kavora pages stay inside the app.
- **Desktop:** remembers window size and position, allows only one running copy, and has the shortcuts F5 / Ctrl+R (reload) and Alt+← / Alt+→ (back/forward).
- **Auto-update:** the Windows and AppImage versions check GitHub Releases and offer the update. Updates are signed with the minisign key.
- **Android:** uses edge-to-edge navy system bars, handles the keyboard and notch insets, and ships an adaptive launcher icon.
- Small downloads (around 3–10 MB), because the app uses the system WebView (WebView2, WebKitGTK or Android WebView).

## 🚀 Make a new release

Pick **one** of these:

1. **GitHub website:** go to **Actions → Build apps → Run workflow**, type a version such as `1.0.1`, and press **Run**.
2. **Git tag:** `git tag v1.0.1 && git push origin v1.0.1`

The workflow then:

1. builds Windows, Linux (x64 + arm64) and Android in parallel;
2. signs them;
3. uploads them to a GitHub Release with `latest.json` for auto-update;
4. publishes the release.

Every normal push to `main` also builds all apps. You can download those test builds from the run's **Artifacts**, but they do not create a release.

## 🔐 Repository secrets (already configured)

| Secret | Purpose |
|---|---|
| `TAURI_SIGNING_PRIVATE_KEY` / `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` | Sign desktop auto-updates |
| `ANDROID_KEYSTORE_B64` / `ANDROID_KEYSTORE_PASSWORD` / `ANDROID_KEY_ALIAS` | Sign the APK/AAB (keep the keystore safe: Play Store updates need the same key forever) |

## 🛠 Develop locally

```bash
npm ci
npm run tauri dev              # desktop
npm run tauri android init     # once, needs the Android SDK + NDK
node scripts/android-setup.mjs
npm run tauri android dev      # phone or emulator
```

The files that matter:

| File | What it does |
|---|---|
| `app/index.html` | Splash and offline screen |
| `src-tauri/src/lib.rs` | Window, navigation rules, updater |
| `src-tauri/inject.js` | Link handling inside the site |
| `scripts/android-setup.mjs` | Android icons, insets and signing |
| `icons-src/` | Icon sources (`desktop.png`, `android.png`). Re-run `npx tauri icon` after changing them |

## 📦 Google Play (optional)

Upload `…_android-playstore.aab` to the Play Console. The Play Console account costs a one-time US$25. Choose *Use Google-generated key* (Play App Signing). Your upload key is the keystore in the secrets.

---
© 2026 Kavora News · MIT License
