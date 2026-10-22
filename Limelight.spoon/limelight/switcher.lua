local clusters = require("limelight.clusters")
local picker = require("limelight.picker")
local theme = require("limelight.theme")

local switcher = {}

local PANEL = { w = 860, h = 480 }
-- transparent room around the panel for its CSS shadow (web/search.css)
local MARGIN = 32
local TOP_RATIO = 0.16

local webview
local current
local previous

-- Losing focus to another window keeps that window focused; every other way
-- out gives focus back to the window that had it.
local function finish(cluster, restoreFocus)
  if not current then return end
  local options = current
  current = nil
  webview:hide()
  if restoreFocus and previous then previous:focus() end
  if cluster then options.onChoice(cluster) end
end

local function onMessage(message)
  local body = message.body
  if not current then return end
  local cluster = body.id and current.clusters[body.id]
  if body.type == "pick" then
    if clusters.screenOf(cluster) then return finish(cluster, false) end
    webview:evaluateJavaScript("ll.unreachable(" .. body.id .. ")")
  elseif body.type == "rename" then
    clusters.rename(cluster, body.name)
  elseif body.type == "cancel" then
    finish(nil, true)
  end
end

-- An unplugged monitor's frame is unknown, so its map spans the slots alone.
local function bounds(slots)
  local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
  for _, slot in ipairs(slots) do
    local f = slot.frame
    left, top = math.min(left, f.x), math.min(top, f.y)
    right, bottom = math.max(right, f.x + f.w), math.max(bottom, f.y + f.h)
  end
  return { x = left, y = top, w = right - left, h = bottom - top }
end

local function rows(list, here)
  local result = {}
  for id, cluster in ipairs(list) do
    local screen = clusters.screenOf(cluster)
    local windows = {}
    for _, slot in ipairs(cluster.slots) do
      local app = slot.window and slot.window:application()
      table.insert(windows, {
        title = slot.window and slot.window:title() or slot.title or "",
        app = app and app:name() or "",
        icon = picker.appIcon(slot.bundleID),
        frame = slot.frame,
      })
    end
    table.insert(result, {
      id = id,
      name = cluster.name,
      screen = screen and screen:name() or cluster.screenName or "Unknown monitor",
      connected = screen ~= nil,
      here = cluster == here,
      area = screen and screen:frame().table or bounds(cluster.slots),
      windows = windows,
    })
  end
  return result
end

--- Loads the cluster switcher into a hidden webview, so opening it later
--- never waits for WebKit to start.
function switcher.setup()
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
  webview:url("file://" .. theme.root .. "web/clusters.html")
end

--- Opens the switcher on the focused screen with every saved cluster: typing
--- filters by name and window title, arrows move, Cmd+1..9 or Enter or a
--- click pick, Cmd+R renames the highlighted cluster, Escape or clicking
--- elsewhere closes it. A cluster whose monitor is unplugged is listed but
--- cannot be picked. Renames are saved as they are made.
---
--- here: the cluster on the focused window's screen, tagged in the list
--- onChoice: gets the picked cluster
function switcher.show(here, onChoice)
  local list = clusters.all()
  current = { clusters = list, onChoice = onChoice }
  previous = hs.window.focusedWindow()
  local area = hs.screen.mainScreen():frame()
  webview:frame({
    x = area.x + (area.w - PANEL.w) / 2 - MARGIN,
    y = area.y + area.h * TOP_RATIO - MARGIN,
    w = PANEL.w + 2 * MARGIN,
    h = PANEL.h + 2 * MARGIN,
  })
  webview:evaluateJavaScript("ll.open(" .. hs.json.encode({ theme = theme.appearance(), rows = rows(list, here) }) .. ")")
  webview:show()
  webview:hswindow():focus()
end

return switcher
