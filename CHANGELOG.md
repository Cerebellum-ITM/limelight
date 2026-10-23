# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Changed

- There are no modes to switch by default: the focused window decides what
  the keys do. On a cluster window, or a companion beside an enlarged one,
  `Hyper+1..9`, `Hyper+Space` and `Hyper+pad+` act on the cluster; on any
  other window they place that window. The menu bar follows the focus. Set
  `mode = "manual"` to keep the explicit switch.
- `Hyper+0` from a window outside the cluster brings the cluster
  back on top and focuses its enlarged window, or the one last selected; on the
  cluster, `Hyper+0` still returns everything and sends the cluster behind.
- `Hyper+0` acts on one cluster only: it returns, sends behind or brings back
  the cluster of the focused screen and leaves the other clusters alone,
  instead of hiding every cluster at once.

- Repeating `Move+4`, `Move+6`, `Move+8` or `Move+2` in layout mode now
  grows from 1/2 to 2/3 before shrinking to 1/3, the order Raycast uses,
  instead of going 1/2, 1/3, 2/3.
- The same keys then continue to 3/4 and 1/4, so two windows can share
  the screen as 3/4 and 1/4.

### Added

- `Hyper+W` opens a cluster switcher when there are two or more clusters: it
  lists every saved cluster with its monitor, a map of its windows and
  whether it is shown or hidden. Picking one toggles it: a cluster in view is
  sent behind, any other is brought forward and focused on its monitor.
  `Hyper+W` again closes the switcher. With a single cluster `Hyper+W` still
  acts as `Hyper+0`.
- Clusters have names, "Cluster 1", "Cluster 2"… by default; `⌘N` in the
  switcher renames the highlighted one. The name and the monitor's name are
  saved in `clusters.json`.

- `Hyper+pad+` in reading mode moves the whole cluster to the next monitor; a
  cluster already there swaps places with it.
- `Hyper+P` on a Claude Desktop window (both modes) opens the command bar
  with its panel commands: for each open panel (Agentes, Archivos and the
  rest), expand or collapse it, move it left, right, to the top or to the
  bottom, fill or tile it, and close it (close rows come last); then the
  session side panel, sidebar, terminal, changes, browser, files and side
  chat, split view focus, focus the prompt, keep on top and save panel
  layout.
- "Save panel layout" remembers each open panel's expanded state and
  placement, plus the session side panel, separately for the grid and for
  when a Claude cluster window is enlarged; reading mode applies them when
  the window returns to its cell or is enlarged.
- A busy app that answers Accessibility with no windows no longer makes its
  cluster slots look closed; a slot is dropped only when the app lists its
  windows and that one is missing.
- Quitting an app or shutting down the Mac no longer empties the cluster: a
  closed window is dropped only after it has been missing for 5 seconds with
  its app still running, and the check pauses for a minute when macOS
  announces a logout or shutdown. Close from the command bar still drops the
  window at once.
- `Hyper+W` and `Hyper+0` from another desktop (Space) now switch to the
  cluster's desktop before bringing it forward and focusing it, instead of
  doing nothing. With no cluster on the current monitor, the only cluster
  there is stands in.
- Moving a cluster window to another desktop (Space), or reloading while the
  screen is locked, no longer drops it from its cluster: a window counts as
  closed only when the window server no longer lists it either.
- Moving through the window search or the command bar with the arrow keys no
  longer jumps to another row when the list scrolls under a still mouse
  pointer, such as when wrapping from the last row back to the first.
- Closing a companion window no longer breaks enlarging and returning its
  reading window: the closed companion is forgotten, the other companions
  still go back to their places, and side layouts wait for a new companion.
- `Hyper+Space` in reading mode with the grid in view opens a command bar
  with actions for the selected window (the one last focused with Hyper+Tab
  or a click): Enlarge, Close, Remove from cluster, plus Send cluster behind
  or Bring it forward and Switch to layout mode. With a window enlarged the
  key still opens the companion search.
- Closing a cluster window while in reading mode (Cmd+W or otherwise) drops it
  from the cluster after a few seconds and the grid reflows to the windows
  left.
- The window search tags rows that are already in the cluster with a green
  "Window N" chip, distinct from the blue Companion one.
- `Hyper+R` lists the other cluster windows first; picking one swaps the two
  cells, so the grid order can change without unbinding windows.
- Entering reading mode with the cluster already in place and on top moves and
  focuses nothing, so switching modes quickly no longer flicks through the
  windows.
- Switching windows in reading mode enlarges the new window on top first, so
  the previous one shrinks behind it out of sight.
- The current mode survives a Hammerspoon restart or a reboot; coming back in
  reading mode does not move any window.
- The menu bar item's Notices menu moves notices to the top, center or bottom
  and sets their distance from the edge; the choice is remembered.
- Entering reading mode or returning to the grid shows a small number badge
  on each cluster window for a moment, at the corner nearest the middle of
  the screen, then fades it out; the focused one takes the accent. They go
  away at once when a window is enlarged or the cluster is sent behind.
- `Hyper+Tab` with nothing enlarged moves focus through the cluster windows.
- `Hyper+R` in reading mode replaces a cluster window: press its number, then
  pick the window that takes its place in the grid.
- Closing a cluster window while its app keeps running removes its slot,
  instead of letting the slot take another window of the same app.
- `Hyper+S` is free again: saving a hand-made cluster layout has no default
  key and is set with `keys.save` when `cluster_layout = "saved"`.
- `Hyper+Space` in layout mode searches every window and brings the chosen
  one to the monitor in use; it returns to its place when focus moves on.
- `Hyper+0` pressed again with everything in place sends the cluster behind
  the other windows on its screen, and once more brings it back on top.
- `Hyper+W` enters reading mode without capturing keys; navigation with
  preview opens on demand with `Hyper+N`.
- Limelight is dark by default; the menu bar item's Appearance menu switches
  between Dark, Light and Match macOS and remembers the choice.
- Design document describing modes, clusters, reading mode, temporary split,
  presets, the proposed keybinding map and the prototype scope.
- MIT license and project README.
- Hammerspoon prototype (`Limelight.spoon`): layout and reading modes with
  toast and menu bar, layout positions with cycling, clusters per screen with
  bind/save, recovery of windows after an app relaunch, enlarge and return,
  navigation with preview, and a temporary split with a window chooser.
- Install script and user config file with configurable keybindings.
- Numeric keypad keys work everywhere the number row does: window numbers,
  return all, navigation jump and confirm, and layout positions.
- The window search (companions and reassign) filters by app and title and
  shows a snapshot of the highlighted window, so similar windows can be told
  apart.
- Companions replace the temporary split: an enlarged window remembers the
  windows added beside it, pressing its number again cycles its own list of
  layouts, and a layouts radial (`Hyper+L`)
  picks which layouts are in that cycle.
- The window search shows each window's title instead of its monitor, and
  typing no longer matches monitor names.
- `Hyper+pad+` moves the focused window to the next monitor, keeping its
  relative position and size; the layouts radial stays on `Hyper+L`.
- `Hyper+pad.` no longer opens the layouts radial: it contains the macOS
  sysdiagnose shortcut.
- `Hyper+Tab` moves focus between the enlarged window and its companions on
  screen, outlining the window that gets focus.
- The layouts radial opens with `Hyper+L` instead of `Hyper+Tab`, can be
  driven with the keyboard (arrows or `Q`/`W` move a cursor, `Space` toggles)
  and closes by itself after a few idle seconds.
- `Hyper+0` raises the cluster again, so a window that was shown beside the
  enlarged one no longer stays on top of it.
- Cluster windows are laid out in a grid sized to their number and
  numbered in binding order; the hand-saved layout stays available with
  `cluster_layout = "saved"`.
- `Hyper+Esc` no longer returns all windows: it contains the macOS force
  quit shortcut. `Hyper+0` remains.
- Layout positions use Hyper by default instead of Ctrl+Opt; the mode decides
  whether a number moves the focused window or selects a cluster window.
- Visual proposal ("Stage light") for every Limelight surface, with design
  tokens and the blue follow-spot accent as default (amber as alternative).
- Toasts follow the visual proposal: the mode switch shows both modes with the
  current one lit, other messages carry a glyph (a window number when binding),
  they fade in and out, and they follow the macOS light or dark appearance.
  `toast.info_seconds` sets how long non-mode toasts stay.
- Reading navigation follows the visual proposal: rounded number badges, a
  blue outline around the previewed window with the rest of the screen dimmed,
  and a pill that lists the window numbers and counts down the key capture.
  The `Hyper+Tab` focus flash is drawn inside the window with a "2 of 3" chip
  and its title.
- The menu bar item shows a template icon per mode, labels the key capture as
  "Navigating" in the accent color, and its menu opens with a status line
  (mode, bound windows, screen).
- The window search (companions and reassign after a relaunch) is a panel of
  its own instead of the system chooser: matched letters are highlighted,
  `Cmd+1..9` picks a row, the snapshot of the highlighted window sits beside
  the list, and reassigning shows which slot is being filled and what
  removing it does.
- The layouts radial follows the visual proposal: tiles with a check for the
  layouts in the cycle, the cycle in order around the window's title, layouts
  that need a companion dimmed while there is none, a ring that counts down
  to the auto-close, and a shake when a toggle would empty the cycle.
