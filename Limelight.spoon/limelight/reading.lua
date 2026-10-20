local clusters = require("limelight.clusters")
local picker = require("limelight.picker")
local recovery = require("limelight.recovery")
local settings = require("limelight.settings")
local ui = require("limelight.ui")

local reading = {}

local config
local enlarged = {} -- screen UUID -> slot
local split
local navigation
local modal
local clickTap
local pendingClick

local function zone(cluster)
  return clusters.screenOf(cluster):frame()
end

local function centered(area, ratio)
  return {
    x = area.x + area.w * (1 - ratio) / 2,
    y = area.y + area.h * (1 - ratio) / 2,
    w = area.w * ratio,
    h = area.h * ratio,
  }
end

local function place(slot)
  if slot.window then slot.window:setFrame(slot.frame) end
end

local function show(slot, frame)
  slot.window:setFrame(frame)
  slot.window:focus()
end

local function dismissSplit(restoreReader)
  if not split then return end
  split.docked:setFrame(split.dockedFrame)
  if restoreReader then show(split.reader, zone(split.cluster)) end
  split = nil
end

local function returnEnlarged(cluster)
  if split and split.cluster == cluster then dismissSplit(false) end
  local slot = enlarged[cluster.screenID]
  if slot then place(slot) end
  enlarged[cluster.screenID] = nil
end

local function enlarge(cluster, slot)
  returnEnlarged(cluster)
  enlarged[cluster.screenID] = slot
  show(slot, zone(cluster))
end

-- Raising every slot window brings the cluster back on top of windows that
-- were moved over it while away.
local function restore(cluster)
  local focused = hs.window.focusedWindow()
  for _, slot in ipairs(cluster.slots) do
    if slot.window then
      place(slot)
      slot.window:focus()
    end
  end
  if focused and clusters.slotOf(focused) then focused:focus() end
end

local function drawOverlays()
  local entries = {}
  for index, slot in ipairs(navigation.cluster.slots) do
    if slot.window then
      table.insert(entries, { index = index, frame = slot.window:frame(), highlighted = index == navigation.index })
    end
  end
  ui.showOverlays(entries)
end

local function stopNavigation(cancelPreview)
  if not navigation then return end
  local nav = navigation
  navigation = nil
  modal:exit()
  nav.timer:stop()
  if clickTap then clickTap:stop() end
  ui.hideOverlays()

  local slot = nav.index and nav.cluster.slots[nav.index]
  if not slot then return end
  if cancelPreview then place(slot) else enlarge(nav.cluster, slot) end
end

local function highlight(index)
  local slot = navigation.cluster.slots[index]
  if not (slot and slot.window) then return end
  if navigation.index then place(navigation.cluster.slots[navigation.index]) end
  navigation.index = index
  show(slot, centered(zone(navigation.cluster), config.navigation.preview_ratio))
  navigation.timer:start()
  drawOverlays()
end

local function step(delta)
  local count = #navigation.cluster.slots
  local current = navigation.index or (delta > 0 and 0 or 1)
  highlight((current - 1 + delta) % count + 1)
end

local function startNavigation(cluster)
  if not cluster or #cluster.slots == 0 then return end
  navigation = {
    cluster = cluster,
    timer = hs.timer.delayed.new(config.navigation.timeout_seconds, function() stopNavigation(true) end),
  }
  modal:enter()
  navigation.timer:start()
  if clickTap then clickTap:start() end
  drawOverlays()
end

local function windowChoices(excluded)
  local choices = {}
  local byID = {}
  for _, window in ipairs(hs.window.orderedWindows()) do
    if window:isStandard() and window:id() ~= excluded:id() then
      local bundleID = clusters.bundleOf(window)
      byID[window:id()] = window
      table.insert(choices, {
        text = window:application():name(),
        subText = window:title() .. "  ·  " .. window:screen():name(),
        image = bundleID and hs.image.imageFromAppBundle(bundleID),
        windowID = window:id(),
      })
    end
  end
  return choices, byID
end

local function dock(cluster, reader, docked)
  local area = zone(cluster)
  local readerWidth = area.w * config.split_ratio
  split = { cluster = cluster, reader = reader, docked = docked, dockedFrame = docked:frame() }
  reader.window:setFrame({ x = area.x, y = area.y, w = readerWidth, h = area.h })
  docked:setFrame({ x = area.x + readerWidth, y = area.y, w = area.w - readerWidth, h = area.h })
  docked:focus()
end

function reading.setup(userConfig)
  config = userConfig
  local keys = config.navigation.keys
  local mods = config.modifiers
  modal = hs.hotkey.modal.new()
  local function bind(value, fn)
    settings.eachKey(value, mods, function(m, key) modal:bind(m, key, fn) end)
  end
  bind(keys.previous, function() step(-1) end)
  bind(keys.next, function() step(1) end)
  bind(keys.confirm, function() stopNavigation(false) end)
  bind(keys.cancel, function() stopNavigation(true) end)
  for index = 1, 9 do
    bind(settings.numbered(keys.jump, index), function() highlight(index) end)
  end

  if config.navigation.confirm_on_click then
    clickTap = hs.eventtap.new({ hs.eventtap.event.types.leftMouseDown }, function()
      -- moving windows from inside the tap would stall the click itself
      pendingClick = hs.timer.doAfter(0, function() stopNavigation(false) end)
      return false
    end)
  end
end

function reading.targetCluster()
  local screen
  if config.cluster_target == "mouse" then
    screen = hs.mouse.getCurrentScreen()
  else
    local focused = hs.window.focusedWindow()
    screen = focused and focused:screen() or hs.screen.mainScreen()
  end
  return clusters.forScreen(screen)
end

function reading.enter()
  local function finish()
    dismissSplit(false)
    enlarged = {}
    for _, cluster in ipairs(clusters.active()) do
      clusters.arrange(cluster)
      restore(cluster)
    end
    startNavigation(reading.targetCluster())
  end
  local unresolved = recovery.resolve()
  if #unresolved > 0 then recovery.reassign(unresolved, finish) else finish() end
end

function reading.leave()
  stopNavigation(true)
end

function reading.toggleWindow(index)
  stopNavigation(true)
  local cluster = reading.targetCluster()
  local slot = cluster and cluster.slots[index]
  if not slot then return ui.toast("No window " .. index) end
  if not slot.window then return ui.toast("Window " .. index .. " is not open") end
  if enlarged[cluster.screenID] == slot then returnEnlarged(cluster) else enlarge(cluster, slot) end
end

function reading.returnAll()
  stopNavigation(true)
  -- the docked window was focused last, so without restore() it would stay
  -- on top of the cluster after going back to its own frame
  dismissSplit(false)
  for _, cluster in ipairs(clusters.active()) do restore(cluster) end
  enlarged = {}
end

function reading.toggleSplit()
  if split then return dismissSplit(true) end
  local cluster = reading.targetCluster()
  local reader = cluster and enlarged[cluster.screenID]
  if not reader then return ui.toast("Enlarge a window first") end
  local choices, byID = windowChoices(reader.window)
  picker.show({
    choices = choices,
    windowsByID = byID,
    placeholder = "Window to dock beside the reading window",
    onChoice = function(choice)
      if choice then dock(cluster, reader, byID[choice.windowID]) end
    end,
  })
end

-- Slots whose window is away from its saved frame on purpose; saving skips them.
function reading.isDisplaced(slot)
  for _, candidate in pairs(enlarged) do
    if candidate == slot then return true end
  end
  if navigation and navigation.index and navigation.cluster.slots[navigation.index] == slot then return true end
  return split ~= nil and slot.window ~= nil and split.docked:id() == slot.window:id()
end

-- Puts the cluster's windows back after its membership changed, leaving
-- the enlarged or docked one where it is.
function reading.refresh(cluster)
  for _, slot in ipairs(cluster.slots) do
    if not reading.isDisplaced(slot) then place(slot) end
  end
end

function reading.forget(slot)
  if split and split.reader == slot then dismissSplit(false) end
  for screenID, candidate in pairs(enlarged) do
    if candidate == slot then enlarged[screenID] = nil end
  end
end

return reading
