#!/bin/sh
# Installs Hypermathica: curl -fsSL https://tobilehman.com/hypermathica/install.sh | sh
# macOS (Apple silicon): ~/Applications/Hypermathica.app
# Linux (x86_64, arm64): ~/.local/share/hypermathica, with a command and a menu entry
# HM_VERSION picks a release, for example v0.1.0. HM_FROM is a folder or address to install from.
set -eu

say() { printf '%s\n' "$*" >&2; }
fail() { say "hypermathica: $*"; exit 1; }

case $(uname -s)-$(uname -m) in
  Darwin-arm64) name=hypermathica-macos-arm64.aar ;;
  Darwin-*) fail "there is no build for Macs with an Intel processor" ;;
  Linux-x86_64) name=hypermathica-linux-x86_64.tar.zst ;;
  Linux-aarch64 | Linux-arm64) name=hypermathica-linux-arm64.tar.zst ;;
  *) fail "there is no build for $(uname -s) $(uname -m)" ;;
esac
repo=https://github.com/tlehman/hypermathica/releases
if [ -n "${HM_FROM:-}" ]; then from=$HM_FROM
elif [ -n "${HM_VERSION:-}" ]; then from=$repo/download/$HM_VERSION
else from=$repo/latest/download; fi
case $from in /*) from=file://$from ;; esac

command -v curl >/dev/null || fail "curl is needed"
if [ "$(uname -s)" = Linux ]; then
  command -v zstd >/dev/null || fail "zstd is needed (Debian, Ubuntu: apt install zstd; Fedora: dnf install zstd)"
  sum="sha256sum"
else sum="shasum -a 256"; fi

if [ "$(uname -s)" = Darwin ]; then dest=$HOME/Applications need=11; else dest=$HOME/.local/share need=6; fi
mkdir -p "$dest"
free=$(df -Pk "$dest" | awk 'NR == 2 { print int($4 / 1048576) }')
[ "$free" -ge "$need" ] || fail "$need GB of free space are needed in $dest, and there are $free"

tmp=$(mktemp -d "$dest/.hypermathica.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM

curl -fsSL -o "$tmp/sums" "$from/SHA256SUMS-$name" || fail "no release found at $from"
# GitHub takes files up to 2 GB, so a release comes in parts
while read -r hash part; do
  case $part in "$name".part[0-9]) ;; *) fail "the list of files is not as expected" ;; esac
  say "downloading $part"
  curl -fL --progress-bar --retry 5 -C - -o "$tmp/$part" "$from/$part" || fail "the download failed"
  printf '%s  %s\n' "$hash" "$tmp/$part" | $sum -c - >/dev/null || fail "$part is damaged"
done < "$tmp/sums"

say "unpacking"
mkdir "$tmp/new"
if [ "$(uname -s)" = Darwin ]; then
  cat "$tmp/$name".part? | aa extract -d "$tmp/new"
  [ -d "$tmp/new/Hypermathica.app" ] || fail "the archive is not as expected"
  codesign --verify "$tmp/new/Hypermathica.app" || fail "the app is damaged"
  rm -rf "$dest/Hypermathica.app"
  mv "$tmp/new/Hypermathica.app" "$dest/"
  say "Installed $dest/Hypermathica.app"
  say "The first start takes about half a minute, because macOS checks all of the app."
  say "To remove it, move it to the Trash."
else
  cat "$tmp/$name".part? | zstd -dc | tar -xf - -C "$tmp/new"
  [ -x "$tmp/new/hypermathica/hypermathica" ] || fail "the archive is not as expected"
  rm -rf "$dest/hypermathica"
  mv "$tmp/new/hypermathica" "$dest/"
  mkdir -p "$HOME/.local/bin" "$dest/applications"
  ln -sf "$dest/hypermathica/hypermathica" "$HOME/.local/bin/hypermathica"
  cat > "$dest/applications/hypermathica.desktop" <<D
[Desktop Entry]
Type=Application
Name=Hypermathica
Comment=Like Mathematica but for Lean with AI
Exec="$dest/hypermathica/hypermathica"
Icon=$dest/hypermathica/icon.png
Categories=Education;Science;Math;
D
  say "Installed. Start it from the menu, or with ~/.local/bin/hypermathica"
  if ldd "$dest/hypermathica/hypermathica" 2>/dev/null | grep -q 'not found'; then
    say "It needs WebKitGTK 4.1 (Debian, Ubuntu: apt install libwebkit2gtk-4.1-0; Fedora: dnf install webkit2gtk4.1)"
  fi
  say "To remove it: rm -r $dest/hypermathica $dest/applications/hypermathica.desktop ~/.local/bin/hypermathica"
fi
