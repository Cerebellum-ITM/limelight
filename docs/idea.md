# Limelight

> A macOS window manager for people who keep many windows open at
> "monitoring size" and occasionally need one of them big enough to read.

Status: **idea / pre-prototype**. Everything below is a starting point to
experiment with, not a fixed spec. Points marked **[open]** are undecided;
points marked **[experiment]** are decided enough to build, but expected to
change once we use them.

---

## 1. Problem

I run several Claude Desktop windows (plus other apps) side by side, each
sized small so I can watch its status at a glance. When one of them needs
attention, the monitoring size is too small to actually read or work in.

Today the options are bad:

- Resize the window by hand, then resize it back: slow, and the original
  layout is lost.
- Use a tiling/snapping tool (Rectangle, etc.): good for placing *one*
  window, but it has no notion of "this group of windows has a home layout,
  temporarily blow one up, then put everything back".

Limelight is built around that flow: a set of windows with a remembered
layout, one of which can be put "in the limelight" and returned instantly.

The name: a theater spotlight on the one window that has the stage right now.

## 2. Core concepts

| Concept | Meaning |
|---|---|
| **Mode** | Which meaning a shared key has: layout or reading. By default (`mode = "auto"`) the focused window decides it; `mode = "manual"` keeps an explicit switch. |
| **Layout mode** | Rectangle-like placement of the focused window. |
| **Reading mode** | Works on clusters: enlarge one bound window, return it. |
| **Cluster** | A set of bound windows + their saved layout + a reading zone, all on **one** monitor. |
| **Reading zone** | The area an enlarged window takes (default: the whole visible screen of the cluster's monitor). |
| **Preset** | A named, saved cluster layout that can be re-applied. |
| **Hyper** | The modifier for every shortcut. Assumed already configured (Karabiner / Hyperkey). |

### Mode by focus

Switching modes by hand caused mistakes: pressing a number in the wrong mode,
or trying to move a window while still in reading mode. Only three keys mean
different things in each mode (`Hyper+1..9`, `Hyper+Space`, `Hyper+pad+`), so
by default the focused window picks the meaning:

- **On the stage** (a cluster window, or a companion shown beside an enlarged
  one) the keys act on the cluster; with no focused window too.
- **Anywhere else** they place the focused window. A window brought over with
  the search is not on the stage.
- Keys only one mode uses (`Hyper+0`, `Hyper+N`, `Hyper+R`, `Hyper+L`) work
  from any window.
- `Hyper+0` from outside the stage **brings the cluster forward**
  (restoring the grid, or the enlarged window with its companions) and focuses
  it, switching first to the desktop (Space) holding most of its windows, so enlarging window 3 from Safari is `Hyper+0`, then `Hyper+3`.
- `Hyper+W` opens the **cluster switcher** (§4) when there are two or more
  clusters; with one it does what `Hyper+0` does.
- The menu bar icon follows the focus; there is no toast, since nothing was
  switched.

### Mode feedback (manual mode)

- On every mode switch, a **toast** shows the new mode.
  **[open]** top or bottom of the screen; which monitor (focused one, or all).
- The **menu bar** always shows the current mode.
- The mode is remembered across restarts; starting in reading mode only
  re-enables its keys, it does not move windows.
- Notices can sit at the top, center or bottom, at a chosen distance from
  the edge (menu bar item → Notices).

## 3. Layout mode

Moves or cycles **only the focused window** through preset positions.
It never touches other windows.

Layout shortcuts use the **`Move`** modifier, which defaults to **Hyper**.
Layout keys are only active in layout mode and window keys only in reading
mode, so `Hyper+4` moves the focused window in one and enlarges window 4 in
the other. `Move` can be remapped (e.g. to `Ctrl+Opt`) for anyone who wants
each combination to mean one thing regardless of mode. Every number also
works from the numeric keypad.

**[experiment]** Proposed positions:

- `Move+5` — full screen (maximized, not native fullscreen).
- `Move+4` / `Move+6` — left / right; repeat cycles `1/2 → 2/3 → 1/3 → 3/4 → 1/4`.
- `Move+8` / `Move+2` — top / bottom half, same cycling.
- `Move+7/9/1/3` — quadrants (numpad-style corners).

**[open]** Whether layout mode also offers "move to next monitor" and
"center", and whether it shares keys with reading mode at all (see §8).

### Bringing a window over

`Hyper+Space` in layout mode opens the window search over every window. The
chosen one comes to the monitor in use (keeping its relative position and
size) and gets focus; as soon as focus moves to another app's window it goes
back to the frame and monitor it came from. A window already on that monitor
is just focused.

**[open]** Windows on another Space (virtual desktop) are not offered:
moving windows between Spaces relies on private APIs that recent macOS
versions broke. Worth revisiting in the native app.

## 4. Clusters

- A cluster lives on **one monitor**. Several clusters can exist, e.g.
  one per monitor.
- **Bind / unbind**: a single `Hyper+key` toggles the focused window in or
  out of the cluster of the monitor it is on.
- Windows that are not bound (e.g. Safari) are **never touched** by
  reading mode.
- Every cluster has a **name**, "Cluster N" by default, renamed from the
  switcher.

### Cluster switcher

`Hyper+W` lists every saved cluster with its name, monitor, windows, whether
it is shown or hidden, and a map of where its windows sit on that monitor.
Typing filters by name or window title. Picking one toggles it, from any
window: a cluster in view (on its screen's current Space, over the other
windows) is sent behind, any other is brought forward and focused on its
monitor. `⌘N` renames the highlighted cluster (`⌘R` belongs to Hammerspoon's
menu), and `Hyper+W` again closes the switcher. A cluster whose monitor is
unplugged stays listed, dimmed, and cannot be picked. With a single cluster
there is nothing to choose: `Hyper+W` acts as `Hyper+0`.

### Layout and numbering

**[experiment]** By default a cluster's home layout is a **grid** sized to
the number of windows and filling the monitor, columns before rows since
monitors are wide: 1 → full, 2 → halves, 3 → three columns, 4 → 2×2,
5–6 → 3×2, 7–9 → 3×3. Windows are numbered in **binding order** and take
the cells left-to-right, top-to-bottom. Binding or unbinding reflows the
grid (immediately when in reading mode).

A **saved** layout is the alternative (`cluster_layout = "saved"`): binding
records the window's current frame, a save key (unbound by default; set
`keys.save` in the config) stores the arrangement made
by hand, and windows are numbered by position. Nothing is saved implicitly.

To change the order, `Hyper+R` with a window's number lists the other
cluster windows first; picking one swaps the two cells.

### Window identity and recovery

Window IDs die with the window (app relaunch, crash, power cut), so a
cluster cannot rely on them alone. Each slot of a cluster stores:

- its frame (the saved position),
- the app (bundle ID),
- a title hint (last seen title; weak, Claude titles change).

A slot also stores its app's process ID. If a window is gone but its app is
still the same process, the window was **closed**: the slot is removed and
the grid reflows (it never takes another window of that app). In reading mode this
is checked every second, so closing a cluster window reflows the grid at
once.

When a cluster's windows are gone because the app relaunched (e.g. after a
reboot), recovery works by **counting per app**:

1. **Auto-match**: the cluster had 4 Claude windows and there are exactly
   4 Claude windows now → assign them to the slots (use title hints when
   they match, otherwise current position order) and restore the layout.
2. **Quick reassign**: the count does not match, or the match is
   ambiguous → a reassign flow walks the empty slots one by one ("slot 2
   of 4: pick a window"), with a chooser filtered to that app. One
   keystroke per slot.

**[open]** Whether auto-match runs silently on its own (app relaunch
detected) or only when the user re-enters reading mode / triggers it.

### Other open points

**[open]**

- Max cluster size (the number keys give 1–9).
- What happens when a bound window closes: drop it and renumber, or leave
  a hole?

## 5. Reading mode

### Entering

1. The cluster on each monitor is **restored to its saved layout**, even if
   windows were moved in the meantime or other windows were brought on
   top of it.
   Windows already in their cell are not moved, and when the cluster
   windows are already the topmost ones on their screen nothing is focused,
   so switching modes quickly does not flick through the windows.
2. Each bound window shows a **number overlay** (its index in the cluster).
   **[open]** Overlays visible permanently while in reading mode, or only
   for a few seconds / while Hyper is held.

### Keys

| Key | Action |
|---|---|
| `Hyper+N` | Enlarge window N over the reading zone (on top, covers the others; **no reflow** of the rest). |
| `Hyper+N` again | Next layout in window N's cycle (§6); with a single layout, return it to its place. |
| `Hyper+M` (another number) | Return the current one, enlarge M. |
| `Hyper+0` | Return the target cluster's windows to their place. Pressed again with everything in place, it sends that cluster behind the other windows on its screen (to work on something else); again brings it back on top. Each cluster is shown or hidden on its own. |

`Hyper+5` is deliberately **not** "full screen" here, because the numbers
are window indices in this mode.

### Rules

- An enlarged window stays enlarged until explicitly returned.
- **Manual moves** made while in reading mode are **discarded** on return
  / re-entry. Only the explicit save shortcut changes the saved layout.
- **[experiment]** Which cluster `Hyper+N` targets when there are several
  (e.g. one cluster per monitor, each with its own window 2) is a
  **setting** with two values, both built in the prototype to compare:
  - `focus`: the cluster on the monitor of the focused window,
  - `mouse`: the cluster on the monitor under the mouse.

  Global numbering across clusters was discarded: it caps the total at
  9 windows and is harder to remember.

### Command bar

With the grid in view (nothing enlarged on the cluster's monitor),
`Hyper+Space` opens a **command bar** instead of the window search. It acts
on the **selected** window: the cluster window last focused with `Hyper+Tab`
or a click (remembered even after focus moves to another app). The bar only
lists actions:

- Enlarge, Close, Remove from cluster (unbind without closing; the grid
  reflows) for the selected window, shown with its number, icon and title,
- Send cluster behind, or Bring cluster forward while it is behind,
- Switch to layout mode.

Typing filters the actions; arrows, `Cmd+1..9` or `Enter` run one, `Esc` or a
click outside closes. Picking the target first and the action second keeps
the list short, instead of one row per action and window.

### Switching to layout mode

The enlarged window **stays enlarged**. Switching modes does not restore
anything; re-entering reading mode does.

### Claude panels

Claude Desktop windows get their own controls, in both modes, through the
Accessibility tree and the app's "Ver" menu:

- `Hyper+P` on a Claude window opens the command bar with that window's
  panel commands. Each open panel (found by its "Controles de …" toolbar;
  "Plugin" shows as Agentes) gets Expand or Collapse, Move left / right / to
  top / to bottom, Fill and Tile from its own placement menu, and Close.
  Then come toggle the session side panel, show or hide the sidebar,
  terminal, changes, browser, files and side chat, focus the next or
  previous split view, focus the prompt, keep the window on top and save
  the panel layout. Close rows go last, since Claude cannot reliably reopen
  a closed panel.
- An expanded panel is the same as Fill and covers the rest of the window;
  collapsing it, or choosing a Move item, brings it back tiled at its last
  position.
- **Saved layout per state**: "Save panel layout" stores, for each open
  panel, whether it is expanded and its Move placement, plus the session side
  panel state (when an expanded panel is not hiding it), on the window's
  cluster slot under its current state: `grid` (in its cell) or `enlarged`.
  Reading mode applies the saved layout for the new state shortly after it
  moves the window into its cell or enlarges it: placement first, then
  expanded, for the saved panels the window has open. Windows without a
  layout are left alone. Only cluster windows remember layouts.

Everything hangs on Claude's own labels (Spanish UI), kept in one table at
the top of `limelight/claude.lua`. Claude updates can rename them, so this
needs maintenance: a missing control shows "Claude control not found" and
does nothing. The placement menu opens with the panel button's AXShowMenu
action and shows up inside the panel's toolbar; it ignores the first Escape
after opening that way, so Limelight sends Escape until the menu is gone and
runs menu work one step at a time across all Claude windows. Menu items act
on Claude's key window, so the window is
focused first; in a session window opened apart from the main one most of
the "Ver" items are disabled.

## 6. Companions and the layout cycle

While a window is enlarged in reading mode it can bring **companions**:
other windows (any app, any monitor, bound or not) shown beside it.

1. `Hyper+Space` opens a **window search**: typing filters by app name and
   window title (`gh` narrows to Ghostty terminals), arrows or `Cmd+1..9`
   move through the results, and a snapshot of the highlighted window shows
   below the list so similar windows can be told apart. Picking a window
   makes it a companion and shows it with the first companion layout of the
   cycle; picking an existing companion removes it.
2. **Pressing `Hyper+N` again on the enlarged window cycles its layouts**,
   wrapping around: e.g. full screen → 3/4 + companion in the bottom 1/4 →
   1/2 + 1/2 → full screen. Layouts that need a companion are skipped while
   the window has none; with a single layout left, the key toggles the
   window back to its place.
3. Companions are **remembered** while their window stays open: after
   `Hyper+0`, enlarging the window again starts at full screen, and the next
   press brings the companion back.
4. `Hyper+Tab` moves focus between the enlarged window and the companions
   on screen with it (with nothing enlarged, between the cluster windows) (e.g. from the document to the terminal below), with a
   short outline on the window that gets focus.
5. Leaving the stage (`Hyper+0`, another `Hyper+M`, a full-screen layout)
   sends companions **back to their own frame and monitor**, and the cluster
   is raised above them again.
6. **Each window has its own cycle**, picked in a **layouts radial**
   (`Hyper+L`): the catalog sits on a circle;
   arrows or `Q`/`W` move a cursor, `Space` toggles the layout under it, a
   number or a click toggles that layout directly, and `Enter`, `Esc` or a
   few idle seconds close it. Catalog:
   full, 3/4 + 1/4 below, 3/4 + 1/4 right, 1/2 + 1/2, 2/3 + 1/3. Several
   companions share the side area, split along its longer edge.

**[open]**

- Whether the cycle should start at the last layout used instead of full.
- The same picker reassigns windows after a relaunch (§4).

## 7. Presets

- A preset is a **named cluster layout**: which windows, and where.
- Save current cluster as preset; re-apply a preset by name (chooser).
- **[open]** How a preset finds its windows again (same identity problem as
  §4). A realistic first version: a preset stores frames by slot, and
  re-applying maps the cluster's current windows onto those slots in order.

## 8. Keybinding map (proposed)

**[experiment]** — expect this to change.

### Principles

- **Every binding is configurable** (one config file mapping actions to
  keys). This is a requirement from the first prototype, not a later
  setting.
- **Hyper by default for everything**: numbers mean positions in layout
  mode and windows in reading mode; the mode decides (see §3).
- **Number row and numeric keypad are interchangeable** everywhere.

### Direct shortcuts

| Key | Action |
|---|---|
| `Hyper+W` | Auto mode: cluster switcher (§4); with a single cluster, same as `Hyper+0`. Manual mode: toggle layout ↔ reading; entering reading mode restores the cluster. |
| `Hyper+N` | Reading mode: open / close the navigation state |
| `Hyper+R` | Reading mode: replace a cluster window (press its number, then pick the new window in the search; it keeps the grid cell, and the old window's companions and layout cycle are dropped; the other cluster windows are listed first, and picking one swaps the two cells) |
| `Hyper+1..9` | Reading mode: enlarge window N / cycle its layouts |
| `Hyper+0` | Reading mode: return all / send the cluster behind / bring it back |
| `Hyper+B` | Bind / unbind focused window |
| `Hyper+Space` | Window search → add or remove a companion (while a window is enlarged); command bar with the grid in view (§5) |
| `Hyper+Tab` | Focus the next window on stage: the enlarged one and its companions on screen; with nothing enlarged, the next cluster window |
| `Hyper+Space` | Layout mode: search any window and bring it here until focus moves on (§3) |
| `Hyper+pad+` | Layout mode: move the focused window to the next monitor, keeping its relative position and size. Reading mode: move the whole cluster to the next monitor; a cluster already there swaps places with it, so neither numbering changes |
| `Hyper+L` | Layouts radial: pick the enlarged window's layout cycle |
| `Hyper+P` | Claude Desktop window: panel commands (§5); the preset chooser needs another key |
| `Move+…` | Layout positions (§3) |

### Smooth switches

Apps redraw while they are resized, so enlarging or switching windows can
read as a jolt (a PDF re-fitting its zoom). The new window is enlarged on
top first and the previous one shrinks behind it, out of sight. A fade over
still pictures of the windows was tried and dropped: taking the pictures
delayed every switch and the fade made the change more noticeable, not less.

### Grid badges

On entering reading mode and on returning to the grid with `Hyper+0`, each
cluster window shows a small number badge for a few seconds
(`badge_seconds`, 1.5 by default, then they fade out) at its corner nearest the middle of the
screen, so in a 2x2 grid the numbers gather where the windows meet. The
focused window's badge takes the accent. Any other reading action (enlarging,
sending the cluster behind, navigation, replace, the search or the radial)
hides them at once. Kept on screen permanently they
got in the way of the windows' own controls.

### Navigation state (key capture)

In reading mode, `Hyper+N` opens a short-lived **navigation state** where
plain keys work without Hyper (`Hyper+N` again closes it). Entering reading
mode with `Hyper+W` does not open it: the mode switch alone looked like
reading mode turning itself off once the navigation timed out.

| Key | Action |
|---|---|
| `Q` / `W` (or `←` / `→`) | Move the highlight to the previous / next cluster window |
| `1..9` | Jump the highlight to window N |
| `Enter` (or a mouse click) | Enlarge the highlighted window and **leave** the navigation state |
| `Esc` | Leave the navigation state without changes |

Leaving the navigation state does **not** leave reading mode: it only
stops intercepting plain keys, so typing goes to the apps again. The
`Hyper+N` shortcuts keep working in reading mode either way.

While the navigation state is active, a visible cue (border around the
highlighted window, toast/menu bar label) must make it obvious that keys
are being captured, plus an inactivity timeout so typing is never eaten
by surprise.

**[open]**

- **[experiment]** Live preview: moving the highlight enlarges the
  highlighted window to a **preview size** (~60% of the reading zone) so
  it can be read before committing; `Enter` makes it full size. If the
  extra `Enter` turns out to be annoying, an option can make the preview
  full size directly. Preview size is configurable.
- Conflicts with existing Hyper bindings the user already has.

## 9. Prototype scope

Goal: validate the **flow**, not build the product. Use it for real work for
a few days and see which decisions survive.

**In scope**

- Configurable keybindings from a config file.
- Two modes with toast + menu bar indicator.
- Layout mode: focused-window positions with cycling.
- One cluster per monitor; bind/unbind; grid layout by default, saved
  layout as an option.
- Reading mode: restore on entry, number overlays, enlarge/return/switch,
  return all, navigation state.
- Recovery after relaunch: auto-match by app count, quick reassign.
- Companions with a per-window layout cycle, a window search that previews
  the highlighted window, and a radial to pick the cycle.
- In-memory or simple JSON persistence of clusters.

**Out of scope (for now)**

- Presets (keep the data model ready for them).
- Animations, settings UI, onboarding.

**Questions the prototype should answer**

1. Is "always in a mode" better than a one-shot "zoom this" shortcut?
   Daily use said no: mode by focus is now the default.
2. Do number overlays carry their weight, or is spatial memory enough?
3. Is discarding manual moves in reading mode freeing or annoying?
4. Are companions and the layout cycle used often enough to justify them?
5. Does one-cluster-per-monitor match how the windows are actually arranged?
