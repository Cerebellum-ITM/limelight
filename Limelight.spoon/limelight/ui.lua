local theme = require("limelight.theme")

local ui = {}

local TITLES = { layout = "Layout", reading = "Reading" }
local BADGE_SIZE = 56
local BADGE_COLOR = { red = 0.1, green = 0.1, blue = 0.1, alpha = 0.85 }
local HIGHLIGHT_COLOR = { red = 1, green = 0.75, blue = 0.2, alpha = 0.95 }
local FLASH_SECONDS = 0.35
-- transparent room around a toast for its shadow
local TOAST_MARGIN = 40
local TOAST_FADE_IN = 0.12
local TOAST_FADE_OUT = 0.18
local MENU_BAR_GAP = 10
local DOCK_GAP = 80

local toastConfig
local toastCanvas
local toastTimer
local menubar
local currentMode
local overlays = {}
local flashCanvas
local flashTimer

local function rounded(radius)
  return { xRadius = radius, yRadius = radius }
end

local function inset(frame, amount)
  return { x = frame.x + amount, y = frame.y + amount, w = frame.w - 2 * amount, h = frame.h - 2 * amount }
end

local function label(text, font, size, color, frame, alignment)
  return {
    type = "text",
    text = hs.styledtext.new(text, {
      font = { name = font, size = size },
      color = color,
      paragraphStyle = { alignment = alignment or "left", lineBreak = "clip" },
    }),
    frame = frame,
  }
end

local function line(from, to, color, width)
  return {
    type = "segments",
    action = "stroke",
    coordinates = { from, to },
    strokeColor = color,
    strokeWidth = width,
    strokeCapStyle = "round",
  }
end

-- A solid panel: soft drop shadow, 1 pt outer ring and 1 pt inner edge.
local function panel(frame, radius, palette)
  return {
    {
      type = "rectangle",
      action = "fill",
      fillColor = palette.surface,
      roundedRectRadii = rounded(radius),
      frame = frame,
      withShadow = true,
      shadow = theme.shadow(palette.shadow, 22, 12),
    },
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = palette.ring,
      strokeWidth = 1,
      roundedRectRadii = rounded(radius + 0.5),
      frame = inset(frame, -0.5),
    },
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = palette.edge,
      strokeWidth = 1,
      roundedRectRadii = rounded(radius - 0.5),
      frame = inset(frame, 0.5),
    },
  }
end

local function append(list, elements)
  for _, element in ipairs(elements) do table.insert(list, element) end
  return list
end

-- The mode glyph on a 16 pt grid, scaled to `size`.
local function modeIcon(mode, x, y, size, color)
  local scale = size / 16
  local function box(bx, by, bw, bh)
    return { x = x + bx * scale, y = y + by * scale, w = bw * scale, h = bh * scale }
  end
  local list = {
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = color,
      strokeWidth = 1.3 * scale,
      roundedRectRadii = rounded(1.85 * scale),
      frame = box(1.65, 2.65, 12.7, 10.7),
    },
  }
  local faded = { red = color.red, green = color.green, blue = color.blue, alpha = color.alpha * 0.55 }
  local shapes = mode == "layout" and { { 3.4, 4.4, 4.4, 7.2, 1, color } }
    or {
      { 4.6, 5.2, 6.8, 5.6, 1.1, color },
      { 3.3, 4.2, 1.6, 1.6, 0.5, faded },
      { 11.1, 10.2, 1.6, 1.6, 0.5, faded },
    }
  for _, shape in ipairs(shapes) do
    table.insert(list, {
      type = "rectangle",
      action = "fill",
      fillColor = shape[6],
      roundedRectRadii = rounded(shape[5] * scale),
      frame = box(shape[1], shape[2], shape[3], shape[4]),
    })
  end
  return list
end

-- Toast glyphs on a 20 pt box. A number reuses the reading badge, so "Bound
-- as window 3" already looks like what reading mode will show.
local function glyph(kind, x, y, palette)
  local box = { x = x, y = y, w = 20, h = 20 }
  local color = palette.textSecondary
  local function at(px, py) return { x = x + px, y = y + py } end
  if type(kind) == "number" then
    return {
      { type = "rectangle", action = "fill", fillColor = palette.accent, roundedRectRadii = rounded(6), frame = box },
      label(tostring(kind), theme.font.roundedBold, 12, palette.onAccent, { x = x, y = y + 2.5, w = 20, h = 16 }, "center"),
    }
  elseif kind == "unbound" then
    return {
      {
        type = "rectangle",
        action = "stroke",
        strokeColor = palette.textTertiary,
        strokeWidth = 1.5,
        roundedRectRadii = rounded(5.25),
        frame = inset(box, 0.75),
      },
      line(at(7, 10), at(13, 10), color, 1.6),
    }
  elseif kind == "grid" then
    return {
      {
        type = "rectangle",
        action = "stroke",
        strokeColor = color,
        strokeWidth = 1.5,
        roundedRectRadii = rounded(2.2),
        frame = { x = x + 3.5, y = y + 4, w = 13, h = 12 },
      },
      line(at(10, 4), at(10, 16), color, 1.5),
      line(at(3.5, 10), at(16.5, 10), color, 1.5),
    }
  elseif kind == "check" then
    return {
      {
        type = "segments",
        action = "stroke",
        coordinates = { at(5, 10.4), at(8.3, 13.5), at(15, 6.6) },
        strokeColor = color,
        strokeWidth = 1.7,
        strokeCapStyle = "round",
        strokeJoinStyle = "round",
      },
    }
  end
  return {
    { type = "circle", action = "stroke", strokeColor = color, strokeWidth = 1.5, center = at(10, 10), radius = 7 },
    line(at(10, 9.2), at(10, 13.5), color, 1.5),
    { type = "circle", action = "fill", fillColor = color, center = at(10, 6.6), radius = 0.9 },
  }
end

local function toastOrigin(size)
  local area = hs.screen.mainScreen():frame()
  local y = area.y + (area.h - size.h) / 2
  if toastConfig.position == "top" then
    y = area.y + MENU_BAR_GAP
  elseif toastConfig.position == "bottom" then
    y = area.y + area.h - DOCK_GAP - size.h
  end
  return { x = area.x + (area.w - size.w) / 2, y = y }
end

-- Every toast gets a fresh canvas: reusing one would let the fade-out of the
-- previous toast hide the next one halfway through.
local function present(size, elements, seconds)
  if toastTimer then toastTimer:stop() end
  local replacing = toastCanvas ~= nil
  if toastCanvas then toastCanvas:delete() end
  local origin = toastOrigin(size)
  local canvas = hs.canvas.new({
    x = origin.x - TOAST_MARGIN,
    y = origin.y - TOAST_MARGIN,
    w = size.w + 2 * TOAST_MARGIN,
    h = size.h + 2 * TOAST_MARGIN,
  })
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:behaviorAsLabels({ "canJoinAllSpaces", "stationary" })
  canvas:appendElements(elements)
  canvas:show(replacing and 0 or TOAST_FADE_IN)
  toastCanvas = canvas
  toastTimer = hs.timer.doAfter(seconds, function()
    toastCanvas = nil
    canvas:delete(TOAST_FADE_OUT)
  end)
end

function ui.setup(config, configDir, onSelectMode)
  toastConfig = config.toast
  menubar = hs.menubar.new()
  menubar:setMenu(function()
    return {
      { title = "Layout mode", checked = currentMode == "layout", fn = function() onSelectMode("layout") end },
      { title = "Reading mode", checked = currentMode == "reading", fn = function() onSelectMode("reading") end },
      { title = "-" },
      { title = "Open config folder", fn = function() hs.execute(string.format("open %q", configDir)) end },
      { title = "Reload", fn = hs.reload },
    }
  end)
end

function ui.setMode(mode)
  currentMode = mode
  menubar:setTitle(TITLES[mode])
end

--- Shows a one-line message with a glyph: a window number, or "info"
--- (default), "unbound", "grid" or "check". `detail` follows the text in a
--- quieter color.
function ui.toast(text, kind, detail)
  local palette = theme.surface()
  local font, size = theme.font.medium, 13.5
  local styled = hs.styledtext.new(text, { font = { name = font, size = size }, color = palette.text })
  if detail then
    styled = styled .. hs.styledtext.new(" " .. detail, {
      font = { name = theme.font.regular, size = size },
      color = palette.textSecondary,
    })
  end
  local textSize = hs.drawing.getTextDrawingSize(styled)
  local width, height = 11 + 20 + 10 + math.ceil(textSize.w) + 16, 40
  local m = TOAST_MARGIN
  local elements = panel({ x = m, y = m, w = width, h = height }, theme.radius.toast, palette)
  append(elements, glyph(kind or "info", m + 11, m + 10, palette))
  table.insert(elements, {
    type = "text",
    text = styled,
    frame = { x = m + 41, y = m + (height - textSize.h) / 2, w = textSize.w + 4, h = textSize.h },
  })
  present({ w = width, h = height }, elements, toastConfig.info_seconds)
end

-- Both modes side by side with the current one lit, so it reads as a switch.
function ui.modeToast(mode)
  local palette = theme.surface()
  local m = TOAST_MARGIN
  local segments = {}
  local x = m + 4
  for _, name in ipairs({ "layout", "reading" }) do
    local on = name == mode
    local font = on and theme.font.semibold or theme.font.medium
    local textSize = theme.textSize(TITLES[name], font, 15)
    local frame = { x = x, y = m + 4, w = 12 + 17 + 8 + math.ceil(textSize.w) + 15, h = 36 }
    table.insert(segments, { name = name, on = on, font = font, frame = frame, textSize = textSize })
    x = x + frame.w + 2
  end
  local width = x - 2 + 4 - m
  local elements = panel({ x = m, y = m, w = width, h = 44 }, theme.radius.modeToast, palette)
  for _, segment in ipairs(segments) do
    local frame = segment.frame
    if segment.on then
      table.insert(elements, {
        type = "rectangle",
        action = "fill",
        fillColor = palette.raised,
        roundedRectRadii = rounded(theme.radius.segment),
        frame = frame,
        withShadow = true,
        shadow = theme.shadow({ white = 0, alpha = 0.12 }, 1.5, 1),
      })
      table.insert(elements, {
        type = "rectangle",
        action = "stroke",
        strokeColor = palette.hairline,
        strokeWidth = 1,
        roundedRectRadii = rounded(theme.radius.segment - 0.5),
        frame = inset(frame, 0.5),
      })
    end
    local iconColor = segment.on and palette.accentStrong or palette.textTertiary
    append(elements, modeIcon(segment.name, frame.x + 12, frame.y + 9.5, 17, iconColor))
    table.insert(elements, label(
      TITLES[segment.name],
      segment.font,
      15,
      segment.on and palette.text or palette.textTertiary,
      { x = frame.x + 37, y = frame.y + (36 - segment.textSize.h) / 2, w = segment.textSize.w + 4, h = segment.textSize.h }
    ))
  end
  present({ w = width, h = 44 }, elements, toastConfig.seconds)
end

local function badge(index, frame, highlighted)
  local canvas = hs.canvas.new({
    x = frame.x + (frame.w - BADGE_SIZE) / 2,
    y = frame.y + 40,
    w = BADGE_SIZE,
    h = BADGE_SIZE,
  })
  canvas:appendElements(
    {
      type = "rectangle",
      action = "fill",
      fillColor = highlighted and HIGHLIGHT_COLOR or BADGE_COLOR,
      roundedRectRadii = { xRadius = 12, yRadius = 12 },
    },
    {
      type = "text",
      text = tostring(index),
      textSize = 32,
      textColor = { white = 1 },
      textAlignment = "center",
      frame = { x = 0, y = 6, w = BADGE_SIZE, h = BADGE_SIZE },
    }
  )
  return canvas
end

local function border(frame)
  local canvas = hs.canvas.new(frame)
  canvas:appendElements({ type = "rectangle", action = "stroke", strokeColor = HIGHLIGHT_COLOR, strokeWidth = 6 })
  return canvas
end

-- Outlines a window for a moment, so a focus change is visible.
function ui.flash(frame)
  if flashTimer then flashTimer:stop() end
  if flashCanvas then flashCanvas:delete() end
  flashCanvas = border(frame)
  flashCanvas:level(hs.canvas.windowLevels.overlay)
  flashCanvas:show()
  flashTimer = hs.timer.doAfter(FLASH_SECONDS, function()
    flashCanvas:delete()
    flashCanvas = nil
    flashTimer = nil
  end)
end

function ui.hideOverlays()
  for _, canvas in ipairs(overlays) do canvas:delete() end
  overlays = {}
end

-- entries: { index, frame, highlighted }
function ui.showOverlays(entries)
  ui.hideOverlays()
  for _, entry in ipairs(entries) do
    if entry.highlighted then table.insert(overlays, border(entry.frame)) end
    table.insert(overlays, badge(entry.index, entry.frame, entry.highlighted))
  end
  for _, canvas in ipairs(overlays) do
    canvas:level(hs.canvas.windowLevels.overlay)
    canvas:show()
  end
end

return ui
