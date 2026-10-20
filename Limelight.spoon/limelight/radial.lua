local settings = require("limelight.settings")
local theme = require("limelight.theme")

local radial = {}

-- dial plus hint pill, inside a transparent margin for their shadows
-- (web/radial.css)
local SIZE = { w = 520, h = 566 }
local ICON_SIZE = { w = 44, h = 44 }

local modal
local idleTimer
local webview
local hints
local timeout
local current

local function isSelected(id)
  for _, selected in ipairs(current.selected) do
    if selected == id then return true end
  end
  return false
end

-- The cycle keeps catalog order, and never ends up empty; returns whether the
-- toggle happened.
local function toggle(id)
  local selected = {}
  for _, layout in ipairs(current.layouts) do
    local on = isSelected(layout.id)
    if layout.id == id then on = not on end
    if on then table.insert(selected, layout.id) end
  end
  if #selected == 0 then return false end
  current.selected = selected
  current.onChange(selected)
  return true
end

local function redraw()
  local layouts = {}
  for _, layout in ipairs(current.layouts) do
    table.insert(layouts, { id = layout.id, label = layout.label, main = layout.main, side = layout.side })
  end
  webview:evaluateJavaScript("ll.render(" .. hs.json.encode({
    theme = theme.appearance(),
    title = current.title,
    icon = current.icon,
    layouts = layouts,
    selected = current.selected,
    cursor = current.cursor,
    companions = current.companions or 0,
    timeout = timeout,
    hints = hints,
  }) .. ")")
  idleTimer:start()
end

local function toggleAt(index)
  local layout = current.layouts[index]
  if not layout then return end
  current.cursor = index
  local toggled = toggle(layout.id)
  redraw()
  if not toggled then webview:evaluateJavaScript("ll.shake(" .. index .. ")") end
end

local function move(delta)
  current.cursor = (current.cursor - 1 + delta) % #current.layouts + 1
  redraw()
end

--- Binds the radial's keys and loads its page into a hidden webview, so
--- opening it never waits for WebKit to start.
function radial.setup(config)
  local keys = config.navigation.keys
  timeout = config.navigation.timeout_seconds
  modal = hs.hotkey.modal.new()
  idleTimer = hs.timer.delayed.new(timeout, function() radial.close() end)
  local function bind(value, fn)
    settings.eachKey(value, config.modifiers, function(mods, key) modal:bind(mods, key, fn) end)
  end
  -- items run clockwise, so "down" and "next" both go clockwise
  bind(keys.previous, function() move(-1) end)
  bind(keys.next, function() move(1) end)
  bind("up", function() move(-1) end)
  bind("down", function() move(1) end)
  bind(keys.toggle, function() toggleAt(current.cursor) end)
  for index = 1, 9 do
    bind(settings.numbered(keys.jump, index), function() toggleAt(index) end)
  end
  bind(keys.confirm, function() radial.close() end)
  bind(keys.cancel, function() radial.close() end)

  local jump = settings.keyLabel(settings.numbered(keys.jump, 1))
  hints = {
    { keys = { settings.keyLabel(keys.previous), settings.keyLabel(keys.next) }, text = "move" },
    { keys = { settings.keyLabel(keys.toggle) }, text = "toggle" },
    { keys = { jump .. "–" .. #config.stage.layouts }, text = "toggle" },
    { keys = { settings.keyLabel(keys.confirm) }, text = "done" },
  }

  local port = hs.webview.usercontent.new("limelight")
  port:setCallback(function(message)
    if current and message.body.type == "toggle" then toggleAt(message.body.index) end
  end)
  webview = hs.webview.new({ x = 0, y = 0, w = SIZE.w, h = SIZE.h }, {}, port)
  webview:windowStyle(hs.webview.windowMasks.borderless)
  webview:transparent(true)
  webview:shadow(false)
  webview:level(hs.drawing.windowLevels.overlay)
  webview:behaviorAsLabels({ "canJoinAllSpaces" })
  webview:url("file://" .. theme.root .. "web/radial.html")
end

function radial.isOpen()
  return current ~= nil
end

--- Shows the layout catalog around the center of `screen`. Arrows (or Q/W)
--- move a cursor, Space toggles the item under it, a number toggles that item
--- directly, a click toggles the clicked one; Enter, Escape or a few idle
--- seconds close it. `onChange` receives the new list of layout IDs after
--- every toggle. `companions` (a count) dims the layouts that need one, and
--- `bundleID` puts the window's app icon over its title.
function radial.show(options)
  current = options
  current.cursor = 1
  local icon = options.bundleID and hs.image.imageFromAppBundle(options.bundleID)
  current.icon = icon and icon:setSize(ICON_SIZE):encodeAsURLString(true) or nil
  local area = options.screen:frame()
  webview:frame({ x = area.x + (area.w - SIZE.w) / 2, y = area.y + (area.h - SIZE.h) / 2, w = SIZE.w, h = SIZE.h })
  redraw()
  webview:show()
  modal:enter()
end

function radial.close()
  if not current then return end
  idleTimer:stop()
  modal:exit()
  webview:hide()
  current = nil
end

return radial
