# Mission Control

A macOS-style overview for Omarchy. Swipe up with three fingers and every workspace on the current monitor appears along the top, with live window previews. The windows on the workspace you are on spread out below so you can pick one.

![Mission Control](preview.webp)

## Install

```sh
omarchy plugin add https://github.com/abhi152003/omarchy-mission-control.git --enable
```

Then bind the gestures. Add these lines to `~/.config/hypr/input.lua`:

```lua
hl.gesture({ fingers = 3, direction = "up", action = function() hl.dispatch(hl.dsp.global("abhip05.mission-control:toggle")) end })
hl.gesture({ fingers = 3, direction = "down", action = function() hl.dispatch(hl.dsp.global("abhip05.mission-control:close")) end })
```

Hyprland refuses a second gesture on the same fingers and direction. If your config already binds three fingers up or down, unset those first:

```lua
hl.gesture({ fingers = 3, direction = "up", action = "unset" })
hl.gesture({ fingers = 3, direction = "down", action = "unset" })
```

You can bind a key instead of, or as well as, the gesture:

```lua
hl.bind("SUPER + grave", hl.dsp.global("abhip05.mission-control:toggle"))
```

## Update

```sh
omarchy plugin update abhip05.mission-control
omarchy restart shell
```

Restart the shell to load the new version. Your existing gestures and shortcuts still work.

## Usage

| Action | Result |
|---|---|
| Three fingers up | Open or close Mission Control |
| Three fingers down, Escape, or click the background | Close |
| Click a window | Focus that window |
| Drag a window onto a workspace at the top | Move it there. Mission Control stays open |
| Drag a window onto `+` | Move it to a new workspace |
| Click a workspace at the top | Switch to that workspace |
| `1` to `9` | Switch to that workspace on the monitor shown, like Super + number |
| `+` | Open a new empty workspace. Dimmed when the monitor has all ten in use |

Mission Control shows the monitor that has focus. Dropping a window anywhere else, or pressing Escape while dragging, leaves it where it was. The view updates if a window opens, closes or moves while it is up.

## Dependencies

- `hyprctl` and `jq`, both part of Omarchy
- `magick` (ImageMagick), optional. When present, the wallpaper is scaled once to your screen size and cached in `~/.cache/abhip05-mission-control`, so the overlay opens without decoding a full-size image each time. The cache folder and the cached copy are readable by your user only (`700` and `600`), so a private wallpaper stays private. Without ImageMagick, the original wallpaper is used.

## How it works

`query-state.sh` reads monitors, workspaces and windows in one `hyprctl` batch. Mission Control caches the snapshot and refreshes it on open and on relevant events while visible. A separate `wallpaper` invocation prepares the backdrop using only the display dimensions. Window titles never reach a command line. Focusing or moving a window only accepts a hex window address, and workspaces only a positive integer id.

The plugin is a `keepLoaded` service, so code changes apply after `omarchy restart shell`.

## Remove

Delete the gesture lines from `~/.config/hypr/input.lua`, then:

```sh
omarchy plugin remove abhip05.mission-control
rm -rf ~/.cache/abhip05-mission-control
```

## Licence

MIT
