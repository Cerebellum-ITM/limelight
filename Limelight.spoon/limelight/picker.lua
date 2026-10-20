local picker = {}

local ROWS = 6
-- hs.chooser has no callback for a highlight change, so the selection is polled
-- while it is open.
local POLL_SECONDS = 0.1
local FALLBACK_SIZE = { w = 600, h = 80 }

local chooser
local poller
local preview
local shownID

local function clearPreview()
  if preview then preview:delete() end
  preview = nil
end

-- Below the chooser, which opens near the top and reaches past the middle.
local function previewArea()
  local screen = hs.screen.mainScreen():frame()
  return { x = screen.x + screen.w * 0.1, y = screen.y + screen.h * 0.6, w = screen.w * 0.8, h = screen.h * 0.37 }
end

local function fitted(size, area)
  local scale = math.min(area.w / size.w, area.h / size.h, 1)
  local w, h = size.w * scale, size.h * scale
  return { x = area.x + (area.w - w) / 2, y = area.y, w = w, h = h }
end

local function snapshotCanvas(image, area)
  local canvas = hs.canvas.new(fitted(image:size(), area))
  canvas:appendElements(
    { type = "image", image = image, imageScaling = "scaleToFit" },
    { type = "rectangle", action = "stroke", strokeColor = { white = 1, alpha = 0.6 }, strokeWidth = 2 }
  )
  return canvas
end

local function titleCanvas(title, area)
  local canvas = hs.canvas.new({
    x = area.x + (area.w - FALLBACK_SIZE.w) / 2,
    y = area.y,
    w = FALLBACK_SIZE.w,
    h = FALLBACK_SIZE.h,
  })
  canvas:appendElements(
    {
      type = "rectangle",
      action = "fill",
      fillColor = { white = 0.1, alpha = 0.9 },
      roundedRectRadii = { xRadius = 12, yRadius = 12 },
    },
    {
      type = "text",
      text = title,
      textSize = 20,
      textColor = { white = 1 },
      textAlignment = "center",
      frame = { x = 0, y = 26, w = FALLBACK_SIZE.w, h = 40 },
    }
  )
  return canvas
end

local function showPreview(window)
  local area = previewArea()
  -- snapshot() is nil without Screen Recording permission or for a window on
  -- another Space; the title still tells similar windows apart.
  local image = window:snapshot()
  preview = image and snapshotCanvas(image, area) or titleCanvas(window:title(), area)
  preview:level(hs.canvas.windowLevels.overlay)
  preview:show()
end

local function refresh(windowsByID)
  local row = chooser:selectedRowContents()
  local id = row and row.windowID
  if id == shownID then return end
  shownID = id
  clearPreview()
  if id and windowsByID[id] then showPreview(windowsByID[id]) end
end

-- What a row says about a window, and what typing matches against: its
-- title; the monitor only stands in for an untitled window.
function picker.label(window)
  local title = window:title()
  return title ~= "" and title or window:screen():name()
end

--- Opens a chooser that filters as you type (app name and window title) and
--- shows a snapshot of the highlighted window below it. Choices may carry a
--- `windowID` key into `windowsByID`. `onChoice` gets the chosen row, or nil
--- when the chooser is dismissed.
function picker.show(options)
  chooser = hs.chooser.new(options.onChoice)
  chooser:searchSubText(true)
  chooser:rows(ROWS)
  chooser:placeholderText(options.placeholder)
  chooser:choices(options.choices)
  chooser:showCallback(function()
    shownID = nil
    poller = hs.timer.doEvery(POLL_SECONDS, function() refresh(options.windowsByID) end)
  end)
  chooser:hideCallback(function()
    poller:stop()
    clearPreview()
  end)
  chooser:show()
end

return picker
