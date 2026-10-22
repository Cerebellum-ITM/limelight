local obj = {
  name = "Limelight",
  version = "0.1.0",
  author = "Pascual Chávez",
  license = "MIT - https://opensource.org/licenses/MIT",
}

package.path = hs.spoons.scriptPath() .. "?.lua;" .. package.path

local claude = require("limelight.claude")
local clusters = require("limelight.clusters")
local layout = require("limelight.layout")
local reading = require("limelight.reading")
local recovery = require("limelight.recovery")
local settings = require("limelight.settings")
local summon = require("limelight.summon")
local theme = require("limelight.theme")
local ui = require("limelight.ui")

local CONFIG_DIR = os.getenv("HOME") .. "/.config/limelight/"

local config
local mode
local globalKeys = {}
local modeKeys = { layout = {}, reading = {} }
local modeBindings = {}
local FOCUS_CHECK_SECONDS = 0.5
local focusTimer

local function hotkeys(list, value, fn)
  settings.eachKey(value, config.modifiers, function(mods, key)
    table.insert(list, hs.hotkey.new(mods, key, fn))
  end)
end

local function modeHotkeys(name, value, fn)
  settings.eachKey(value, config.modifiers, function(mods, key)
    table.insert(modeBindings, { mode = name, mods = mods, key = key, fn = fn })
  end)
end

-- Auto mode has no switch: the focused window picks what a key does.
local function focusMode()
  return reading.isOnStage(hs.window.focusedWindow()) and "reading" or "layout"
end

local function comboOf(mods, key)
  local sorted = { table.unpack(mods) }
  table.sort(sorted)
  return table.concat(sorted, "+") .. "+" .. key
end

-- One hotkey per combination: a key both modes use runs the focused mode's
-- action, a key only one mode uses runs it everywhere.
local function bindByFocus()
  local byCombo = {}
  for _, binding in ipairs(modeBindings) do
    local combo = comboOf(binding.mods, binding.key)
    byCombo[combo] = byCombo[combo] or { mods = binding.mods, key = binding.key }
    byCombo[combo][binding.mode] = binding.fn
  end
  for _, entry in pairs(byCombo) do
    table.insert(globalKeys, hs.hotkey.new(entry.mods, entry.key, function()
      local fn = entry[focusMode()] or entry.layout or entry.reading
      fn()
    end))
  end
end

local function bindByMode()
  for _, binding in ipairs(modeBindings) do
    table.insert(modeKeys[binding.mode], hs.hotkey.new(binding.mods, binding.key, binding.fn))
  end
end

-- The menu bar shows what the keys would do right now.
local function followFocus()
  focusTimer = hs.timer.doEvery(FOCUS_CHECK_SECONDS, function()
    local next = focusMode()
    if next ~= mode then
      mode = next
      ui.setMode(mode)
    end
  end)
end

local function setEnabled(list, enabled)
  for _, hotkey in ipairs(list) do
    if enabled then hotkey:enable() else hotkey:disable() end
  end
end

local MODE_KEY = "limelight.mode"

-- `resuming` is a restart picking up the remembered mode: no toast, and
-- reading mode comes back without moving any window.
local function setMode(next, resuming)
  if next == mode then return end
  if mode then setEnabled(modeKeys[mode], false) end
  if mode == "reading" then reading.leave() end
  summon.release()
  mode = next
  setEnabled(modeKeys[mode], true)
  hs.settings.set(MODE_KEY, mode)
  ui.setMode(mode)
  if resuming then
    if mode == "reading" then reading.resume() end
    return
  end
  ui.modeToast(mode)
  if mode == "reading" then reading.enter() end
end

local function toggleBind()
  local window = hs.window.focusedWindow()
  if not window then return end
  local bound, slot, index, cluster = clusters.toggleBind(window)
  if bound then
    ui.toast("Bound as window " .. index, index)
  else
    reading.forget(slot)
    ui.toast("Unbound", "unbound")
  end
  if config.mode == "auto" or mode == "reading" then reading.refresh(cluster) end
end

local function save()
  local cluster = reading.targetCluster()
  if not cluster then return ui.toast("No cluster on this screen") end
  if config.cluster_layout == "grid" then return ui.toast("Grid layout:", "grid", "nothing to save") end
  clusters.save(cluster, reading.isDisplaced)
  ui.toast("Cluster saved", "check")
end

function obj:start()
  hs.fs.mkdir(CONFIG_DIR)
  local configPath = CONFIG_DIR .. "config.lua"
  local overrides = hs.fs.attributes(configPath) and dofile(configPath) or {}
  config = settings.merge(settings.defaults, overrides)

  hs.window.animationDuration = 0
  clusters.load(CONFIG_DIR .. "clusters.json", config.cluster_layout)
  recovery.resolve()
  theme.setup(config.appearance)
  ui.setup(config, CONFIG_DIR, setMode)
  local isAuto = config.mode == "auto"
  reading.setup(config, not isAuto and function() setMode("layout") end or nil)
  claude.setup(reading.isEnlarged)

  hotkeys(globalKeys, config.keys.bind, toggleBind)
  hotkeys(globalKeys, config.keys.save, save)
  hotkeys(globalKeys, config.keys.focus_next, reading.cycleFocus)
  hotkeys(globalKeys, config.keys.claude_panels, claude.showPanels)

  for _, position in pairs(config.layout.positions) do
    modeHotkeys("layout", position.keys, function()
      layout.apply(position.frames, config.layout.tolerance)
    end)
  end

  for index = 1, 9 do
    modeHotkeys("reading", settings.numbered(config.keys.window, index), function()
      reading.toggleWindow(index)
    end)
  end
  modeHotkeys("layout", config.keys.summon, summon.pick)
  modeHotkeys("layout", config.keys.next_screen, layout.moveToNextScreen)
  modeHotkeys("reading", config.keys.next_screen, reading.moveClusterToNextScreen)
  modeHotkeys("reading", config.keys.navigate, reading.toggleNavigation)
  modeHotkeys("reading", config.keys.replace, reading.replaceWindow)
  modeHotkeys("reading", config.keys.companion, reading.search)
  modeHotkeys("reading", config.keys.layouts, reading.editLayouts)

  if isAuto then
    modeHotkeys("layout", config.keys.return_all, reading.bringForward)
    modeHotkeys("reading", config.keys.return_all, reading.returnAll)
    modeHotkeys("layout", config.keys.clusters, function() reading.pickCluster(reading.bringForward) end)
    modeHotkeys("reading", config.keys.clusters, function() reading.pickCluster(reading.returnAll) end)
    bindByFocus()
  else
    hotkeys(globalKeys, config.keys.toggle_mode, function()
      setMode(mode == "layout" and "reading" or "layout")
    end)
    modeHotkeys("reading", config.keys.return_all, reading.returnAll)
    bindByMode()
  end

  setEnabled(globalKeys, true)
  if isAuto then
    mode = focusMode()
    ui.setMode(mode)
    reading.resume()
    followFocus()
  else
    setMode(hs.settings.get(MODE_KEY) == "reading" and "reading" or "layout", true)
  end
  return self
end

return obj
