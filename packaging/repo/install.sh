#!/bin/sh
# Kavora News — one-command install for Linux (Debian/Ubuntu/Mint, Fedora/RHEL, openSUSE).
#   curl -fsSL https://kavoranewslk.github.io/kavora-news-app/install.sh | sudo sh
# Adds the signed Kavora News repository and installs the app; updates then arrive
# with your normal system updates.
set -eu
BASE="https://kavoranewslk.github.io/kavora-news-app"
NAME="kavora-news"

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root:  curl -fsSL $BASE/install.sh | sudo sh" >&2; exit 1
fi

fetch() { # url dest
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"; else wget -qO "$2" "$1"; fi
}

say() { printf '\033[1;31m▸\033[0m %s\n' "$*"; }

if command -v apt-get >/dev/null 2>&1; then
  ARCH="$(dpkg --print-architecture)"
  case "$ARCH" in amd64|arm64) ;; *) echo "Unsupported architecture: $ARCH" >&2; exit 1 ;; esac
  say "Adding the Kavora News APT repository ($ARCH)"
  apt-get install -y -q ca-certificates gnupg >/dev/null 2>&1 || true
  install -d -m 0755 /usr/share/keyrings
  TMP="$(mktemp)"; fetch "$BASE/kavora-news.asc" "$TMP"
  gpg --dearmor < "$TMP" > /usr/share/keyrings/$NAME.gpg; rm -f "$TMP"
  chmod 644 /usr/share/keyrings/$NAME.gpg
  echo "deb [arch=$ARCH signed-by=/usr/share/keyrings/$NAME.gpg] $BASE/apt stable main" > /etc/apt/sources.list.d/$NAME.list
  say "Installing Kavora News"
  apt-get update -q -o Dir::Etc::sourcelist="sources.list.d/$NAME.list" -o Dir::Etc::sourceparts="-" -o APT::Get::List-Cleanup="0"
  apt-get install -y $NAME
elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
  say "Adding the Kavora News RPM repository"
  rpm --import "$BASE/kavora-news.asc"
  fetch "$BASE/kavora-news.repo" /etc/yum.repos.d/$NAME.repo
  say "Installing Kavora News"
  if command -v dnf >/dev/null 2>&1; then dnf install -y --refresh $NAME; else yum install -y $NAME; fi
elif command -v zypper >/dev/null 2>&1; then
  say "Adding the Kavora News repository (zypper)"
  rpm --import "$BASE/kavora-news.asc"
  zypper --non-interactive addrepo --refresh --check "$BASE/kavora-news.repo" >/dev/null 2>&1 || true
  say "Installing Kavora News"
  zypper --non-interactive --gpg-auto-import-keys install $NAME
else
  echo "No apt, dnf or zypper found. Download the AppImage instead: https://kavoranewslk.github.io/app.html" >&2
  exit 1
fi
say "Done! Open “Kavora News” from your applications menu."
