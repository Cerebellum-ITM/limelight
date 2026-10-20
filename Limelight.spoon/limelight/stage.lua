local stage = {}

stage.FULL = { id = "full", label = "Full", main = { 0, 0, 1, 1 } }

local function scaled(area, unit)
  return {
    x = area.x + unit[1] * area.w,
    y = area.y + unit[2] * area.h,
    w = unit[3] * area.w,
    h = unit[4] * area.h,
  }
end

--- Frames for an enlarged window and its companions inside `area`. The
--- layout's `side` area is shared by the companions, split along its longer
--- edge (a bottom strip into columns, a right column into rows).
function stage.frames(layout, area, companionCount)
  local main = scaled(area, layout.main)
  if not layout.side or companionCount == 0 then return main, {} end

  local side = scaled(area, layout.side)
  local frames = {}
  for index = 1, companionCount do
    if side.w >= side.h then
      local width = side.w / companionCount
      frames[index] = { x = side.x + (index - 1) * width, y = side.y, w = width, h = side.h }
    else
      local height = side.h / companionCount
      frames[index] = { x = side.x, y = side.y + (index - 1) * height, w = side.w, h = height }
    end
  end
  return main, frames
end

return stage
