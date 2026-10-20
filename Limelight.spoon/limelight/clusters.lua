local clusters = {}

-- Left edges within the same bucket count as one column, so windows stacked
-- in a column are numbered top to bottom despite small horizontal offsets.
local COLUMN_BUCKET = 40

local storePath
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

local function sortSlots(cluster)
  clusters.sortByPosition(cluster.slots, function(slot) return slot.frame end)
end

function clusters.load(path)
  storePath = path
  byScreen = hs.fs.attributes(path) and hs.json.read(path) or {}
  for screenID, cluster in pairs(byScreen) do
    cluster.screenID = screenID
    cluster.slots = cluster.slots or {}
  end
end

function clusters.persist()
  local data = {}
  for screenID, cluster in pairs(byScreen) do
    local slots = {}
    for _, slot in ipairs(cluster.slots) do
      table.insert(slots, {
        frame = slot.frame,
        bundleID = slot.bundleID,
        title = slot.title,
        windowID = slot.windowID,
      })
    end
    data[screenID] = { slots = slots }
  end
  hs.json.write(data, storePath, true, true)
end

function clusters.all()
  local list = {}
  for _, cluster in pairs(byScreen) do table.insert(list, cluster) end
  return list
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

function clusters.assign(slot, window)
  slot.window = window
  slot.windowID = window:id()
  slot.title = window:title()
end

function clusters.removeSlot(cluster, slot)
  for index, candidate in ipairs(cluster.slots) do
    if candidate == slot then
      table.remove(cluster.slots, index)
      break
    end
  end
  if #cluster.slots == 0 then byScreen[cluster.screenID] = nil end
  clusters.persist()
end

-- Returns whether the window ended up bound, its slot, and its number.
function clusters.toggleBind(window)
  local cluster, slot = clusters.slotOf(window)
  if slot then
    clusters.removeSlot(cluster, slot)
    return false, slot
  end

  local screenID = window:screen():getUUID()
  cluster = byScreen[screenID] or { screenID = screenID, slots = {} }
  byScreen[screenID] = cluster
  slot = { frame = rect(window:frame()), bundleID = clusters.bundleOf(window) }
  clusters.assign(slot, window)
  table.insert(cluster.slots, slot)
  sortSlots(cluster)
  clusters.persist()

  for index, candidate in ipairs(cluster.slots) do
    if candidate == slot then return true, slot, index end
  end
end

function clusters.save(cluster, isDisplaced)
  for _, slot in ipairs(cluster.slots) do
    if slot.window and not isDisplaced(slot) then
      slot.frame = rect(slot.window:frame())
      slot.title = slot.window:title()
    end
  end
  sortSlots(cluster)
  clusters.persist()
end

return clusters
