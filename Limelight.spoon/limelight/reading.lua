local claude = require("limelight.claude")
local clusters = require("limelight.clusters")
local commands = require("limelight.commands")
local picker = require("limelight.picker")
local radial = require("limelight.radial")
local recovery = require("limelight.recovery")
local settings = require("limelight.settings")
local stage = require("limelight.stage")
local switcher = require("limelight.switcher")
local ui = require("limelight.ui")

local reading = {}

local config
local onLayoutMode
local selected -- the cluster window the command bar acts on
local enlarged = {} -- screen UUID -> slot
local steps = {} -- screen UUID -> position in the enlarged slot's layout cycle
local homes = {} -- companion window ID -> { window, frame, owner } while on stage
local behind = {} -- screen UUID -> true while that cluster is behind the other windows
local badgeTimer
local closeWatcher
-- hs.window.filter would announce closed windows and focus changes but takes
-- seconds to start, so both are checked on this interval while the clusters
-- are watched (reading mode, or always in auto mode).
local CLOSE_CHECK_SECONDS = 1
-- An app that quits, alone or in a shutdown, closes its windows one by one
-- while it still lists the rest; a window counts as closed only after it has
-- been missing this long with its app still running.
local CLOSE_GRACE_SECONDS = 5
-- A cancelled shutdown sends no event, so the check resumes on its own.
local POWER_OFF_PAUSE_SECONDS = 60
-- Longest wait for macOS to finish switching to the cluster's Space.
local SPACE_SWITCH_SECONDS = 2
local spaceTimer
local missingSince = setmetatable({}, { __mode = "k" }) -- slot -> time first seen closed
local powerWatcher
local powerOffTimer
local navigation
local replacing -- { cluster, timer } while waiting for the number to replace
local modal
local replaceModal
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

-- Points of slack before a window counts as out of its frame; apps round
-- their sizes, so an exact match would move windows that are already there.
local IN_PLACE_TOLERANCE = 4

local function isInPlace(window, frame)
  local current = window:frame()
  return math.abs(current.x - frame.x) <= IN_PLACE_TOLERANCE
    and math.abs(current.y - frame.y) <= IN_PLACE_TOLERANCE
    and math.abs(current.w - frame.w) <= IN_PLACE_TOLERANCE
    and math.abs(current.h - frame.h) <= IN_PLACE_TOLERANCE
end

local function place(slot)
  if slot.window and not isInPlace(slot.window, slot.frame) then
    slot.window:setFrame(slot.frame)
    claude.applyLayout(slot)
  end
end

local function show(slot, frame)
  slot.window:setFrame(frame)
  slot.window:focus()
end

-- A closed window answers with an empty frame and setFrame() raises on it,
-- which would stop every other companion from going home.
local function sendCompanionsHome(slot)
  for id, home in pairs(homes) do
    if home.owner == slot then
      if home.window:isStandard() then home.window:setFrame(home.frame) end
      homes[id] = nil
    end
  end
end

-- Companions are remembered for as long as their window stays open.
local function liveCompanions(slot)
  local live = {}
  for _, window in ipairs(slot.companions or {}) do
    if window:isStandard() and window:isVisible() then table.insert(live, window) end
  end
  slot.companions = live
  return live
end

-- The slot's chosen layouts in catalog order, minus the ones that need a
-- companion while it has none.
local function cycleOf(slot)
  local wanted = {}
  for _, id in ipairs(slot.cycle or config.stage.default_cycle) do wanted[id] = true end
  local hasCompanions = #liveCompanions(slot) > 0
  local cycle = {}
  for _, layout in ipairs(config.stage.layouts) do
    if wanted[layout.id] and (hasCompanions or not layout.side) then table.insert(cycle, layout) end
  end
  if #cycle == 0 then cycle = { stage.FULL } end
  return cycle
end

local function stageLayout(cluster, slot, layout)
  local companions = layout.side and liveCompanions(slot) or {}
  if #companions == 0 then sendCompanionsHome(slot) end
  local mainFrame, sideFrames = stage.frames(layout, zone(cluster), #companions)
  for index, window in ipairs(companions) do
    homes[window:id()] = homes[window:id()] or { window = window, frame = window:frame(), owner = slot }
    window:setFrame(sideFrames[index])
    window:focus()
  end
  show(slot, mainFrame)
  claude.applyLayout(slot)
end

-- Cleared before place() so the slot gets its grid panel layout.
local function returnEnlarged(cluster)
  local slot = enlarged[cluster.screenID]
  enlarged[cluster.screenID] = nil
  steps[cluster.screenID] = nil
  if slot then
    sendCompanionsHome(slot)
    place(slot)
  end
end

local function enlarge(cluster, slot)
  local previous = enlarged[cluster.screenID]
  enlarged[cluster.screenID] = slot
  steps[cluster.screenID] = 1
  stageLayout(cluster, slot, cycleOf(slot)[1])
  -- after the new window is on top, so the old one shrinks out of sight
  if previous and previous ~= slot then
    sendCompanionsHome(previous)
    place(previous)
  end
end

local function advance(cluster)
  local slot = enlarged[cluster.screenID]
  local cycle = cycleOf(slot)
  -- a single layout leaves nothing to cycle through, so the key toggles
  if #cycle == 1 then return returnEnlarged(cluster) end
  steps[cluster.screenID] = steps[cluster.screenID] % #cycle + 1
  stageLayout(cluster, slot, cycle[steps[cluster.screenID]])
end

-- Whether the topmost windows on the cluster's screen are all cluster windows.
local function isOnTop(cluster)
  local members = {}
  local count = 0
  for _, slot in ipairs(cluster.slots) do
    if slot.window then
      members[slot.window:id()] = true
      count = count + 1
    end
  end
  local seen = 0
  for _, window in ipairs(hs.window.orderedWindows()) do
    if seen == count then break end
    if window:isStandard() and window:screen():getUUID() == cluster.screenID then
      if not members[window:id()] then return false end
      seen = seen + 1
    end
  end
  return true
end

-- Raising every slot window brings the cluster back on top of windows that
-- were moved over it while away; when it already is, nothing gets focused,
-- so going in and out of reading mode does not flick through the windows.
local function restore(cluster)
  for _, slot in ipairs(cluster.slots) do place(slot) end
  if isOnTop(cluster) then return end
  local focused = hs.window.focusedWindow()
  for _, slot in ipairs(cluster.slots) do
    if slot.window then slot.window:focus() end
  end
  if focused and clusters.slotOf(focused) then focused:focus() end
end

-- macOS has no call to lower a window, so the other windows on the screen
-- are raised over the cluster instead, back to front to keep their order.
local function sendBehind(cluster)
  local screenID = cluster.screenID
  local members = {}
  for _, slot in ipairs(cluster.slots) do
    if slot.window then members[slot.window:id()] = true end
  end
  local others = {}
  for _, window in ipairs(hs.window.orderedWindows()) do
    if window:isStandard() and not members[window:id()] and window:screen():getUUID() == screenID then
      table.insert(others, window)
    end
  end
  for index = #others, 1, -1 do others[index]:focus() end
  return #others > 0
end

local function drawOverlays()
  local entries = {}
  for index, slot in ipairs(navigation.cluster.slots) do
    if slot.window then
      table.insert(entries, { index = index, frame = slot.window:frame(), highlighted = index == navigation.index })
    end
  end
  ui.showOverlays(clusters.screenOf(navigation.cluster), entries)
end

local function stopNavigation(cancelPreview)
  if not navigation then return end
  local nav = navigation
  navigation = nil
  modal:exit()
  nav.timer:stop()
  if clickTap then clickTap:stop() end
  ui.hideOverlays()
  ui.setCapturing(false)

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
  ui.setCapturing(true)
  drawOverlays()
end

local function companionChoices(slot)
  local isCompanion = {}
  for _, window in ipairs(liveCompanions(slot)) do isCompanion[window:id()] = true end
  local choices = {}
  local byID = {}
  for _, window in ipairs(hs.window.orderedWindows()) do
    if window:isStandard() and window:id() ~= slot.window:id() then
      local companion = isCompanion[window:id()] == true
      byID[window:id()] = window
      table.insert(choices, {
        windowID = window:id(),
        companion = companion,
        pickLabel = companion and "Remove companion" or nil,
      })
    end
  end
  return choices, byID
end

local function firstCompanionLayout(cycle)
  for index, layout in ipairs(cycle) do
    if layout.side then return layout, index end
  end
  for _, layout in ipairs(config.stage.layouts) do
    if layout.side then return layout end
  end
end

local function toggleCompanion(cluster, slot, window)
  local companions = liveCompanions(slot)
  for index, companion in ipairs(companions) do
    if companion:id() == window:id() then
      table.remove(companions, index)
      local home = homes[window:id()]
      if home then window:setFrame(home.frame) end
      homes[window:id()] = nil
      local cycle = cycleOf(slot)
      steps[cluster.screenID] = math.min(steps[cluster.screenID], #cycle)
      return stageLayout(cluster, slot, cycle[steps[cluster.screenID]])
    end
  end

  table.insert(companions, window)
  local layout, index = firstCompanionLayout(cycleOf(slot))
  steps[cluster.screenID] = index or steps[cluster.screenID]
  stageLayout(cluster, slot, layout)
end

local function stopReplacing()
  if not replacing then return end
  replacing.timer:stop()
  replacing = nil
  replaceModal:exit()
  ui.hideOverlays()
  ui.setCapturing(false)
end

local function replaceSlot(index)
  local cluster = replacing.cluster
  stopReplacing()
  local slot = cluster.slots[index]
  if not slot then return ui.toast("No window " .. index) end
  local taken = clusters.takenWindowIDs()
  local choices = {}
  local byID = {}
  -- the other cluster windows come first; picking one swaps the two cells
  for other, member in ipairs(cluster.slots) do
    if other ~= index and member.window then
      byID[member.window:id()] = member.window
      table.insert(choices, { windowID = member.window:id(), swap = other, pickLabel = "Swap with window " .. other })
    end
  end
  for _, window in ipairs(hs.window.orderedWindows()) do
    if window:isStandard() and not taken[window:id()] then
      byID[window:id()] = window
      table.insert(choices, { windowID = window:id() })
    end
  end
  picker.show({
    choices = choices,
    windowsByID = byID,
    placeholder = "Search windows",
    context = { text = "Replace", quote = slot.title, rest = "(window " .. index .. ")" },
    pickLabel = "Replace window " .. index,
    cancelLabel = "close",
    onChoice = function(choice)
      if not choice then return end
      local current = enlarged[cluster.screenID]
      if current == slot or (choice.swap and current == cluster.slots[choice.swap]) then returnEnlarged(cluster) end
      if choice.swap then
        clusters.swap(cluster, index, choice.swap)
        place(cluster.slots[index])
        place(cluster.slots[choice.swap])
        cluster.slots[index].window:focus()
        return
      end
      clusters.replace(slot, byID[choice.windowID])
      place(slot)
      slot.window:focus()
    end,
  })
end

-- None while navigation or replace draw their own badges, and none for a
-- cluster behind other windows or whose window is enlarged.
local function badgeEntries()
  if navigation or replacing then return {} end
  local focused = hs.window.focusedWindow()
  local focusedID = focused and focused:id()
  local entries = {}
  for _, cluster in ipairs(clusters.active()) do
    if not enlarged[cluster.screenID] and not behind[cluster.screenID] then
      local area = zone(cluster)
      for index, slot in ipairs(cluster.slots) do
        if slot.window then
          table.insert(entries, { index = index, frame = slot.window:frame(), area = area, focused = slot.window:id() == focusedID })
        end
      end
    end
  end
  return entries
end

local function stopBadges()
  if badgeTimer then badgeTimer:stop() end
  badgeTimer = nil
  ui.hideCornerBadges()
end

-- On screen just long enough to read which number is which window.
local function flashBadges()
  if config.badge_seconds <= 0 then return end
  stopBadges()
  ui.showCornerBadges(badgeEntries())
  badgeTimer = hs.timer.doAfter(config.badge_seconds, function()
    badgeTimer = nil
    ui.hideCornerBadges(true)
  end)
end

-- Closed means the app still lists its windows and this one is gone (see
-- clusters.lookup); a quit or silent app keeps its slots.
local function isClosed(slot, isImmediate)
  if not slot.window or slot.window:isStandard() or clusters.lookup(slot) ~= "closed" then
    missingSince[slot] = nil
    return false
  end
  if isImmediate then return true end
  local now = hs.timer.secondsSinceEpoch()
  missingSince[slot] = missingSince[slot] or now
  return now - missingSince[slot] >= CLOSE_GRACE_SECONDS
end

local function rememberSelection()
  local focused = hs.window.focusedWindow()
  if not focused then return end
  local _, slot = clusters.slotOf(focused)
  if slot then selected = slot end
end

local function dropClosedWindows(isImmediate)
  for _, cluster in ipairs(clusters.active()) do
    local closed = {}
    for _, slot in ipairs(cluster.slots) do
      if isClosed(slot, isImmediate) then table.insert(closed, slot) end
    end
    if #closed > 0 then
      for _, slot in ipairs(closed) do
        reading.forget(slot)
        clusters.removeSlot(cluster, slot)
      end
      reading.refresh(cluster)
      flashBadges()
    end
  end
end

local function watchClosedWindows()
  if closeWatcher then closeWatcher:stop() end
  closeWatcher = hs.timer.doEvery(CLOSE_CHECK_SECONDS, function()
    rememberSelection()
    dropClosedWindows()
  end)
end

local function pauseOnPowerOff(event)
  if event ~= hs.caffeinate.watcher.systemWillPowerOff or not closeWatcher then return end
  closeWatcher:stop()
  powerOffTimer = hs.timer.doAfter(POWER_OFF_PAUSE_SECONDS, function()
    if closeWatcher then closeWatcher:start() end
  end)
end

function reading.setup(userConfig, switchToLayout)
  config = userConfig
  onLayoutMode = switchToLayout
  powerWatcher = hs.caffeinate.watcher.new(pauseOnPowerOff):start()
  radial.setup(config)
  picker.setup()
  commands.setup()
  switcher.setup()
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

  replaceModal = hs.hotkey.modal.new()
  for index = 1, 9 do
    settings.eachKey(settings.numbered(keys.jump, index), mods, function(m, key)
      replaceModal:bind(m, key, function() replaceSlot(index) end)
    end)
  end
  settings.eachKey(keys.cancel, mods, function(m, key) replaceModal:bind(m, key, stopReplacing) end)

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
    for _, slot in pairs(enlarged) do sendCompanionsHome(slot) end
    enlarged = {}
    steps = {}
    behind = {}
    for _, cluster in ipairs(clusters.active()) do
      clusters.arrange(cluster)
      restore(cluster)
    end
    flashBadges()
    watchClosedWindows()
  end
  local unresolved = recovery.resolve()
  if #unresolved > 0 then recovery.reassign(unresolved, finish) else finish() end
end

function reading.toggleNavigation()
  stopBadges()
  if navigation then return stopNavigation(true) end
  local cluster = reading.targetCluster()
  if not cluster then return ui.toast("No cluster on this screen") end
  startNavigation(cluster)
end

--- Shows the cluster's window numbers and waits for one; the window search
--- then picks the window that takes that slot, in the same grid cell.
function reading.replaceWindow()
  stopBadges()
  if replacing then return stopReplacing() end
  stopNavigation(true)
  local cluster = reading.targetCluster()
  if not cluster or #cluster.slots == 0 then return ui.toast("No cluster on this screen") end
  replacing = {
    cluster = cluster,
    timer = hs.timer.delayed.new(config.navigation.timeout_seconds, stopReplacing),
  }
  replaceModal:enter()
  replacing.timer:start()
  ui.setCapturing(true)
  local entries = {}
  for index, slot in ipairs(cluster.slots) do
    if slot.window then table.insert(entries, { index = index, frame = slot.window:frame() }) end
  end
  ui.showOverlays(clusters.screenOf(cluster), entries, {
    title = "Replace",
    groups = {
      { keys = { "1–" .. #cluster.slots }, text = "pick window" },
      { keys = { settings.keyLabel(config.navigation.keys.cancel) }, text = "cancel" },
    },
  })
end

function reading.resume()
  watchClosedWindows()
end

function reading.leave()
  if closeWatcher then closeWatcher:stop() end
  closeWatcher = nil
  stopBadges()
  stopReplacing()
  stopNavigation(true)
end

function reading.toggleWindow(index)
  stopBadges()
  stopNavigation(true)
  local cluster = reading.targetCluster()
  local slot = cluster and cluster.slots[index]
  if not slot then return ui.toast("No window " .. index) end
  if not slot.window then return ui.toast("Window " .. index .. " is not open") end
  behind[cluster.screenID] = nil
  if enlarged[cluster.screenID] == slot then advance(cluster) else enlarge(cluster, slot) end
end

function reading.hide(cluster)
  if not sendBehind(cluster) then return ui.toast("No other windows to bring forward") end
  behind[cluster.screenID] = true
  ui.toast("Cluster sent behind")
end

local function returnCluster(cluster)
  behind[cluster.screenID] = nil
  returnEnlarged(cluster)
  -- companions were focused last, so without restore() they would stay on
  -- top of the cluster after going back to their own frames
  restore(cluster)
  flashBadges()
end

-- Steps the target cluster through three states: windows back in place and
-- on top, then behind everything else, then on top again. Other clusters
-- stay as they are.
function reading.returnAll()
  stopBadges()
  stopNavigation(true)
  local cluster = reading.targetCluster()
  if not cluster then return ui.toast("No cluster on this screen") end
  if not enlarged[cluster.screenID] and not behind[cluster.screenID] then return reading.hide(cluster) end
  returnCluster(cluster)
end

local function slotCommand(slot, index, fields)
  fields.index = index
  fields.window = slot.window
  fields.title = slot.window and slot.window:title() or slot.title
  fields.bundleID = slot.bundleID
  return fields
end

-- The focused cluster window, or else the one focused last: the command bar
-- takes focus itself, and Hyper+Tab or a click picks the window it acts on.
local function selectedSlot(cluster)
  local focused = hs.window.focusedWindow()
  if focused then
    local owner, slot = clusters.slotOf(focused)
    if owner == cluster then selected = slot end
  end
  for index, slot in ipairs(cluster.slots) do
    if slot == selected and slot.window then return slot, index end
  end
end

local function openCommands(cluster)
  local slot, index = selectedSlot(cluster)
  local list = {}
  if slot then
    table.insert(list, slotCommand(slot, index, {
      kind = "enlarge",
      name = "Enlarge",
      label = "Enlarge",
      run = function()
        behind[cluster.screenID] = nil
        enlarge(cluster, slot)
      end,
    }))
    table.insert(list, slotCommand(slot, index, {
      kind = "close",
      name = "Close",
      label = "Close window",
      -- an app that asks to save first keeps the window open, and then
      -- the slot stays
      run = function()
        slot.window:close()
        dropClosedWindows(true)
      end,
    }))
    table.insert(list, slotCommand(slot, index, {
      kind = "remove",
      name = "Remove from cluster",
      label = "Unbind",
      run = function()
        clusters.removeSlot(cluster, slot)
        reading.forget(slot)
        reading.refresh(cluster)
        ui.toast("Unbound", "unbound")
        flashBadges()
      end,
    }))
  end
  if behind[cluster.screenID] then
    table.insert(list, {
      kind = "forward",
      name = "Bring cluster forward",
      label = "Bring forward",
      description = "Raise the cluster windows over everything else",
      run = function() returnCluster(cluster) end,
    })
  else
    table.insert(list, {
      kind = "behind",
      name = "Send cluster behind",
      label = "Send behind",
      description = "Raise the other windows on this screen over the cluster",
      run = function() reading.hide(cluster) end,
    })
  end
  if onLayoutMode then
    table.insert(list, {
      kind = "layout",
      name = "Switch to layout mode",
      label = "Switch mode",
      description = "Leave reading mode; the windows stay where they are",
      run = onLayoutMode,
    })
  end
  commands.show(list, clusters.screenOf(cluster))
end

-- The Space on the cluster's screen that holds most of its windows.
local function spaceOf(cluster)
  local onScreen = {}
  for _, space in ipairs(hs.spaces.spacesForScreen(cluster.screenID) or {}) do onScreen[space] = 0 end
  local best
  for _, slot in ipairs(cluster.slots) do
    for _, space in ipairs(slot.windowID and hs.spaces.windowSpaces(slot.windowID) or {}) do
      if onScreen[space] then
        onScreen[space] = onScreen[space] + 1
        if not best or onScreen[space] > onScreen[best] then best = space end
      end
    end
  end
  return best
end

-- Accessibility only reaches windows on the current Space, so the cluster's
-- Space has to be in view before its windows can be placed and focused.
local function showSpace(cluster, onShown)
  local screen = clusters.screenOf(cluster)
  local space = spaceOf(cluster)
  if not space or hs.spaces.activeSpaceOnScreen(screen) == space then return onShown() end
  hs.spaces.gotoSpace(space)
  local deadline = hs.timer.secondsSinceEpoch() + SPACE_SWITCH_SECONDS
  spaceTimer = hs.timer.waitUntil(function()
    return hs.spaces.activeSpaceOnScreen(screen) == space or hs.timer.secondsSinceEpoch() > deadline
  end, onShown, 0.1)
end

-- Auto mode, focus away from the stage: shows the Space `target` (or else
-- the target cluster) is on, puts it back over the other windows, an enlarged
-- window with its companions, and focuses that enlarged window, or else the
-- selected one. Other clusters stay as they are. With no cluster on this screen,
-- the only cluster there is stands in.
function reading.bringForward(target)
  stopBadges()
  stopNavigation(true)
  target = target or reading.targetCluster()
  if not target then
    local active = clusters.active()
    if #active ~= 1 then return ui.toast("No cluster on this screen") end
    target = active[1]
  end
  local function finish()
    behind[target.screenID] = nil
    local reader = enlarged[target.screenID]
    if reader then
      local cycle = cycleOf(reader)
      steps[target.screenID] = math.min(steps[target.screenID], #cycle)
      stageLayout(target, reader, cycle[steps[target.screenID]])
    else
      clusters.arrange(target)
      restore(target)
    end
    local slot = reader or selectedSlot(target)
    if not slot then
      for _, member in ipairs(target.slots) do
        if member.window then
          slot = member
          break
        end
      end
    end
    if slot then slot.window:focus() end
    flashBadges()
  end
  showSpace(target, function()
    local unresolved = recovery.resolve()
    if #unresolved > 0 then recovery.reassign(unresolved, finish) else finish() end
  end)
end

-- In view: on its screen's current Space, not sent behind, and over the other
-- windows there.
local function isShown(cluster)
  local screen = clusters.screenOf(cluster)
  if not screen or behind[cluster.screenID] then return false end
  local space = spaceOf(cluster)
  if space and hs.spaces.activeSpaceOnScreen(screen) ~= space then return false end
  return isOnTop(cluster)
end

-- With two or more clusters on screen, the switcher toggles the one picked:
-- a cluster in view is hidden, any other is brought forward and focused.
-- Pressed again, it closes the switcher. With fewer there is nothing to
-- choose and `fallback` runs.
function reading.pickCluster(fallback)
  if switcher.isOpen() then return switcher.close() end
  if #clusters.active() < 2 then return fallback() end
  stopBadges()
  stopNavigation(true)
  -- measured before the switcher takes focus
  local shown = {}
  for _, cluster in ipairs(clusters.active()) do shown[cluster] = isShown(cluster) end
  switcher.show({
    isShown = function(cluster) return shown[cluster] == true end,
    onPick = function(cluster)
      if shown[cluster] then reading.hide(cluster) else reading.bringForward(cluster) end
    end,
  })
end

local function pickCompanion(cluster, reader)
  local choices, byID = companionChoices(reader)
  picker.show({
    choices = choices,
    windowsByID = byID,
    placeholder = "Search windows",
    context = { text = "Companion for", title = reader.window:title(), bundleID = reader.bundleID },
    pickLabel = "Add as companion",
    cancelLabel = "close",
    onChoice = function(choice)
      if choice then toggleCompanion(cluster, reader, byID[choice.windowID]) end
    end,
  })
end

-- The companion search while a window is enlarged on the cluster's screen,
-- the command bar while its grid is in view.
function reading.search()
  stopBadges()
  stopNavigation(true)
  local cluster = reading.targetCluster()
  if not cluster then return ui.toast("No cluster on this screen") end
  local reader = enlarged[cluster.screenID]
  if reader then pickCompanion(cluster, reader) else openCommands(cluster) end
end

-- The enlarged window plus the companions currently shown beside it.
-- The windows Hyper+Tab moves through: the enlarged window and the companions
-- on screen with it, or every cluster window (in number order) when nothing is
-- enlarged.
local function focusRing()
  local cluster = reading.targetCluster()
  if not cluster then return {} end
  local slot = enlarged[cluster.screenID]
  if not slot then
    local ring = {}
    for _, member in ipairs(cluster.slots) do
      if member.window then table.insert(ring, member.window) end
    end
    return ring
  end
  local ring = { slot.window }
  for _, window in ipairs(liveCompanions(slot)) do
    if homes[window:id()] then table.insert(ring, window) end
  end
  return ring
end

function reading.moveClusterToNextScreen()
  stopBadges()
  stopNavigation(true)
  local cluster = reading.targetCluster()
  if not cluster then return ui.toast("No cluster on this screen") end
  local screen = clusters.screenOf(cluster)
  local target = screen:next()
  if target:getUUID() == screen:getUUID() then return ui.toast("Only one monitor") end
  returnEnlarged(cluster)
  local waiting = clusters.forScreen(target)
  if waiting then returnEnlarged(waiting) end
  local other = clusters.moveToScreen(cluster, target)
  restore(cluster)
  if other then restore(other) end
  flashBadges()
end

function reading.cycleFocus()
  local ring = focusRing()
  if #ring < 2 then return ui.toast("Nothing else to focus") end
  local focused = hs.window.focusedWindow()
  local nextIndex = 1
  for index, window in ipairs(ring) do
    if focused and window:id() == focused:id() then nextIndex = index % #ring + 1 end
  end
  local window = ring[nextIndex]
  window:focus()
  ui.flash(window:frame(), nextIndex, #ring, window:title())
end

function reading.editLayouts()
  stopBadges()
  if radial.isOpen() then return radial.close() end
  stopNavigation(true)
  local cluster = reading.targetCluster()
  local slot = cluster and enlarged[cluster.screenID]
  if not slot then
    local focused = hs.window.focusedWindow()
    if focused then cluster, slot = clusters.slotOf(focused) end
  end
  if not slot then return ui.toast("Enlarge or focus a cluster window first") end
  radial.show({
    layouts = config.stage.layouts,
    selected = slot.cycle or config.stage.default_cycle,
    title = slot.title,
    bundleID = slot.bundleID,
    companions = #liveCompanions(slot),
    screen = clusters.screenOf(cluster) or hs.screen.mainScreen(),
    onChange = function(cycle)
      slot.cycle = cycle
      clusters.persist()
    end,
  })
end

-- A cluster window, or a companion shown beside an enlarged one. With no
-- focused window the cluster keys are the only ones that can do anything.
function reading.isOnStage(window)
  if not window then return true end
  return clusters.slotOf(window) ~= nil or homes[window:id()] ~= nil
end

function reading.isEnlarged(slot)
  for _, candidate in pairs(enlarged) do
    if candidate == slot then return true end
  end
  return false
end

-- Slots whose window is away from its saved frame on purpose; saving skips them.
function reading.isDisplaced(slot)
  if reading.isEnlarged(slot) then return true end
  if navigation and navigation.index and navigation.cluster.slots[navigation.index] == slot then return true end
  return slot.window ~= nil and homes[slot.window:id()] ~= nil
end

-- Puts the cluster's windows back after its membership changed, leaving
-- the enlarged or docked one where it is.
function reading.refresh(cluster)
  for _, slot in ipairs(cluster.slots) do
    if not reading.isDisplaced(slot) then place(slot) end
  end
end

function reading.forget(slot)
  sendCompanionsHome(slot)
  for screenID, candidate in pairs(enlarged) do
    if candidate == slot then
      enlarged[screenID] = nil
      steps[screenID] = nil
    end
  end
end

return reading
