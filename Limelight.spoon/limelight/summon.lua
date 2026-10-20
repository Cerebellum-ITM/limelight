local clusters = require("limelight.clusters")
local picker = require("limelight.picker")

local summon = {}

-- hs.window.filter needs seconds to index every app, so the window's focus is
-- polled instead while it is away from home.
local POLL_SECONDS = 0.3

local away -- { window, frame } of the window brought from another screen
local poller

--- Sends the window brought over back to the frame and screen it came from.
function summon.release()
  if poller then poller:stop() end
  poller = nil
  if not away then return end
  local home = away
  away = nil
  if home.window:isVisible() then home.window:setFrame(home.frame) end
end

-- Hammerspoon's own panels (the search) take focus for a moment; only another
-- app's window counts as leaving.
local function watchFocus()
  poller = hs.timer.doEvery(POLL_SECONDS, function()
    if not away.window:isVisible() then
      away = nil
      poller:stop()
      return
    end
    local focused = hs.window.focusedWindow()
    if focused and focused:id() ~= away.window:id() and clusters.bundleOf(focused) ~= hs.processInfo.bundleID then
      summon.release()
    end
  end)
end

local function bring(window, screen)
  summon.release()
  if window:screen():getUUID() ~= screen:getUUID() then
    away = { window = window, frame = window:frame() }
    window:moveToScreen(screen, false, true)
    watchFocus()
  end
  window:focus()
end

--- Opens the window search over every window; the chosen one comes to the
--- screen in use (if it is on another one) and goes back when focus moves on.
function summon.pick()
  local focused = hs.window.focusedWindow()
  local screen = focused and focused:screen() or hs.mouse.getCurrentScreen()
  local choices = {}
  local byID = {}
  for _, window in ipairs(hs.window.orderedWindows()) do
    if window:isStandard() then
      byID[window:id()] = window
      table.insert(choices, { windowID = window:id() })
    end
  end
  picker.show({
    choices = choices,
    windowsByID = byID,
    placeholder = "Search windows",
    pickLabel = "Bring here",
    cancelLabel = "close",
    onChoice = function(choice)
      if choice then bring(byID[choice.windowID], screen) end
    end,
  })
end

return summon
