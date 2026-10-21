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

local function hotkeys(list, value, fn)
  settings.eachKey(value, config.modifiers, function(mods, key)
    table.insert(list, hs.hotkey.new(mods, key, fn))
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
  if mode == "reading" then reading.refresh(cluster) end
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
  reading.setup(config, function() setMode("layout") end)
  claude.setup(reading.isEnlarged)

  hotkeys(globalKeys, config.keys.toggle_mode, function()
    setMode(mode == "layout" and "reading" or "layout")
  end)
  hotkeys(globalKeys, config.keys.bind, toggleBind)
  hotkeys(globalKeys, config.keys.save, save)
  hotkeys(globalKeys, config.keys.focus_next, reading.cycleFocus)
  hotkeys(globalKeys, config.keys.next_screen, function()
    if mode == "reading" then reading.moveClusterToNextScreen() else layout.moveToNextScreen() end
  end)
  hotkeys(globalKeys, config.keys.claude_panels, claude.showPanels)

  for _, position in pairs(config.layout.positions) do
    hotkeys(modeKeys.layout, position.keys, function()
      layout.apply(position.frames, config.layout.tolerance)
    end)
  end

  for index = 1, 9 do
    hotkeys(modeKeys.reading, settings.numbered(config.keys.window, index), function()
      reading.toggleWindow(index)
    end)
  end
  hotkeys(modeKeys.layout, config.keys.summon, summon.pick)
  hotkeys(modeKeys.reading, config.keys.return_all, reading.returnAll)
  hotkeys(modeKeys.reading, config.keys.navigate, reading.toggleNavigation)
  hotkeys(modeKeys.reading, config.keys.replace, reading.replaceWindow)
  hotkeys(modeKeys.reading, config.keys.companion, reading.search)
  hotkeys(modeKeys.reading, config.keys.layouts, reading.editLayouts)

  setEnabled(globalKeys, true)
  setMode(hs.settings.get(MODE_KEY) == "reading" and "reading" or "layout", true)
  return self
end

return obj
