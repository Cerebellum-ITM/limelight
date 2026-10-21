local clusters = require("limelight.clusters")
local theme = require("limelight.theme")

local picker = {}

local PANEL = { w = 940, h = 580 }
-- transparent room around the panel for its CSS shadow (web/search.css)
local MARGIN = 32
local TOP_RATIO = 0.16
-- twice the preview pane, for Retina screens
local PREVIEW_SIZE = { w = 1100, h = 760 }
local ICON_SIZE = { w = 64, h = 64 }

local webview
local current
local previous
local previews = {}
local appIcons = {}

function picker.appIcon(bundleID)
  if not bundleID then return nil end
  if appIcons[bundleID] == nil then
    local image = hs.image.imageFromAppBundle(bundleID)
    appIcons[bundleID] = image and image:setSize(ICON_SIZE):encodeAsURLString(true) or false
  end
  return appIcons[bundleID] or nil
end

local function fitted(image)
  local size = image:size()
  local scale = math.min(PREVIEW_SIZE.w / size.w, PREVIEW_SIZE.h / size.h, 1)
  return image:setSize({ w = math.floor(size.w * scale), h = math.floor(size.h * scale) })
end

-- snapshot() is nil without Screen Recording permission or for a window on
-- another Space; false then, and the page shows a card with the title instead.
function picker.snapshotURL(window)
  local image = window and window:snapshot()
  return image and fitted(image):encodeAsURLString(true, "JPEG") or false
end

local function sendPreview(windowID)
  if previews[windowID] == nil then previews[windowID] = picker.snapshotURL(current.windowsByID[windowID]) end
  local url = previews[windowID]
  webview:evaluateJavaScript(string.format("ll.setPreview(%d, %s)", windowID, url and '"' .. url .. '"' or "null"))
end

-- Losing focus to another window keeps that window focused; every other way
-- out gives focus back to the window that had it.
local function finish(choice, restoreFocus)
  if not current then return end
  local options = current
  current = nil
  webview:hide()
  if restoreFocus and previous then previous:focus() end
  options.onChoice(choice)
end

local function onMessage(message)
  local body = message.body
  if not current then return end
  if body.type == "highlight" then
    sendPreview(body.windowID)
  elseif body.type == "pick" then
    finish(current.choices[body.id], true)
  elseif body.type == "cancel" then
    finish(nil, true)
  end
end

local function rows(options)
  local perApp = {}
  for _, choice in ipairs(options.choices) do
    local window = choice.windowID and options.windowsByID[choice.windowID]
    if window then
      local app = window:application():name()
      perApp[app] = (perApp[app] or 0) + 1
    end
  end

  local seen = {}
  local list = {}
  for index, choice in ipairs(options.choices) do
    if choice.remove then
      table.insert(list, {
        id = index,
        remove = true,
        title = choice.text,
        subtitle = choice.subText,
        slot = choice.slot,
        slots = choice.slots,
        screen = choice.screen,
        pickLabel = choice.pickLabel,
      })
    else
      local window = options.windowsByID[choice.windowID]
      local app = window:application():name()
      seen[app] = (seen[app] or 0) + 1
      local frame = window:frame()
      local _, _, clusterIndex = clusters.slotOf(window)
      table.insert(list, {
        id = index,
        windowID = choice.windowID,
        app = app,
        title = picker.label(window),
        untitled = window:title() == "",
        icon = picker.appIcon(clusters.bundleOf(window)),
        position = perApp[app] > 1 and (seen[app] .. " of " .. perApp[app]) or nil,
        cluster = clusterIndex,
        companion = choice.companion,
        screen = window:screen():name(),
        size = string.format("%d × %d", math.floor(frame.w), math.floor(frame.h)),
        pickLabel = choice.pickLabel,
      })
    end
  end
  return list
end

-- What a row says about a window, and what typing matches against: its
-- title; the monitor only stands in for an untitled window.
function picker.label(window)
  local title = window:title()
  return title ~= "" and title or window:screen():name()
end

--- Loads the search page into a hidden webview, so opening it later never
--- waits for WebKit to start.
function picker.setup()
  local port = hs.webview.usercontent.new("limelight")
  port:setCallback(onMessage)
  webview = hs.webview.new({ x = 0, y = 0, w = PANEL.w + 2 * MARGIN, h = PANEL.h + 2 * MARGIN }, {}, port)
  webview:windowStyle(hs.webview.windowMasks.borderless)
  webview:transparent(true)
  webview:shadow(false)
  webview:allowTextEntry(true)
  webview:level(hs.drawing.windowLevels.modalPanel)
  webview:behaviorAsLabels({ "canJoinAllSpaces" })
  webview:windowCallback(function(action, _, hasFocus)
    if action == "focusChange" and not hasFocus then finish(nil, false) end
  end)
  webview:url("file://" .. theme.root .. "web/search.html")
end

--- Opens the search panel on the focused screen and gives it the keyboard:
--- typing filters by app and title, arrows move, Cmd+1..9 or Enter or a click
--- pick, Escape or clicking elsewhere closes it. The highlighted window's
--- snapshot shows beside the list.
---
--- options:
---   choices: rows; `windowID` (a key of `windowsByID`), `companion`,
---     `pickLabel` (footer text for that row), or `remove` with `text`,
---     `subText`, `slot`, `slots` and `screen` for the "Remove this slot" row
---   windowsByID, placeholder
---   context: header; `text` with either `title` and `bundleID`, or `quote`,
---     `rest`, `step` and `steps`
---   pickLabel, cancelLabel: footer text for Enter and Escape
---   onChoice: gets the chosen choice, or nil when the search is dismissed
function picker.show(options)
  current = options
  previews = {}
  previous = hs.window.focusedWindow()
  local area = hs.screen.mainScreen():frame()
  webview:frame({
    x = area.x + (area.w - PANEL.w) / 2 - MARGIN,
    y = area.y + area.h * TOP_RATIO - MARGIN,
    w = PANEL.w + 2 * MARGIN,
    h = PANEL.h + 2 * MARGIN,
  })
  local context = options.context or {}
  webview:evaluateJavaScript("ll.open(" .. hs.json.encode({
    theme = theme.appearance(),
    context = {
      text = context.text,
      title = context.title,
      icon = picker.appIcon(context.bundleID),
      quote = context.quote,
      rest = context.rest,
      step = context.step,
      steps = context.steps,
    },
    placeholder = options.placeholder,
    pickLabel = options.pickLabel or "Pick",
    cancelLabel = options.cancelLabel or "close",
    rows = rows(options),
  }) .. ")")
  webview:show()
  webview:hswindow():focus()
end

return picker
