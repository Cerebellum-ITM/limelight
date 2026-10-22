local clusters = {}

-- Left edges within the same bucket count as one column, so windows stacked
-- in a column are numbered top to bottom despite small horizontal offsets.
local COLUMN_BUCKET = 40

local storePath
local layoutMode
local byScreen = {}

local function rect(frame)
  return { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
end

function clusters.bundleOf(window)
  local app = window:application()
  return app and app:bundleID()
end

function clusters.sortByPosition(list, frameOf)
  table.sort(list, function(a, b)
    local fa, fb = frameOf(a), frameOf(b)
    local columnA, columnB = math.floor(fa.x / COLUMN_BUCKET), math.floor(fb.x / COLUMN_BUCKET)
    if columnA ~= columnB then return columnA < columnB end
    if fa.y ~= fb.y then return fa.y < fb.y end
    return fa.x < fb.x
  end)
end

-- Columns before rows, since monitors are wider than tall: 2 -> 2x1,
-- 3 -> 3x1, 4 -> 2x2, 5-6 -> 3x2, 7-9 -> 3x3.
local function gridShape(count)
  local columns = count <= 3 and count or math.ceil(math.sqrt(count))
  return columns, math.ceil(count / columns)
end

function clusters.arrange(cluster)
  local screen = clusters.screenOf(cluster)
  if layoutMode ~= "grid" or not screen or #cluster.slots == 0 then return end
  local area = screen:frame()
  local columns, rows = gridShape(#cluster.slots)
  local width, height = area.w / columns, area.h / rows
  for index, slot in ipairs(cluster.slots) do
    local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
    slot.frame = { x = area.x + column * width, y = area.y + row * height, w = width, h = height }
  end
end

local function reflow(cluster)
  if layoutMode == "grid" then
    clusters.arrange(cluster)
  else
    clusters.sortByPosition(cluster.slots, function(slot) return slot.frame end)
  end
end

-- "Cluster N" with the lowest N no other cluster uses.
local function defaultName()
  local taken = {}
  for _, cluster in pairs(byScreen) do
    if cluster.name then taken[cluster.name] = true end
  end
  local number = 1
  while taken["Cluster " .. number] do number = number + 1 end
  return "Cluster " .. number
end

function clusters.load(path, mode)
  storePath = path
  layoutMode = mode
  byScreen = hs.fs.attributes(path) and hs.json.read(path) or {}
  local unnamed = {}
  for screenID, cluster in pairs(byScreen) do
    cluster.screenID = screenID
    cluster.slots = cluster.slots or {}
    if not cluster.name then table.insert(unnamed, cluster) end
    clusters.arrange(cluster)
  end
  table.sort(unnamed, function(a, b) return a.screenID < b.screenID end)
  for _, cluster in ipairs(unnamed) do cluster.name = defaultName() end
end

-- The monitor's name is kept so a cluster whose monitor is unplugged can
-- still say where it lives.
function clusters.persist()
  local data = {}
  for screenID, cluster in pairs(byScreen) do
    local screen = clusters.screenOf(cluster)
    if screen then cluster.screenName = screen:name() end
    local slots = {}
    for _, slot in ipairs(cluster.slots) do
      table.insert(slots, {
        frame = slot.frame,
        bundleID = slot.bundleID,
        title = slot.title,
        windowID = slot.windowID,
        pid = slot.pid,
        cycle = slot.cycle,
        panels = slot.panels,
      })
    end
    data[screenID] = { name = cluster.name, screenName = cluster.screenName, slots = slots }
  end
  hs.json.write(data, storePath, true, true)
end

function clusters.all()
  local list = {}
  for _, cluster in pairs(byScreen) do table.insert(list, cluster) end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

function clusters.rename(cluster, name)
  cluster.name = name
  clusters.persist()
end

function clusters.screenOf(cluster)
  for _, screen in ipairs(hs.screen.allScreens()) do
    if screen:getUUID() == cluster.screenID then return screen end
  end
end

function clusters.active()
  local list = {}
  for _, cluster in pairs(byScreen) do
    if clusters.screenOf(cluster) then table.insert(list, cluster) end
  end
  return list
end

function clusters.forScreen(screen)
  return byScreen[screen:getUUID()]
end

function clusters.slotOf(window)
  local id = window:id()
  for _, cluster in pairs(byScreen) do
    for index, slot in ipairs(cluster.slots) do
      if slot.window and slot.window:id() == id then return cluster, slot, index end
    end
  end
end

function clusters.takenWindowIDs()
  local taken = {}
  for _, cluster in pairs(byScreen) do
    for _, slot in ipairs(cluster.slots) do
      if slot.window then taken[slot.window:id()] = true end
    end
  end
  return taken
end

-- The app's process ID tells a closed window (same process, window gone) from
-- a relaunched app (new process, every window ID changed).
function clusters.assign(slot, window)
  local app = window:application()
  slot.window = window
  slot.windowID = window:id()
  slot.title = window:title()
  slot.pid = app and app:pid()
end

-- The slot keeps its place in the cluster; what belonged to the old window
-- (its companions, layout cycle and panel layouts) does not carry over.
function clusters.replace(slot, window)
  slot.bundleID = clusters.bundleOf(window)
  slot.companions = nil
  slot.cycle = nil
  slot.panels = nil
  clusters.assign(slot, window)
  clusters.persist()
end

-- Windows trade cells: in a grid the cell follows the slot's place in the
-- list, while a saved layout keeps each frame where it was.
function clusters.swap(cluster, first, second)
  local slots = cluster.slots
  slots[first], slots[second] = slots[second], slots[first]
  if layoutMode == "grid" then
    clusters.arrange(cluster)
  else
    slots[first].frame, slots[second].frame = slots[second].frame, slots[first].frame
  end
  clusters.persist()
end

-- The window server lists every window on every Space, even behind the lock
-- screen.
local function isOnWindowServer(slot)
  for _, info in ipairs(hs.window.list(true)) do
    if info.kCGWindowNumber == slot.windowID and info.kCGWindowOwnerPID == slot.pid then return true end
  end
  return false
end

--- Asks the slot's own app where its window is: "open" (with the window),
--- "closed" (neither the app nor the window server lists it), "gone" (the app
--- quit or was relaunched) or "unknown". An app that is busy, or slow to
--- answer Accessibility, lists no windows at all, and a window on another
--- Space or behind the lock screen is not listed either; neither must ever
--- read as closed.
function clusters.lookup(slot)
  local app = slot.pid and hs.application.applicationForPID(slot.pid)
  if not app or app:bundleID() ~= slot.bundleID then return "gone" end
  local windows = app:allWindows()
  if #windows == 0 then return "unknown" end
  for _, window in ipairs(windows) do
    if window:id() == slot.windowID then return "open", window end
  end
  return isOnWindowServer(slot) and "unknown" or "closed"
end

local function translate(slots, from, to)
  for _, slot in ipairs(slots) do
    local f = slot.frame
    slot.frame = {
      x = to.x + (f.x - from.x) / from.w * to.w,
      y = to.y + (f.y - from.y) / from.h * to.h,
      w = f.w / from.w * to.w,
      h = f.h / from.h * to.h,
    }
  end
end

--- Moves `cluster` to `screen`. A cluster already there trades screens with
--- it rather than merging, so neither one's numbering changes. Grid frames are
--- recomputed for the new screen; saved frames keep their place in proportion.
--- Returns the cluster that came the other way, if any.
function clusters.moveToScreen(cluster, screen)
  local from = clusters.screenOf(cluster)
  local target = screen:getUUID()
  local other = byScreen[target]
  if layoutMode ~= "grid" then
    translate(cluster.slots, from:frame(), screen:frame())
    if other then translate(other.slots, screen:frame(), from:frame()) end
  end
  byScreen[cluster.screenID] = other
  if other then other.screenID = cluster.screenID end
  byScreen[target] = cluster
  cluster.screenID = target
  clusters.arrange(cluster)
  if other then clusters.arrange(other) end
  clusters.persist()
  return other
end

function clusters.removeSlot(cluster, slot)
  for index, candidate in ipairs(cluster.slots) do
    if candidate == slot then
      table.remove(cluster.slots, index)
      break
    end
  end
  if #cluster.slots == 0 then byScreen[cluster.screenID] = nil else reflow(cluster) end
  clusters.persist()
end

-- Returns whether the window ended up bound, its slot, its number and its
-- cluster.
function clusters.toggleBind(window)
  local cluster, slot = clusters.slotOf(window)
  if slot then
    clusters.removeSlot(cluster, slot)
    return false, slot, nil, cluster
  end

  local screenID = window:screen():getUUID()
  cluster = byScreen[screenID] or { screenID = screenID, name = defaultName(), slots = {} }
  byScreen[screenID] = cluster
  slot = { frame = rect(window:frame()), bundleID = clusters.bundleOf(window) }
  clusters.assign(slot, window)
  table.insert(cluster.slots, slot)
  reflow(cluster)
  clusters.persist()

  for index, candidate in ipairs(cluster.slots) do
    if candidate == slot then return true, slot, index, cluster end
  end
end

function clusters.save(cluster, isDisplaced)
  for _, slot in ipairs(cluster.slots) do
    if slot.window and not isDisplaced(slot) then
      slot.frame = rect(slot.window:frame())
      slot.title = slot.window:title()
    end
  end
  reflow(cluster)
  clusters.persist()
end

return clusters
