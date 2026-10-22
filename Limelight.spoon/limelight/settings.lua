local settings = {}

-- Key specs are strings like "hyper+w" or "move+4". A name defined under
-- `modifiers` expands to its list; any other name is passed to hs.hotkey as is
-- ("cmd", "alt", ...). A value may also be a list of specs. Keypad keys are
-- "pad0".."pad9" and "padenter".
settings.defaults = {
  -- "auto": no modes to switch; keys act on the cluster while a cluster
  -- window (or a companion beside an enlarged one) has focus, and place the
  -- focused window otherwise. "manual": keys.toggle_mode switches between
  -- layout and reading mode.
  mode = "auto",

  modifiers = {
    hyper = { "cmd", "alt", "ctrl", "shift" },
    -- Layout keys only act on windows outside the cluster (or only live in
    -- layout mode) and window keys only on the cluster, so both share Hyper.
    move = { "cmd", "alt", "ctrl", "shift" },
  },

  keys = {
    -- manual mode only: switch modes
    toggle_mode = "hyper+w",
    -- auto mode: pick a cluster to bring forward and focus; with a single
    -- cluster, same as return_all
    clusters = "hyper+w",
    bind = "hyper+b",
    -- unbound by default: only "saved" cluster layouts use it, and hyper+s
    -- is a common app launcher shortcut
    save = {},
    window = { "hyper+%d", "hyper+pad%d" },
    -- not hyper+escape: it contains cmd+alt+shift+escape, the macOS force quit.
    -- In auto mode, from a window outside the cluster it brings the cluster
    -- forward and focuses it.
    return_all = { "hyper+0", "hyper+pad0" },
    -- reading mode: add a companion, or the command bar while the grid is in
    -- view; layout mode: bring any window here
    companion = "hyper+space",
    summon = "hyper+space",
    -- opens (or closes) the navigation below in reading mode
    navigate = "hyper+n",
    -- reading mode: pick a window number, then the window that replaces it
    replace = "hyper+r",
    -- moves focus between the enlarged window and its companions on screen,
    -- or between the cluster windows when nothing is enlarged
    focus_next = "hyper+tab",
    -- not "hyper+pad.": cmd+alt+ctrl+shift+period is the macOS sysdiagnose
    -- shortcut
    layouts = "hyper+l",
    -- a trailing "+" is the key itself; reading mode moves the whole cluster
    next_screen = "hyper+pad+",
    -- Claude Desktop windows, both modes: the panel command list. Nothing
    -- system-wide uses hyper+p.
    claude_panels = "hyper+p",
  },

  -- Plain keys captured while navigating (Hyper+N in reading mode).
  navigation = {
    keys = {
      previous = { "q", "left" },
      next = { "w", "right" },
      jump = { "%d", "pad%d" },
      confirm = { "return", "padenter" },
      cancel = "escape",
      -- layouts radial only: toggle the layout under the cursor
      toggle = "space",
    },
    -- Share of the reading zone a highlighted window takes; 1 skips the preview.
    preview_ratio = 0.6,
    timeout_seconds = 8,
    confirm_on_click = true,
  },

  layout = {
    -- Pixels of slack when deciding which frame a window already occupies.
    tolerance = 20,
    -- Frames are { x, y, w, h } as fractions of the screen; repeating a key
    -- cycles through its frames.
    positions = {
      full = { keys = { "move+5", "move+pad5" }, frames = { { 0, 0, 1, 1 } } },
      left = { keys = { "move+4", "move+pad4" }, frames = { { 0, 0, 1 / 2, 1 }, { 0, 0, 2 / 3, 1 }, { 0, 0, 1 / 3, 1 }, { 0, 0, 3 / 4, 1 }, { 0, 0, 1 / 4, 1 } } },
      right = { keys = { "move+6", "move+pad6" }, frames = { { 1 / 2, 0, 1 / 2, 1 }, { 1 / 3, 0, 2 / 3, 1 }, { 2 / 3, 0, 1 / 3, 1 }, { 1 / 4, 0, 3 / 4, 1 }, { 3 / 4, 0, 1 / 4, 1 } } },
      top = { keys = { "move+8", "move+pad8" }, frames = { { 0, 0, 1, 1 / 2 }, { 0, 0, 1, 2 / 3 }, { 0, 0, 1, 1 / 3 }, { 0, 0, 1, 3 / 4 }, { 0, 0, 1, 1 / 4 } } },
      bottom = { keys = { "move+2", "move+pad2" }, frames = { { 0, 1 / 2, 1, 1 / 2 }, { 0, 1 / 3, 1, 2 / 3 }, { 0, 2 / 3, 1, 1 / 3 }, { 0, 1 / 4, 1, 3 / 4 }, { 0, 3 / 4, 1, 1 / 4 } } },
      top_left = { keys = { "move+7", "move+pad7" }, frames = { { 0, 0, 1 / 2, 1 / 2 } } },
      top_right = { keys = { "move+9", "move+pad9" }, frames = { { 1 / 2, 0, 1 / 2, 1 / 2 } } },
      bottom_left = { keys = { "move+1", "move+pad1" }, frames = { { 0, 1 / 2, 1 / 2, 1 / 2 } } },
      bottom_right = { keys = { "move+3", "move+pad3" }, frames = { { 1 / 2, 1 / 2, 1 / 2, 1 / 2 } } },
    },
  },

  -- Where cluster windows live in reading mode: "grid" fills the screen with
  -- a grid sized to the number of windows, numbered in binding order;
  -- "saved" keeps the frames stored with keys.save, numbered by position.
  cluster_layout = "grid",

  -- Seconds the small number badges stay on the cluster windows after
  -- entering reading mode or returning to the grid; 0 turns them off.
  badge_seconds = 1.5,

  -- Which cluster Hyper+N acts on: "focus" (screen of the focused window) or
  -- "mouse" (screen under the pointer).
  cluster_target = "focus",

  -- What Hyper+N shows when pressed again on the enlarged window. Each window
  -- keeps its own cycle (picked from the catalog in the layouts radial);
  -- `default_cycle` is where a new window starts. `main` and `side` are
  -- { x, y, w, h } fractions of the screen: the enlarged window and the area
  -- its companions share. Layouts with a side are skipped while the window
  -- has no companion.
  stage = {
    layouts = {
      { id = "full", label = "Full", main = { 0, 0, 1, 1 } },
      { id = "bottom_quarter", label = "3/4 + 1/4 below", main = { 0, 0, 1, 3 / 4 }, side = { 0, 3 / 4, 1, 1 / 4 } },
      { id = "right_quarter", label = "3/4 + 1/4 right", main = { 0, 0, 3 / 4, 1 }, side = { 3 / 4, 0, 1 / 4, 1 } },
      { id = "halves", label = "1/2 + 1/2", main = { 0, 0, 1 / 2, 1 }, side = { 1 / 2, 0, 1 / 2, 1 } },
      { id = "two_thirds", label = "2/3 + 1/3", main = { 0, 0, 2 / 3, 1 }, side = { 2 / 3, 0, 1 / 3, 1 } },
    },
    default_cycle = { "full", "bottom_quarter", "halves" },
  },

  -- `seconds` is for the mode switch, `info_seconds` for every other message.
  -- position: "top", "center" or "bottom"; `offset` (points from that edge)
  -- defaults to 10 at the top and 80 at the bottom. The menu bar item's
  -- Notices menu changes both and remembers the choice.
  toast = { position = "top", seconds = 0.8, info_seconds = 1.4 },

  -- "dark", "light" or "system" (follow macOS). The menu bar item can change
  -- it; that choice is remembered and wins over this default.
  appearance = "dark",
}

local function isList(value)
  return type(value) == "table" and value[1] ~= nil
end

-- Lists are replaced whole so a user can shorten them; maps merge key by key.
function settings.merge(base, overrides)
  local result = {}
  for key, value in pairs(base) do result[key] = value end
  for key, value in pairs(overrides) do
    local current = base[key]
    if type(value) == "table" and type(current) == "table" and not isList(value) and not isList(current) then
      result[key] = settings.merge(current, value)
    else
      result[key] = value
    end
  end
  return result
end

local function specsOf(value)
  return type(value) == "string" and { value } or value
end

-- Fills the "%d" in every spec of a numbered binding (window N, jump to N).
function settings.numbered(value, number)
  local specs = {}
  for _, spec in ipairs(specsOf(value)) do table.insert(specs, string.format(spec, number)) end
  return specs
end

local KEY_GLYPHS = { left = "←", right = "→", up = "↑", down = "↓", ["return"] = "↵", padenter = "⌤", escape = "esc" }

-- How a binding's first spec reads on screen: "q" -> "Q", "return" -> "↵".
function settings.keyLabel(value)
  local key = specsOf(value)[1]:match("[^+]+$")
  return KEY_GLYPHS[key] or (#key == 1 and key:upper() or key)
end

function settings.eachKey(value, modifiers, callback)
  local specs = specsOf(value)
  for _, spec in ipairs(specs) do
    local parts = {}
    for part in spec:gmatch("[^+]+") do table.insert(parts, part) end
    local key = table.remove(parts)
    if spec:sub(-1) == "+" then key = key .. "+" end
    local mods = {}
    for _, part in ipairs(parts) do
      for _, mod in ipairs(modifiers[part] or { part }) do table.insert(mods, mod) end
    end
    callback(mods, key)
  end
end

return settings
