#!/usr/bin/env bash
# Builds the signed APT + RPM repositories into <site-dir> from the release packages.
#   usage: build_repo.sh <dist-dir> <site-dir>      (GPG key must be in the keyring)
set -euo pipefail
DIST="$(realpath "$1")"; SITE="$(realpath -m "$2")"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY="$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')"
[ -n "$KEY" ] || { echo "no GPG key"; exit 1; }
mkdir -p "$SITE"

# ---------------- APT ----------------
A="$SITE/apt"; rm -rf "$A"; mkdir -p "$A/pool/main/k/kavora-news"
cp "$DIST"/Kavora-News-Linux-*.deb "$A/pool/main/k/kavora-news/"
for f in "$A"/pool/main/k/kavora-news/*.deb; do
  v=$(dpkg-deb -f "$f" Version); ar=$(dpkg-deb -f "$f" Architecture)
  mv "$f" "$A/pool/main/k/kavora-news/kavora-news_${v}_${ar}.deb"
done
cd "$A"
for ar in amd64 arm64; do
  d="dists/stable/main/binary-$ar"; mkdir -p "$d"
  apt-ftparchive --arch "$ar" packages pool > "$d/Packages"
  gzip -9kf "$d/Packages"; xz -9kf "$d/Packages"
done
apt-ftparchive \
  -o APT::FTPArchive::Release::Origin="Kavora News" \
  -o APT::FTPArchive::Release::Label="Kavora News" \
  -o APT::FTPArchive::Release::Suite="stable" \
  -o APT::FTPArchive::Release::Codename="stable" \
  -o APT::FTPArchive::Release::Architectures="amd64 arm64" \
  -o APT::FTPArchive::Release::Components="main" \
  -o APT::FTPArchive::Release::Description="Kavora News app" \
  release dists/stable > dists/stable/Release
gpg --batch --yes -u "$KEY" --clearsign -o dists/stable/InRelease dists/stable/Release
gpg --batch --yes -u "$KEY" -abs -o dists/stable/Release.gpg dists/stable/Release
cd - >/dev/null

# ---------------- RPM ----------------
R="$SITE/rpm"; rm -rf "$R"
cat > "$HOME/.rpmmacros" <<MAC
%_signature gpg
%_gpg_name $KEY
%__gpg /usr/bin/gpg
MAC
for ar in x86_64 aarch64; do
  f="$DIST/Kavora-News-Linux-$ar.rpm"; [ -f "$f" ] || continue
  mkdir -p "$R/$ar"
  v=$(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$f" 2>/dev/null)
  cp "$f" "$R/$ar/kavora-news-$v.$ar.rpm"
  rpmsign --addsign "$R/$ar/kavora-news-$v.$ar.rpm"
  createrepo_c --general-compress-type=gz "$R/$ar" >/dev/null
  gpg --batch --yes -u "$KEY" --detach-sign --armor -o "$R/$ar/repodata/repomd.xml.asc" "$R/$ar/repodata/repomd.xml"
done

# ---------------- key, installer, .repo ----------------
cp "$ROOT/packaging/repo/kavora-news.asc" "$ROOT/packaging/repo/install.sh" "$ROOT/packaging/repo/kavora-news.repo" "$SITE/"
gpg --dearmor < "$ROOT/packaging/repo/kavora-news.asc" > "$SITE/kavora-news.gpg"
echo "repo built in $SITE"
