#!/bin/bash
# Installs the Joystick AI app that this plugin talks to. Shows what it will do and asks first.
#   setup.sh                  downloads the release pinned in release.txt and checks its SHA-256
#   setup.sh --build          compiles app/ on this machine instead (needs podman or docker)
#   setup.sh --binary FILE    uses a file already downloaded; the SHA-256 must still match release.txt
set -euo pipefail

ROOT="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
RELEASES="https://github.com/iago-leal/omarchy-joystick-ai/releases/download"
BIN="$HOME/.local/bin"
DATA="$HOME/.local/share/joystick-ai"
APPS="$HOME/.local/share/applications"
UNITS="$HOME/.local/share/systemd/user"
UDEV_RULE=/etc/udev/rules.d/70-joystick-ai.rules
MODULES=/etc/modules-load.d/joystick-ai.conf

fail() { echo "setup: $*" >&2; exit 1; }
ask() { local reply; read -rp "$1 [y/N] " reply </dev/tty && [[ $reply == [yYsS]* ]]; }

mode=download file=""
case "${1:-}" in
  "") ;;
  --build) mode=build ;;
  --binary) mode="file"; file="${2:-}"; [[ -f $file ]] || fail "--binary needs a file" ;;
  *) fail "unknown option: $1" ;;
esac
(( EUID != 0 )) || fail "run it as your user, not as root; it asks for sudo only where needed"

arch="$(uname -m)"
[[ $arch == x86_64 || $arch == aarch64 ]] || fail "no build for $arch"
asset="joystick-ai-$arch"
tag="$(awk '$1 == "tag" { print $2 }' "$ROOT/release.txt")"
sum="$(awk -v name="$asset" '$2 == name { print $1 }' "$ROOT/release.txt")"
if [[ $mode != build ]]; then
  [[ $tag =~ ^app-v[0-9.]+$ && $sum =~ ^[0-9a-f]{64}$ ]] || fail "release.txt has no release for $arch; try --build"
fi

needs_package=false; needs_uinput=false
pacman -Q webkit2gtk-4.1 >/dev/null 2>&1 || needs_package=true
[[ -w /dev/uinput ]] || needs_uinput=true

echo "Joystick AI setup"
echo
case $mode in
  download) echo "  - download $asset ($tag) and check its SHA-256" ;;
  build) echo "  - compile the app from $ROOT/app in a container (the first time downloads the Swift image)" ;;
  file) echo "  - use $file, after checking its SHA-256" ;;
esac
echo "  - install joystick-ai and joystick-ai-editor in $BIN"
echo "  - install the editor pages in $DATA and a launcher entry in $APPS"
echo "  - install and start the user service joystick-ai.service"
if $needs_package; then echo "  - install the package webkit2gtk-4.1, which draws the editor window"; fi
if $needs_uinput; then
  echo "  - with sudo: create $UDEV_RULE and $MODULES,"
  echo "    so that your logged-in session, and any program you run in it, can create a virtual mouse and keyboard"
fi
echo
ask "Continue?" || { echo "Nothing was changed."; exit 0; }

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
case $mode in
  build) "$ROOT/app/build.sh" release "$work/joystick-ai" ;;
  download)
    curl --fail --location --proto '=https' --proto-redir '=https' --max-time 600 --max-filesize 200000000 \
      --output "$work/joystick-ai" -- "$RELEASES/$tag/$asset" || fail "download failed; nothing was installed" ;;
  file) cp -- "$file" "$work/joystick-ai" ;;
esac
if [[ $mode != build ]]; then
  echo "$sum  $work/joystick-ai" | sha256sum --check --quiet - || fail "the SHA-256 does not match; nothing was installed"
fi

if $needs_package; then omarchy pkg add webkit2gtk-4.1; fi

if $needs_uinput; then
  # The contents are written here, not copied from the plugin folder, which any program of yours can change.
  sudo tee "$UDEV_RULE" >/dev/null <<'RULE'
# Joystick AI: lets the user of the local session create its virtual mouse and keyboard.
KERNEL=="uinput", SUBSYSTEM=="misc", OPTIONS+="static_node=uinput", TAG+="uaccess"
RULE
  echo uinput | sudo tee "$MODULES" >/dev/null
  sudo modprobe uinput
  sudo udevadm control --reload
  sudo udevadm trigger --action=add /sys/devices/virtual/misc/uinput
  sudo udevadm settle
  [[ -w /dev/uinput ]] || echo "setup: /dev/uinput is still closed; log out and in again" >&2
fi

install -d "$BIN" "$DATA/editor/figure" "$APPS" "$UNITS"
install -m755 "$work/joystick-ai" "$BIN/joystick-ai"
install -m755 "$ROOT/app/resources/joystick-ai-editor" "$BIN/joystick-ai-editor"
install -m644 "$ROOT"/app/resources/editor/* "$DATA/editor/"
install -m644 "$ROOT"/app/resources/figure/* "$DATA/editor/figure/"
desktop="$(<"$ROOT/app/resources/joystick-ai.desktop")"
printf '%s\n' "${desktop//@EDITOR@/$BIN/joystick-ai-editor}" > "$APPS/joystick-ai.desktop"
install -m644 "$ROOT/app/resources/joystick-ai.service" "$UNITS/joystick-ai.service"
systemctl --user daemon-reload
systemctl --user enable joystick-ai.service
systemctl --user restart joystick-ai.service

if command -v claude >/dev/null && ! claude mcp get joystick-ai >/dev/null 2>&1; then
  echo
  echo "Claude Code can change the controller shortcuts when you ask it to, through a local MCP server."
  if ask "Add it to Claude Code for your user?"; then
    claude mcp add --scope user joystick-ai -- "$BIN/joystick-ai" mcp
  fi
fi
echo
echo "Done. Connect a controller; the icon in the bar shows its battery and opens the shortcuts editor."
