local clusters = require("limelight.clusters")
local settings = require("limelight.settings")
local theme = require("limelight.theme")

local ui = {}

local TITLES = { layout = "Layout", reading = "Reading" }
local FLASH_FADE_IN = 0.05
local FLASH_HOLD = 0.3
local FLASH_FADE_OUT = 0.3
-- transparent room around a toast for its shadow
local TOAST_MARGIN = 40
local TOAST_FADE_IN = 0.12
local TOAST_FADE_OUT = 0.18
-- Toast placement chosen in the menu bar outlives reloads and wins over the
-- config; the offset is the distance from that edge, in points.
local TOAST_POSITION_KEY = "limelight.toast.position"
local TOAST_OFFSET_KEY = "limelight.toast.offset"
local DEFAULT_OFFSETS = { top = 10, bottom = 80 }
local POSITIONS = { { "top", "Top" }, { "center", "Center" }, { "bottom", "Bottom" } }
local OFFSETS = { { 10, "Close to the edge" }, { 60, "A bit further" }, { 140, "Far from the edge" } }

local toastConfig
local navigationConfig
local toastCanvas
local toastTimer
local menubar
local icons = {}
local currentMode
local capturing = false
local overlayCanvas
local countdownTimer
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

local function toastPosition()
  return hs.settings.get(TOAST_POSITION_KEY) or toastConfig.position
end

local function toastOffset()
  return hs.settings.get(TOAST_OFFSET_KEY) or toastConfig.offset or DEFAULT_OFFSETS[toastPosition()] or 0
end

local function toastOrigin(size)
  local area = hs.screen.mainScreen():frame()
  local position = toastPosition()
  local y = area.y + (area.h - size.h) / 2
  if position == "top" then
    y = area.y + toastOffset()
  elseif position == "bottom" then
    y = area.y + area.h - toastOffset() - size.h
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

local function plural(count, word)
  return count .. " " .. word .. (count == 1 and "" or "s")
end

local function menuStatus()
  if capturing then return "Navigating · " .. settings.keyLabel(navigationConfig.keys.cancel) .. " stops key capture" end
  local screen = hs.screen.mainScreen()
  local cluster = clusters.forScreen(screen)
  return TITLES[currentMode] .. " · " .. plural(cluster and #cluster.slots or 0, "window") .. " · " .. screen:name()
end

-- The label only takes the accent while plain keys are captured, the one
-- moment typing would not reach the focused app.
local function refreshMenubar()
  local state = capturing and "navigating" or currentMode
  menubar:setIcon(icons[state], true)
  if capturing then
    menubar:setTitle(hs.styledtext.new("Navigating", {
      font = { name = theme.font.semibold, size = hs.styledtext.defaultFonts.menuBar.size },
      color = theme.surface().accentStrong,
    }))
  else
    menubar:setTitle(TITLES[currentMode])
  end
end

local APPEARANCES = { { "dark", "Dark" }, { "light", "Light" }, { "system", "Match macOS" } }

local function noticesMenu()
  local items = {}
  for _, entry in ipairs(POSITIONS) do
    local position, title = entry[1], entry[2]
    table.insert(items, {
      title = title,
      checked = toastPosition() == position,
      fn = function()
        hs.settings.set(TOAST_POSITION_KEY, position)
        hs.settings.clear(TOAST_OFFSET_KEY)
        ui.toast("Notices show here")
      end,
    })
  end
  table.insert(items, { title = "-" })
  for _, entry in ipairs(OFFSETS) do
    local offset, title = entry[1], entry[2]
    table.insert(items, {
      title = title,
      checked = toastPosition() ~= "center" and toastOffset() == offset,
      disabled = toastPosition() == "center",
      fn = function()
        hs.settings.set(TOAST_OFFSET_KEY, offset)
        ui.toast("Notices show here")
      end,
    })
  end
  return items
end

local function appearanceMenu()
  local items = {}
  for _, entry in ipairs(APPEARANCES) do
    local preference, title = entry[1], entry[2]
    table.insert(items, {
      title = title,
      checked = theme.preference() == preference,
      fn = function()
        theme.setPreference(preference)
        refreshMenubar()
      end,
    })
  end
  return items
end

function ui.setup(config, configDir, onSelectMode)
  toastConfig = config.toast
  navigationConfig = config.navigation
  for _, state in ipairs({ "layout", "reading", "navigating" }) do
    icons[state] = hs.image.imageFromPath(theme.root .. "icons/" .. state .. ".svg")
  end
  menubar = hs.menubar.new()
  menubar:setMenu(function()
    return {
      { title = menuStatus(), disabled = true },
      { title = "-" },
      { title = "Layout mode", checked = currentMode == "layout", fn = function() onSelectMode("layout") end },
      { title = "Reading mode", checked = currentMode == "reading", fn = function() onSelectMode("reading") end },
      { title = "-" },
      { title = "Appearance", menu = appearanceMenu() },
      { title = "Notices", menu = noticesMenu() },
      { title = "Open config folder", fn = function() hs.execute(string.format("open %q", configDir)) end },
      { title = "Reload", fn = hs.reload },
    }
  end)
end

function ui.setMode(mode)
  currentMode = mode
  refreshMenubar()
end

function ui.setCapturing(active)
  capturing = active
  refreshMenubar()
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

local function shifted(frame, origin)
  return { x = frame.x - origin.x, y = frame.y - origin.y, w = frame.w, h = frame.h }
end

local function overlaps(a, b)
  return a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end

local function badge(index, frame, highlighted)
  local colors = theme.overlay
  local size = highlighted and 60 or 48
  local radius = highlighted and theme.radius.badgeHighlighted or theme.radius.badge
  local box = { x = frame.x + (frame.w - size) / 2, y = frame.y + 20, w = size, h = size }
  local textSize = highlighted and 32 or 26
  local list = {
    {
      type = "rectangle",
      action = "fill",
      fillColor = highlighted and colors.accent or colors.fill,
      roundedRectRadii = rounded(radius),
      frame = box,
      withShadow = true,
      shadow = theme.shadow(colors.shadow, highlighted and 12 or 9, highlighted and 8 or 6),
    },
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = highlighted and colors.hairline or colors.ring,
      strokeWidth = 1,
      roundedRectRadii = rounded(highlighted and radius + 0.5 or radius - 0.5),
      frame = inset(box, highlighted and -0.5 or 0.5),
    },
  }
  local height = theme.textSize("0", theme.font.rounded, textSize).h
  table.insert(list, label(
    tostring(index),
    theme.font.rounded,
    textSize,
    highlighted and colors.onAccent or colors.text,
    { x = box.x, y = box.y + (size - height) / 2, w = size, h = height },
    "center"
  ))
  return list, box
end

-- 1 pt black hairline, then the 3 pt accent stroke, both just outside the
-- frame, with a glow behind them.
local function outline(frame)
  local colors = theme.overlay
  local width = theme.outlineWidth
  local radius = theme.radius.window
  local ring = inset(frame, -(1 + width / 2))
  return {
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = colors.accent,
      strokeWidth = width,
      roundedRectRadii = rounded(radius + 1 + width / 2),
      frame = ring,
      withShadow = true,
      shadow = { blurRadius = 17, color = colors.glow, offset = { h = 0, w = 0 } },
    },
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = colors.hairline,
      strokeWidth = 1,
      roundedRectRadii = rounded(radius + 0.5),
      frame = inset(frame, -0.5),
    },
  }
end

-- Four rectangles around the preview and its outline, the only lit area.
local function dim(area, preview)
  local hole = inset(preview, -(1 + theme.outlineWidth))
  local right, bottom = hole.x + hole.w, hole.y + hole.h
  local list = {}
  for _, frame in ipairs({
    { x = 0, y = 0, w = area.w, h = hole.y },
    { x = 0, y = bottom, w = area.w, h = area.h - bottom },
    { x = 0, y = hole.y, w = hole.x, h = hole.h },
    { x = right, y = hole.y, w = area.w - right, h = hole.h },
  }) do
    table.insert(list, { type = "rectangle", action = "fill", fillColor = theme.overlay.scrim, frame = frame })
  end
  return list
end

local function keyChip(text, x, y)
  local colors = theme.overlay
  local width = math.max(18, math.ceil(theme.textSize(text, theme.font.medium, 11).w) + 10)
  return {
    {
      type = "rectangle",
      action = "fill",
      fillColor = colors.key,
      roundedRectRadii = rounded(5),
      frame = { x = x, y = y, w = width, h = 18 },
    },
    label(text, theme.font.medium, 11, colors.text, { x = x, y = y + 2, w = width, h = 14 }, "center"),
  }, width
end

local function navigationPill()
  local keys = navigationConfig.keys
  return {
    title = "Navigating",
    groups = {
      { keys = { settings.keyLabel(keys.previous), settings.keyLabel(keys.next) }, text = "move" },
      { keys = { settings.keyLabel(keys.confirm) }, text = "enlarge" },
      { keys = { settings.keyLabel(keys.cancel) }, text = "leave" },
    },
  }
end

--- The "keys are being captured" pill: a dot, a title, every window number
--- with the highlighted one lit, key hints, and a bar that empties as the
--- capture times out. `content` gives the title and the key hint groups.
--- Returns its elements and the index of the bar.
local function capturePill(area, count, highlighted, content)
  local colors = theme.overlay
  local groups = content.groups
  local title = content.title
  local titleWidth = math.ceil(theme.textSize(title, theme.font.semibold, 13).w)
  local numbersWidth = count * 24 + (count - 1) * 3

  -- laid out from the pill's left edge, moved into place below
  local parts = {}
  local x = 14
  local dotX = x
  x = x + 8 + 14
  local titleX = x
  x = x + titleWidth + 14
  local numbersX = x
  x = x + numbersWidth + 14
  for groupIndex, group in ipairs(groups) do
    for _, key in ipairs(group.keys) do
      local elements, width = keyChip(key, x, 11)
      append(parts, elements)
      x = x + width + 4
    end
    local width = math.ceil(theme.textSize(group.text, theme.font.regular, 12).w)
    table.insert(parts, label(group.text, theme.font.regular, 12, colors.textSecondary, { x = x, y = 12, w = width + 4, h = 16 }))
    x = x + width + (groupIndex < #groups and 10 or 0)
  end
  local width, height = x + 14, 40

  local origin = { x = area.x + (area.w - width) / 2, y = area.y + area.h - 28 - height }
  local function at(frame) return { x = origin.x + frame.x, y = origin.y + frame.y, w = frame.w, h = frame.h } end
  local pill = at({ x = 0, y = 0, w = width, h = height })
  local list = {
    {
      type = "rectangle",
      action = "fill",
      fillColor = colors.fill,
      roundedRectRadii = rounded(20),
      frame = pill,
      withShadow = true,
      shadow = theme.shadow(colors.shadow, 14, 10),
    },
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = colors.ring,
      strokeWidth = 1,
      roundedRectRadii = rounded(19.5),
      frame = inset(pill, 0.5),
    },
    { type = "circle", action = "fill", fillColor = colors.glow, center = { x = origin.x + dotX + 4, y = origin.y + 20 }, radius = 7 },
    { type = "circle", action = "fill", fillColor = colors.accent, center = { x = origin.x + dotX + 4, y = origin.y + 20 }, radius = 4 },
    label(title, theme.font.semibold, 13, colors.text, at({ x = titleX, y = 11.5, w = titleWidth + 4, h = 18 })),
  }
  for number = 1, count do
    local on = number == highlighted
    local box = at({ x = numbersX + (number - 1) * 27, y = 8, w = 24, h = 24 })
    table.insert(list, { type = "rectangle", action = "fill", fillColor = on and colors.accent or colors.key, roundedRectRadii = rounded(7), frame = box })
    table.insert(list, label(tostring(number), theme.font.rounded, 13, on and colors.onAccent or colors.textSecondary, { x = box.x, y = box.y + 4, w = 24, h = 17 }, "center"))
  end
  for _, element in ipairs(parts) do
    element.frame = at(element.frame)
    table.insert(list, element)
  end
  table.insert(list, {
    type = "rectangle",
    action = "fill",
    fillColor = { red = colors.accent.red, green = colors.accent.green, blue = colors.accent.blue, alpha = 0.7 },
    roundedRectRadii = rounded(1),
    frame = at({ x = 14, y = height - 2, w = width - 28, h = 2 }),
  })
  return list, #list
end

local CORNER_BADGE = 26
local CORNER_INSET = 10

local cornerCanvases = {}
local cornerSignature

-- The corner nearest the middle of the screen, so in a grid the numbers
-- gather where the windows meet instead of sitting on title bars.
local function innerCorner(frame, area)
  local centerX, centerY = frame.x + frame.w / 2, frame.y + frame.h / 2
  local middleX, middleY = area.x + area.w / 2, area.y + area.h / 2
  local x = centerX < middleX - 1 and frame.x + frame.w - CORNER_INSET - CORNER_BADGE or frame.x + CORNER_INSET
  local y = centerY < middleY - 1 and frame.y + frame.h - CORNER_INSET - CORNER_BADGE or frame.y + CORNER_INSET
  return { x = x, y = y, w = CORNER_BADGE, h = CORNER_BADGE }
end

local COVER_SETTLE_SECONDS = 0.12
local COVER_FADE_SECONDS = 0.15

--- Lays still pictures of windows ({ image, frame }) over `screen`, above the
--- windows themselves; returns the canvas for ui.uncover.
function ui.cover(screen, parts)
  local full = screen:fullFrame()
  local canvas = hs.canvas.new(full)
  canvas:level(hs.canvas.windowLevels.overlay)
  for _, part in ipairs(parts) do
    canvas:appendElements({ type = "image", image = part.image, imageScaling = "scaleToFit", frame = shifted(part.frame, full) })
  end
  canvas:show()
  return canvas
end

-- Timers are kept here while they run: an unreferenced hs.timer can be
-- collected before it fires, which would leave the cover on screen.
local coverTimers = {}

-- Waits a moment for the apps to finish redrawing, then fades the cover out.
function ui.uncover(canvas)
  local settle
  settle = hs.timer.doAfter(COVER_SETTLE_SECONDS, function()
    canvas:hide(COVER_FADE_SECONDS)
    local remove
    remove = hs.timer.doAfter(COVER_FADE_SECONDS + 0.05, function()
      canvas:delete()
      coverTimers[remove] = nil
    end)
    coverTimers[remove] = true
    coverTimers[settle] = nil
  end)
  coverTimers[settle] = true
end

function ui.hideCornerBadges()
  for _, canvas in ipairs(cornerCanvases) do canvas:delete() end
  cornerCanvases = {}
  cornerSignature = nil
end

--- Small number badges that stay on each cluster window while the reading
--- grid is in view; the focused window's badge takes the accent. Redraws only
--- when something changed, since it is called on a timer.
--- entries: { index, frame, area, focused }
function ui.showCornerBadges(entries)
  local parts = {}
  for _, entry in ipairs(entries) do
    local f = entry.frame
    table.insert(parts, string.format("%d:%d,%d,%d,%d:%s", entry.index, f.x, f.y, f.w, f.h, tostring(entry.focused)))
  end
  local signature = table.concat(parts, "|")
  if signature == cornerSignature then return end
  ui.hideCornerBadges()
  cornerSignature = signature

  local colors = theme.overlay
  for _, entry in ipairs(entries) do
    local box = { x = 0, y = 0, w = CORNER_BADGE, h = CORNER_BADGE }
    local height = theme.textSize("0", theme.font.rounded, 14).h
    local canvas = hs.canvas.new(innerCorner(entry.frame, entry.area))
    canvas:level(hs.canvas.windowLevels.overlay)
    canvas:appendElements(
      {
        type = "rectangle",
        action = "fill",
        fillColor = entry.focused and colors.accent or colors.fill,
        roundedRectRadii = rounded(8),
        frame = box,
      },
      {
        type = "rectangle",
        action = "stroke",
        strokeColor = entry.focused and colors.hairline or colors.ring,
        strokeWidth = 1,
        roundedRectRadii = rounded(7.5),
        frame = inset(box, 0.5),
      },
      label(
        tostring(entry.index),
        theme.font.rounded,
        14,
        entry.focused and colors.onAccent or colors.text,
        { x = 0, y = (CORNER_BADGE - height) / 2, w = CORNER_BADGE, h = height },
        "center"
      )
    )
    canvas:show()
    table.insert(cornerCanvases, canvas)
  end
end

function ui.hideOverlays()
  if countdownTimer then countdownTimer:stop() end
  countdownTimer = nil
  if overlayCanvas then overlayCanvas:delete() end
  overlayCanvas = nil
end

--- Draws reading navigation on `screen`: a number badge on each cluster
--- window, the highlighted one outlined with the rest of the screen dimmed,
--- and the capture pill, whose countdown restarts with every call.
--- entries: { index, frame, highlighted }; pill: { title, groups } to say
--- something other than navigation in the pill.
function ui.showOverlays(screen, entries, pill)
  local full = screen:fullFrame()
  local area = shifted(screen:frame(), full)
  local preview
  local highlightedIndex
  for _, entry in ipairs(entries) do
    if entry.highlighted then
      preview = shifted(entry.frame, full)
      highlightedIndex = entry.index
    end
  end

  local list = {}
  if preview then
    append(list, dim(full, preview))
    append(list, outline(preview))
  end
  for _, entry in ipairs(entries) do
    if not entry.highlighted then
      local elements, box = badge(entry.index, shifted(entry.frame, full), false)
      if not (preview and overlaps(box, preview)) then append(list, elements) end
    end
  end
  if preview then append(list, (badge(highlightedIndex, preview, true))) end
  local count = 0
  for _, entry in ipairs(entries) do count = math.max(count, entry.index) end
  local pillElements, barIndex = capturePill(area, count, highlightedIndex, pill or navigationPill())
  append(list, pillElements)

  if not overlayCanvas then
    overlayCanvas = hs.canvas.new(full)
    overlayCanvas:level(hs.canvas.windowLevels.overlay)
  end
  overlayCanvas:frame(full)
  overlayCanvas:replaceElements(list)
  overlayCanvas:show()

  local bar = list[barIndex].frame
  local seconds = navigationConfig.timeout_seconds
  local started = hs.timer.secondsSinceEpoch()
  if countdownTimer then countdownTimer:stop() end
  countdownTimer = hs.timer.doEvery(0.25, function()
    local left = math.max(0, 1 - (hs.timer.secondsSinceEpoch() - started) / seconds)
    overlayCanvas[barIndex].frame = { x = bar.x, y = bar.y, w = bar.w * left, h = bar.h }
  end)
end

--- Outlines a window for a moment, inside its frame so it never bleeds onto
--- the window next to it, with a chip saying "2 of 3" and its title.
function ui.flash(frame, position, count, title)
  if flashTimer then flashTimer:stop() end
  if flashCanvas then flashCanvas:delete() end
  local colors = theme.overlay
  local width = theme.outlineWidth
  local radius = theme.radius.window
  local box = { x = 0, y = 0, w = frame.w, h = frame.h }
  local function glowRing(alpha, offset)
    return {
      type = "rectangle",
      action = "stroke",
      strokeColor = { red = colors.accent.red, green = colors.accent.green, blue = colors.accent.blue, alpha = alpha },
      strokeWidth = width,
      roundedRectRadii = rounded(math.max(radius - offset, 2)),
      frame = inset(box, offset),
    }
  end
  local list = {
    glowRing(0.12, 1 + width * 2.5),
    glowRing(0.30, 1 + width * 1.5),
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = colors.accent,
      strokeWidth = width,
      roundedRectRadii = rounded(radius - 1 - width / 2),
      frame = inset(box, 1 + width / 2),
    },
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = colors.hairline,
      strokeWidth = 1,
      roundedRectRadii = rounded(radius - 0.5),
      frame = inset(box, 0.5),
    },
  }

  local positionText = position .. " of " .. count
  local positionWidth = math.ceil(theme.textSize(positionText, theme.font.rounded, 13).w)
  local titleWidth = math.min(math.ceil(theme.textSize(title, theme.font.medium, 13).w) + 2, frame.w - positionWidth - 120)
  local chipWidth = 12 + positionWidth + 8 + 1 + 8 + titleWidth + 12
  local chip = { x = (frame.w - chipWidth) / 2, y = 16, w = chipWidth, h = 30 }
  append(list, {
    {
      type = "rectangle",
      action = "fill",
      fillColor = colors.fill,
      roundedRectRadii = rounded(15),
      frame = chip,
      withShadow = true,
      shadow = theme.shadow(colors.shadow, 9, 6),
    },
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = colors.ring,
      strokeWidth = 1,
      roundedRectRadii = rounded(14.5),
      frame = inset(chip, 0.5),
    },
    label(positionText, theme.font.rounded, 13, colors.accent, { x = chip.x + 12, y = chip.y + 6.5, w = positionWidth + 4, h = 18 }),
    {
      type = "rectangle",
      action = "fill",
      fillColor = { white = 1, alpha = 0.18 },
      frame = { x = chip.x + 12 + positionWidth + 8, y = chip.y + 8, w = 1, h = 14 },
    },
    label(title, theme.font.medium, 13, colors.text, { x = chip.x + chipWidth - 12 - titleWidth, y = chip.y + 6.5, w = titleWidth, h = 18 }),
  })

  flashCanvas = hs.canvas.new(frame)
  flashCanvas:level(hs.canvas.windowLevels.overlay)
  flashCanvas:appendElements(list)
  flashCanvas:show(FLASH_FADE_IN)
  local canvas = flashCanvas
  flashTimer = hs.timer.doAfter(FLASH_FADE_IN + FLASH_HOLD, function()
    flashCanvas = nil
    flashTimer = nil
    canvas:delete(FLASH_FADE_OUT)
  end)
end

return ui
