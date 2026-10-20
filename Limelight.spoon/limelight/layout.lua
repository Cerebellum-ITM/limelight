local layout = {}

local function frameIn(area, unit)
  return {
    x = area.x + unit[1] * area.w,
    y = area.y + unit[2] * area.h,
    w = unit[3] * area.w,
    h = unit[4] * area.h,
  }
end

local function isClose(a, b, tolerance)
  return math.abs(a.x - b.x) <= tolerance
    and math.abs(a.y - b.y) <= tolerance
    and math.abs(a.w - b.w) <= tolerance
    and math.abs(a.h - b.h) <= tolerance
end

-- The next frame follows the one the window already occupies, so cycling
-- needs no memory of the previous key press.
function layout.apply(units, tolerance)
  local window = hs.window.focusedWindow()
  if not window then return end
  local area = window:screen():frame()
  local current = window:frame()
  local nextIndex = 1
  for index, unit in ipairs(units) do
    if isClose(frameIn(area, unit), current, tolerance) then
      nextIndex = index % #units + 1
      break
    end
  end
  window:setFrame(frameIn(area, units[nextIndex]))
end

-- Keeps the window's position and size proportional to the new screen.
function layout.moveToNextScreen()
  local window = hs.window.focusedWindow()
  if not window then return end
  window:moveToScreen(window:screen():next(), false, true)
end

return layout
