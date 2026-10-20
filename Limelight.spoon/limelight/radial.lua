local settings = require("limelight.settings")

local radial = {}

local RADIUS = 200
local ITEM = { w = 160, h = 110 }
local SIZE = (RADIUS + ITEM.w) * 2
local PANEL_COLOR = { white = 0.05, alpha = 0.96 }
local ITEM_COLOR = { white = 0.12, alpha = 1 }
local ON_COLOR = { red = 1, green = 0.75, blue = 0.2, alpha = 1 }
local OFF_COLOR = { white = 0.35, alpha = 1 }
local CURSOR_COLOR = { white = 1, alpha = 1 }
local SIDE_ALPHA = 0.45

local modal
local idleTimer
local canvas
local current

local function isSelected(id)
  for _, selected in ipairs(current.selected) do
    if selected == id then return true end
  end
  return false
end

-- Items sit on a circle, the first one at twelve o'clock.
local function itemFrame(index, count)
  local angle = -math.pi / 2 + (index - 1) * 2 * math.pi / count
  local centerX = SIZE / 2 + RADIUS * math.cos(angle)
  local centerY = SIZE / 2 + RADIUS * math.sin(angle)
  return { x = centerX - ITEM.w / 2, y = centerY - ITEM.h / 2, w = ITEM.w, h = ITEM.h }
end

local function unitIn(box, unit)
  return { x = box.x + unit[1] * box.w, y = box.y + unit[2] * box.h, w = unit[3] * box.w, h = unit[4] * box.h }
end

local function itemElements(index, layout, box)
  local color = isSelected(layout.id) and ON_COLOR or OFF_COLOR
  local diagram = { x = box.x + 25, y = box.y + 14, w = box.w - 50, h = box.h - 52 }
  local list = {}
  if index == current.cursor then
    table.insert(list, {
      type = "rectangle",
      action = "stroke",
      strokeColor = CURSOR_COLOR,
      strokeWidth = 2,
      roundedRectRadii = { xRadius = 14, yRadius = 14 },
      frame = { x = box.x - 7, y = box.y - 7, w = box.w + 14, h = box.h + 14 },
    })
  end
  for _, element in ipairs({
    {
      id = layout.id,
      type = "rectangle",
      action = "strokeAndFill",
      fillColor = ITEM_COLOR,
      strokeColor = color,
      strokeWidth = isSelected(layout.id) and 4 or 2,
      roundedRectRadii = { xRadius = 10, yRadius = 10 },
      frame = box,
      trackMouseDown = true,
    },
    { type = "rectangle", action = "fill", fillColor = color, frame = unitIn(diagram, layout.main) },
  }) do
    table.insert(list, element)
  end
  if layout.side then
    local sideColor = { red = color.red, green = color.green, blue = color.blue, white = color.white, alpha = SIDE_ALPHA }
    table.insert(list, { type = "rectangle", action = "fill", fillColor = sideColor, frame = unitIn(diagram, layout.side) })
  end
  table.insert(list, {
    type = "text",
    text = index .. "  " .. layout.label,
    textSize = 14,
    textColor = { white = 1 },
    textAlignment = "center",
    frame = { x = box.x, y = box.y + box.h - 32, w = box.w, h = 24 },
  })
  return list
end

local function elements()
  local list = {
    {
      type = "circle",
      action = "fill",
      fillColor = PANEL_COLOR,
      center = { x = SIZE / 2, y = SIZE / 2 },
      radius = RADIUS + ITEM.h,
    },
    {
      type = "text",
      text = current.title,
      textSize = 16,
      textColor = { white = 0.9 },
      textAlignment = "center",
      frame = { x = SIZE / 2 - 120, y = SIZE / 2 - 30, w = 240, h = 60 },
    },
  }
  for index, layout in ipairs(current.layouts) do
    for _, element in ipairs(itemElements(index, layout, itemFrame(index, #current.layouts))) do
      table.insert(list, element)
    end
  end
  return list
end

-- The cycle keeps catalog order, and never ends up empty.
local function toggle(id)
  local selected = {}
  for _, layout in ipairs(current.layouts) do
    local on = isSelected(layout.id)
    if layout.id == id then on = not on end
    if on then table.insert(selected, layout.id) end
  end
  if #selected == 0 then return end
  current.selected = selected
  current.onChange(selected)
end

local function redraw()
  canvas:replaceElements(elements())
  idleTimer:start()
end

local function toggleAt(index)
  local layout = current.layouts[index]
  if not layout then return end
  current.cursor = index
  toggle(layout.id)
  redraw()
end

local function move(delta)
  current.cursor = (current.cursor - 1 + delta) % #current.layouts + 1
  redraw()
end

function radial.setup(config)
  local keys = config.navigation.keys
  modal = hs.hotkey.modal.new()
  idleTimer = hs.timer.delayed.new(config.navigation.timeout_seconds, function() radial.close() end)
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
end

function radial.isOpen()
  return canvas ~= nil
end

--- Shows the layout catalog around the center of `screen`. Arrows (or Q/W)
--- move a cursor, Space toggles the item under it, a number toggles that item
--- directly, a click toggles the clicked one; Enter, Escape or a few idle
--- seconds close it. `onChange` receives the new list of layout IDs after
--- every toggle.
function radial.show(options)
  current = options
  current.cursor = 1
  local area = options.screen:frame()
  canvas = hs.canvas.new({ x = area.x + (area.w - SIZE) / 2, y = area.y + (area.h - SIZE) / 2, w = SIZE, h = SIZE })
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:mouseCallback(function(_, message, id)
    if message ~= "mouseDown" or type(id) ~= "string" then return end
    for index, layout in ipairs(current.layouts) do
      if layout.id == id then toggleAt(index) end
    end
  end)
  canvas:show()
  modal:enter()
  redraw()
end

function radial.close()
  if not canvas then return end
  idleTimer:stop()
  modal:exit()
  canvas:delete()
  canvas = nil
  current = nil
end

return radial
