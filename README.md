# Joystick AI for Omarchy

Run your [Omarchy](https://omarchy.org) desktop, and the coding agents on it, from a game controller.

- **Mouse and keyboard.** The left stick moves the pointer, the right stick scrolls, R1 and R2 click.
- **Layers.** Hold L1, L2 or another button you choose, and the other buttons change what they do.
- **Command palette.** Press PS, pick a prompt or slash command with the d-pad, and it is typed into the focused
  window: a terminal running Claude Code, for example.
- **Shortcuts you change by asking.** A local MCP server lets Claude Code read and change the buttons: "make L2 + circle
  close the window".
- **GameSir G8+ rear buttons.** L4 and R4 take their own shortcuts, although the controller reports them as L1 + □ and
  L1 + △. They act when the recorded press ends, about a third to half a second after you press them.
- **Game mode.** The controller is left to the game while one has the focus.
- **Shortcuts editor** with a drawing of the controller, and the **battery** in the bar.

> **Status: early release, not in the plugin marketplace yet.** The bar follows your language (English and Portuguese); the editor
> and the MCP server are still in Portuguese only.

## Controllers

| Controller | USB ID |
|---|---|
| DualSense, DualSense Edge | 054c:0ce6, 054c:0df2 |
| DualShock 4, and pads that emulate it, such as the GameSir G8+ in PlayStation mode | 054c:05c4, 054c:09cc |
| Switch Pro Controller, and pads that emulate it | 057e:2009 |

Xbox and generic controllers are not supported yet.

## Requirements

- Omarchy 4 on x86_64 or aarch64.
- `webkit2gtk-4.1`, for the editor window. `setup.sh` installs it if it is missing.
- `wtype` and `python-gobject`, which Omarchy already ships.
- Write access to `/dev/uinput`, to create the virtual mouse and keyboard. `setup.sh` grants it with `sudo`.

## Install

The plugin is the bar icon and the palette; the part that reads the controller is an app that `setup.sh` installs.

```bash
omarchy plugin add https://github.com/iago-leal/omarchy-joystick-ai.git --enable
bash ~/.config/omarchy/plugins/iagoleal.joystick-ai/setup.sh
```

`setup.sh` lists what it will do and asks before doing it:

1. Downloads the app binary of the release named in [`release.txt`](release.txt) and checks its SHA-256 against that
   file. The binaries are built by [a GitHub workflow](.github/workflows/release.yml) from the source in [`app/`](app).
2. Installs `joystick-ai` and `joystick-ai-editor` in `~/.local/bin`, the editor pages in
   `~/.local/share/joystick-ai`, a launcher entry, and the user service `joystick-ai.service`, which it starts.
3. If needed, with `sudo`, creates `/etc/udev/rules.d/70-joystick-ai.rules` and `/etc/modules-load.d/joystick-ai.conf`.
4. If you use Claude Code, offers to register the MCP server.

To compile the app yourself instead of downloading it, with podman or docker:

```bash
bash ~/.config/omarchy/plugins/iagoleal.joystick-ai/setup.sh --build
```

After `omarchy plugin update iagoleal.joystick-ai`, run `setup.sh` again to update the app, and
`omarchy restart shell` to load the new bar icon.

## Use

- **Left click** on the bar icon opens the shortcuts editor; **right click** turns the app off and on.
- Shortcuts live in `~/.config/joystick-ai/config.json`. Changes apply at once, whether they come from the editor, the
  MCP server or your own text editor.

## Games

While a game has the focus, the app stops moving the mouse and typing, and the bar icon shows a pause sign. It comes
back when you leave the game. Recognized as games: Steam games and Big Picture, gamescope, common emulators, Moonlight,
Omarchy's Game Vibes, windows that declare themselves games, and any other full-screen program, except browsers, that
is reading a controller.

For the rest, such as games in a browser tab, **hold PS for a second and a half** to turn game mode on or off.

## What it can access

- It reads the supported controllers in `/dev/input`, without taking them over, so games always see the buttons too.
- To recognize a game, it asks Hyprland which window has the focus, and checks whether a full-screen program has a
  controller open. Nothing is stored.
- The udev rule lets your logged-in session create virtual input devices. Any program you run in that session gets the
  same ability, not just this one.
- The app itself makes no network connections. `setup.sh` downloads the app, and the Swift image with `--build`.
- It runs `hyprctl` to move windows, toggle the console and set up its own virtual devices. It does not edit your
  Hyprland configuration.

## Remove

```bash
bash ~/.config/omarchy/plugins/iagoleal.joystick-ai/uninstall.sh
omarchy plugin remove iagoleal.joystick-ai
```

`uninstall.sh` removes the app, the service, the launcher entry and the editor pages. It asks before removing the
`/dev/uinput` permission, the MCP registration and your shortcuts, which stay by default. The `webkit2gtk-4.1` package
and the build cache in `~/.cache/omarchy-joystick-ai` are kept.

## Development

```bash
app/build.sh test                  # tests, in the pinned Swift container
app/build.sh release ./joystick-ai # release binary
```

To release the app: push a tag `app-vX.Y.Z`, wait for the workflow, and copy the tag and the sums into `release.txt`.

## License

[MIT](LICENSE)
