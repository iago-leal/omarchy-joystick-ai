#!/bin/bash
# Removes what setup.sh installed. Your shortcuts in ~/.config/joystick-ai stay unless you say otherwise.
# Afterwards, remove the plugin itself with: omarchy plugin remove iagoleal.joystick-ai
set -euo pipefail
BIN="$HOME/.local/bin"
DATA="$HOME/.local/share/joystick-ai"
CONFIG="$HOME/.config/joystick-ai"
UDEV_RULE=/etc/udev/rules.d/70-joystick-ai.rules
MODULES=/etc/modules-load.d/joystick-ai.conf
ask() { local reply; read -rp "$1 [y/N] " reply </dev/tty && [[ $reply == [yYsS]* ]]; }

ask "Stop Joystick AI and remove the app?" || { echo "Nothing was changed."; exit 0; }
systemctl --user disable --now joystick-ai.service 2>/dev/null || true
rm -f -- "$HOME/.local/share/systemd/user/joystick-ai.service" "$HOME/.local/share/applications/joystick-ai.desktop" \
  "$BIN/joystick-ai" "$BIN/joystick-ai-editor"
rm -f -- "$DATA"/editor/{index.html,editor.css,editor.js,figure-theme.css} "$DATA"/editor/figure/{index.html,figure.css,figure.js}
for folder in "$DATA/editor/figure" "$DATA/editor" "$DATA"; do
  if [[ -d $folder ]]; then rmdir --ignore-fail-on-non-empty -- "$folder"; fi
done
systemctl --user daemon-reload

if command -v claude >/dev/null && claude mcp get joystick-ai >/dev/null 2>&1; then
  if ask "Remove the joystick-ai MCP server from Claude Code?"; then claude mcp remove --scope user joystick-ai; fi
fi
if [[ -e $UDEV_RULE || -e $MODULES ]] && ask "Remove the /dev/uinput permission (sudo)? Say no if another app relies on it."; then
  sudo rm -f -- "$UDEV_RULE" "$MODULES"
  sudo udevadm control --reload
  echo "The permission ends at the next restart."
fi
if [[ -d $CONFIG ]] && ask "Delete your shortcuts too? ($CONFIG/config.json)"; then
  rm -f -- "$CONFIG/config.json"
  rmdir --ignore-fail-on-non-empty -- "$CONFIG"
fi
echo "Done. Remove the plugin with: omarchy plugin remove iagoleal.joystick-ai"
