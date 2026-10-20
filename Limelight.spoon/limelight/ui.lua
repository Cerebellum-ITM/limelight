local ui = {}

local EDGES = { center = 0, top = 1, bottom = 2 }
local TITLES = { layout = "Layout", reading = "Reading" }
local BADGE_SIZE = 56
local BADGE_COLOR = { red = 0.1, green = 0.1, blue = 0.1, alpha = 0.85 }
local HIGHLIGHT_COLOR = { red = 1, green = 0.75, blue = 0.2, alpha = 0.95 }
local FLASH_SECONDS = 0.35

local toastConfig
local menubar
local currentMode
local overlays = {}
local flashCanvas
local flashTimer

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

function ui.toast(text)
  hs.alert.closeAll(0)
  hs.alert.show(text, { atScreenEdge = EDGES[toastConfig.position], textSize = 20 }, hs.screen.mainScreen(), toastConfig.seconds)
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
