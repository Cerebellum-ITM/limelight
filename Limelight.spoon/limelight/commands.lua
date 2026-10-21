local picker = require("limelight.picker")
local theme = require("limelight.theme")

local commands = {}

local PANEL = { w = 860, h = 520 }
-- transparent room around the panel for its CSS shadow (web/commands.css)
local MARGIN = 32
local TOP_RATIO = 0.16

local webview
local current
local previous
local previews = {}

local function sendPreview(windowID)
  if previews[windowID] == nil then previews[windowID] = picker.snapshotURL(current.windowsByID[windowID]) end
  local url = previews[windowID]
  webview:evaluateJavaScript(string.format("ll.setPreview(%d, %s)", windowID, url and '"' .. url .. '"' or "null"))
end

-- Focus goes back to the window that had it before the command runs, so a
-- command that moves focus itself has the last word.
local function finish(command, restoreFocus)
  if not current then return end
  current = nil
  webview:hide()
  if restoreFocus and previous then previous:focus() end
  if command then command.run() end
end

local function onMessage(message)
  local body = message.body
  if not current then return end
  if body.type == "highlight" then
    sendPreview(body.windowID)
  elseif body.type == "run" then
    finish(current.list[body.id], true)
  elseif body.type == "cancel" then
    finish(nil, true)
  end
end

local function rows(list)
  local result = {}
  for id, command in ipairs(list) do
    local window = command.window
    local app = window and window:application()
    local frame = window and window:frame()
    table.insert(result, {
      id = id,
      kind = command.kind,
      name = command.name,
      label = command.label,
      description = command.description,
      index = command.index,
      windowID = window and window:id(),
      title = command.title,
      app = app and app:name(),
      icon = picker.appIcon(command.bundleID),
      size = frame and string.format("%d × %d", math.floor(frame.w), math.floor(frame.h)),
    })
  end
  return result
end

--- Loads the command bar into a hidden webview, so opening it later never
--- waits for WebKit to start.
function commands.setup()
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
  webview:url("file://" .. theme.root .. "web/commands.html")
end

--- Opens the command bar on `screen` and gives it the keyboard: typing
--- filters by command name, window number and title, arrows move, Cmd+1..9
--- or Enter or a click run a command, Escape or clicking elsewhere closes it.
--- The highlighted command's window shows as a snapshot beside the list.
---
--- list: commands with `name`, `label` (footer text), `kind` (picks the
--- glyph), `run`, and either `description` or the target's `index`,
--- `window` (nil when it is not open), `title` and `bundleID`
function commands.show(list, screen)
  local windowsByID = {}
  for _, command in ipairs(list) do
    if command.window then windowsByID[command.window:id()] = command.window end
  end
  current = { list = list, windowsByID = windowsByID }
  previews = {}
  previous = hs.window.focusedWindow()
  local area = screen:frame()
  webview:frame({
    x = area.x + (area.w - PANEL.w) / 2 - MARGIN,
    y = area.y + area.h * TOP_RATIO - MARGIN,
    w = PANEL.w + 2 * MARGIN,
    h = PANEL.h + 2 * MARGIN,
  })
  webview:evaluateJavaScript("ll.open(" .. hs.json.encode({ theme = theme.appearance(), rows = rows(list) }) .. ")")
  webview:show()
  webview:hswindow():focus()
end

return commands
