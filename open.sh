#!/bin/bash
# Opens the shortcuts editor. Before the app is installed, opens setup.sh in a terminal, where it asks before acting.
EDITOR_BIN="$HOME/.local/bin/joystick-ai-editor"
[[ -x $EDITOR_BIN && -x $HOME/.local/bin/joystick-ai ]] && exec "$EDITOR_BIN"
exec xdg-terminal-exec bash "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/setup.sh"
