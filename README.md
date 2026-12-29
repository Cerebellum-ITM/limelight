# Limelight

A macOS window manager for people who keep many windows open at "monitoring
size" and occasionally need one of them big enough to read.

Bind a set of windows into a cluster, press `Hyper+N` to put window N in the
limelight over the whole screen, and press it again to send it back to its
place.

Status: prototype on [Hammerspoon](https://www.hammerspoon.org). See
[docs/idea.md](docs/idea.md) for the design and what the prototype is meant to
answer.

## Install

Requires Hammerspoon (with Accessibility permission) and a Hyper key
(`cmd+alt+ctrl+shift`, e.g. from Karabiner-Elements or Hyperkey).

```bash
brew install --cask hammerspoon
./scripts/install.sh
```

The script links `Limelight.spoon` into `~/.hammerspoon/Spoons`, loads it from
`~/.hammerspoon/init.lua`, and creates `~/.config/limelight/config.lua`.
Clusters are stored in `~/.config/limelight/clusters.json`.

## Keys

There is no mode to switch: the focused window decides what the keys do.
While a cluster window (or a companion beside an enlarged one) has focus, the
keys act on the cluster (**reading**); on any other window they place that
window (**layout**). The menu bar shows which one applies right now with an
icon and a label (it reads "Navigating", in blue, while plain keys are
captured).

`mode = "manual"` in the config brings back the explicit switch: `Hyper+W`
toggles between layout and reading mode, with a toast on every switch, and
entering reading mode restores every cluster.

| Key | Action |
|---|---|
| `Hyper+0` | From a window outside the cluster: bring the cluster back on top and focus it (the enlarged window, or the one last selected), switching first to the desktop (Space) it is on. On the cluster: see reading below |
| `Hyper+W` | With two or more clusters: a switcher listing every saved cluster, shown or hidden; picking one toggles it: a cluster in view is hidden, any other is brought forward and focused on its monitor. `⌘N` renames the highlighted one; `Hyper+W` again closes the switcher. With a single cluster: same as `Hyper+0` |
| `Hyper+B` | Bind / unbind the focused window to the cluster of its screen |
| `Hyper+pad+` | Layout: move the focused window to the next monitor. Reading: move the whole cluster there (a cluster already on that monitor swaps places) |
| `Hyper+P` | On a Claude Desktop window: its panel commands (for each open panel: expand or collapse, move left / right / to top / to bottom, fill, tile, close; then session side panel, sidebar, terminal, changes, browser, files and side chat, split view focus, focus the prompt, keep on top, save panel layout) |

Layout, focused window only (`Move` = Hyper by default; the same numbers
select windows in reading):

| Key | Position |
|---|---|
| `Move+5` | Full screen |
| `Move+4` / `Move+6` | Left / right; repeat cycles 1/2, 2/3, 1/3, 3/4, 1/4 |
| `Move+8` / `Move+2` | Top / bottom; same cycling |
| `Move+7` `9` `1` `3` | Quarters |
| `Hyper+Space` | Search any window and bring it to the monitor you are on; it goes back to its place when focus moves to another window |

Cluster windows live in a grid sized to how many there are (2 → halves,
3 → columns, 4 → 2×2, up to 3×3), numbered in the order they were bound.
Binding or unbinding reflows the grid.

Reading (the focused window is on the cluster; `Hyper+R`, `Hyper+N`,
`Hyper+L` and `Hyper+Tab` work from anywhere):

| Key | Action |
|---|---|
| `Hyper+1..9` | Enlarge window N |
| `Hyper+R` | Replace a cluster window: press its number, then pick the window that takes its place in the grid; picking another cluster window (listed first) swaps the two |
| `Hyper+0` | Return the cluster's windows to their place; again sends that cluster behind the other windows on its screen; again brings it back on top. Other clusters stay as they are |
| `Hyper+N` again | Cycle the enlarged window's layouts (full, with its companions below or beside, ...) |
| `Hyper+Space` | With the grid in view: command bar for the selected window (the one last focused with `Hyper+Tab` or a click): enlarge, close or remove it from the cluster, send the cluster behind or bring it forward (and, in manual mode, switch to layout mode) |
| `Hyper+Space` | While a window is enlarged: search any window (type to filter by app or title, arrows to move, `Cmd+1..9` or `Enter` to pick; a snapshot of the highlighted one shows beside the list) and add it as a companion; pick it again to remove it |
| `Hyper+Tab` | Move focus between the enlarged window and its companions on screen, or between the cluster windows when nothing is enlarged |
| `Hyper+L` | Layouts radial: arrows or `Q`/`W` move, `Space` or a number toggles a layout in this window's cycle, `Enter`/`Esc` close |

"Save panel layout" in `Hyper+P` remembers a Claude cluster window's top
panel size and session side panel, separately for the grid and for when it is
enlarged; reading mode puts them back each time the window returns to its
cell or is enlarged.

On bringing the cluster forward (or entering reading mode), and on returning
to the grid with `Hyper+0`, each
cluster window shows its number for a moment (then it fades out) in a small badge at the
corner nearest the middle of the screen (the focused one in the accent color).
`badge_seconds` in the config sets how long; 0 turns them off.

`Hyper+N` starts navigating the cluster:
plain keys are captured for a few seconds, shown by a pill at the bottom of the screen that counts down: `Q`/`W` or
arrows move a highlight that previews the window at 60% and dims the rest of
the screen, `1..9` jump to a window, `Enter` (or a click) enlarges it, `Esc`
or `Hyper+N` again cancels.

Every number key also works from the numeric keypad (`pad1`..`pad9`, `pad0`,
`padenter`), so a laptop and an external keyboard behave the same.

Limelight is dark by default. The menu bar item's **Appearance** menu switches
between Dark, Light and Match macOS, and remembers the choice. Its **Notices**
menu places the notices at the top, center or bottom of the screen and sets
how far from the edge they sit.

Every key and setting can be changed in `~/.config/limelight/config.lua`; the
defaults are in [settings.lua](Limelight.spoon/limelight/settings.lua).

## License

[MIT](LICENSE)
