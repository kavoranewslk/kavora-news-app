#!/usr/bin/env bash
# Builds .deb, .rpm and .AppImage from a `flutter build linux --release` bundle.
#   usage: build-packages.sh <x64|arm64> <version> <bundle-dir> <out-dir>
set -euo pipefail
ARCH="$1"; VERSION="$2"; BUNDLE="$(realpath "$3")"; OUT="$(realpath -m "$4")"
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
NAME=kavora-news
case "$ARCH" in
  x64)   DEB_ARCH=amd64; RPM_ARCH=x86_64;  AI_ARCH=x86_64 ;;
  arm64) DEB_ARCH=arm64; RPM_ARCH=aarch64; AI_ARCH=aarch64 ;;
  *) echo "bad arch $ARCH"; exit 1 ;;
esac
DATE="$(date -u +%Y-%m-%d)"
REPO_URL="https://kavoranewslk.github.io/kavora-news-app"
mkdir -p "$OUT"
WORK="$(mktemp -d)"

# ---------- common filesystem tree ----------
stage() { # $1 = root
  local R="$1"
  install -d "$R/opt/$NAME" "$R/usr/bin" "$R/usr/share/applications" "$R/usr/share/metainfo" "$R/usr/share/keyrings"
  cp -a "$BUNDLE/." "$R/opt/$NAME/"
  ln -sf "/opt/$NAME/$NAME" "$R/usr/bin/$NAME"
  install -m644 "$HERE/lk.kavoranews.app.desktop" "$R/usr/share/applications/"
  sed -e "s/@VERSION@/$VERSION/" -e "s/@DATE@/$DATE/" "$HERE/lk.kavoranews.app.metainfo.xml" > "$R/usr/share/metainfo/lk.kavoranews.app.metainfo.xml"
  for s in 16 24 32 48 64 128 256 512; do
    install -Dm644 "$ROOT/packaging/icons/$s.png" "$R/usr/share/icons/hicolor/${s}x${s}/apps/$NAME.png"
  done
  gpg --dearmor < "$ROOT/packaging/repo/kavora-news.asc" > "$R/usr/share/keyrings/$NAME.gpg"
  chmod 644 "$R/usr/share/keyrings/$NAME.gpg"
}

SIZE_KB=$(du -sk "$BUNDLE" | cut -f1)

# ---------- .deb ----------
D="$WORK/deb"; stage "$D"; install -d "$D/DEBIAN"
cat > "$D/DEBIAN/control" <<CTL
Package: $NAME
Version: $VERSION
Architecture: $DEB_ARCH
Maintainer: Kavora News <kavoranewslkofficial@gmail.com>
Installed-Size: $SIZE_KB
Depends: libgtk-3-0t64 | libgtk-3-0, libglib2.0-0t64 | libglib2.0-0, libsecret-1-0, libstdc++6, libc6 (>= 2.35)
Recommends: libnotify-bin
Section: web
Priority: optional
Homepage: https://kavoranewslk.github.io
Description: Kavora News — Sri Lanka's trusted news
 Latest news from Sri Lanka and the world in Sinhala and English,
 with breaking-news alerts, offline reading and Kavora News TV videos.
CTL
cat > "$D/DEBIAN/postinst" <<POST
#!/bin/sh
set -e
# Add the Kavora News APT repository so updates arrive with the system updates
# (like Chrome / VS Code). Skipped if the user already configured it.
if [ "\$1" = "configure" ] && [ ! -e /etc/apt/sources.list.d/$NAME.list ] && [ ! -e /etc/apt/sources.list.d/$NAME.sources ] && [ -d /etc/apt/sources.list.d ]; then
  echo "deb [arch=$DEB_ARCH signed-by=/usr/share/keyrings/$NAME.gpg] $REPO_URL/apt stable main" > /etc/apt/sources.list.d/$NAME.list || true
fi
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
exit 0
POST
cat > "$D/DEBIAN/postrm" <<POST
#!/bin/sh
set -e
if [ "\$1" = "purge" ]; then rm -f /etc/apt/sources.list.d/$NAME.list; fi
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true
exit 0
POST
chmod 755 "$D/DEBIAN/postinst" "$D/DEBIAN/postrm"
DEB="$OUT/Kavora-News-Linux-$DEB_ARCH.deb"
dpkg-deb --root-owner-group -Zxz --build "$D" "$DEB"
echo "built $DEB"

# ---------- .rpm ----------
R="$WORK/rpmroot"; stage "$R"
SPEC="$WORK/$NAME.spec"
cat > "$SPEC" <<SPEC
%define _build_id_links none
%define debug_package %{nil}
%define __strip /bin/true
%define _binary_payload w6.xzdio
Name:           $NAME
Version:        $VERSION
Release:        1
Summary:        Kavora News — Sri Lanka's trusted news
License:        Proprietary
URL:            https://kavoranewslk.github.io
BuildArch:      $RPM_ARCH
AutoReqProv:    no
Requires:       gtk3, glib2, libsecret, libstdc++
Obsoletes:      $NAME < 2.0.0

%description
Latest news from Sri Lanka and the world in Sinhala and English,
with breaking-news alerts, offline reading and Kavora News TV videos.

%install
cp -a $R/. %{buildroot}/

%post
# Add the Kavora News repository for automatic updates (dnf / zypper).
if [ -d /etc/yum.repos.d ] && [ ! -e /etc/yum.repos.d/$NAME.repo ]; then
cat > /etc/yum.repos.d/$NAME.repo <<'REPO'
[kavora-news]
name=Kavora News
baseurl=$REPO_URL/rpm/\$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=$REPO_URL/kavora-news.asc
REPO
fi
if [ -d /etc/zypp/repos.d ] && [ ! -e /etc/zypp/repos.d/$NAME.repo ]; then
cat > /etc/zypp/repos.d/$NAME.repo <<'REPO'
[kavora-news]
name=Kavora News
baseurl=$REPO_URL/rpm/\$basearch
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
repo_gpgcheck=1
gpgkey=$REPO_URL/kavora-news.asc
REPO
fi
rpm --import /usr/share/keyrings/$NAME.gpg >/dev/null 2>&1 || true
update-desktop-database -q /usr/share/applications >/dev/null 2>&1 || true
gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

%postun
if [ "\$1" = "0" ]; then rm -f /etc/yum.repos.d/$NAME.repo /etc/zypp/repos.d/$NAME.repo; fi
update-desktop-database -q /usr/share/applications >/dev/null 2>&1 || true

%files
/opt/$NAME
/usr/bin/$NAME
/usr/share/applications/lk.kavoranews.app.desktop
/usr/share/metainfo/lk.kavoranews.app.metainfo.xml
/usr/share/icons/hicolor/*/apps/$NAME.png
/usr/share/keyrings/$NAME.gpg
SPEC
rpmbuild -bb --target "$RPM_ARCH" --define "_topdir $WORK/rpmbuild" --define "_rpmdir $WORK/rpms" "$SPEC"
RPM="$OUT/Kavora-News-Linux-$RPM_ARCH.rpm"
cp "$(find "$WORK/rpms" -name '*.rpm' | head -1)" "$RPM"
echo "built $RPM"

# ---------- AppImage ----------
A="$WORK/AppDir"
install -d "$A/usr/lib/$NAME"
cp -a "$BUNDLE/." "$A/usr/lib/$NAME/"
install -m644 "$HERE/lk.kavoranews.app.desktop" "$A/lk.kavoranews.app.desktop"
sed -i "s|^Exec=.*|Exec=$NAME %u|" "$A/lk.kavoranews.app.desktop"
install -m644 "$ROOT/packaging/icons/256.png" "$A/$NAME.png"
ln -s "$NAME.png" "$A/.DirIcon"
install -Dm644 "$ROOT/packaging/icons/256.png" "$A/usr/share/icons/hicolor/256x256/apps/$NAME.png"
install -d "$A/usr/share/metainfo"
sed -e "s/@VERSION@/$VERSION/" -e "s/@DATE@/$DATE/" "$HERE/lk.kavoranews.app.metainfo.xml" > "$A/usr/share/metainfo/lk.kavoranews.app.appdata.xml"
cat > "$A/AppRun" <<'RUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/lib/kavora-news/kavora-news" "$@"
RUN
chmod 755 "$A/AppRun"
TOOL="$WORK/appimagetool"
curl -fsSL -o "$TOOL" "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$AI_ARCH.AppImage"
chmod +x "$TOOL"
AI="$OUT/Kavora-News-Linux-$AI_ARCH.AppImage"
ARCH="$AI_ARCH" APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" --no-appstream "$A" "$AI"
chmod +x "$AI"
echo "built $AI"
rm -rf "$WORK"
