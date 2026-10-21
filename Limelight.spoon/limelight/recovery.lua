local clusters = require("limelight.clusters")
local picker = require("limelight.picker")

local recovery = {}

local nextPrompt

-- hs.window.allWindows() and hs.window.get() walk every app (over a second
-- with many apps open), so each pass lists the windows once and reuses it.
local function candidatesFor(windows, bundleID, taken)
  local list = {}
  for _, window in ipairs(windows) do
    if window:isStandard() and not taken[window:id()] and clusters.bundleOf(window) == bundleID then
      table.insert(list, window)
    end
  end
  return list
end

-- Exact title matches win; the rest pair up by position, so the leftmost
-- missing slot gets the leftmost unclaimed window.
local function match(entries, candidates)
  local free = { table.unpack(candidates) }
  local unmatched = {}
  for _, entry in ipairs(entries) do
    local found
    for index, window in ipairs(free) do
      if window:title() == entry.slot.title then
        found = table.remove(free, index)
        break
      end
    end
    if found then clusters.assign(entry.slot, found) else table.insert(unmatched, entry.slot) end
  end
  clusters.sortByPosition(unmatched, function(slot) return slot.frame end)
  clusters.sortByPosition(free, function(window) return window:frame() end)
  for index, slot in ipairs(unmatched) do clusters.assign(slot, free[index]) end
end

--- Reattaches every slot to a live window: first by window ID, then, per app,
--- by counting (as many open windows as missing slots means they are the same
--- ones). A slot whose app still lists its windows without this one lost it
--- because it was closed, so the slot is removed instead of taking another
--- window; an app that lists no windows (busy) leaves its slots untouched.
--- Returns the slots it could not settle, each as { cluster, slot }. Slots
--- whose app has no open window are left alone and not returned.
function recovery.resolve()
  local windows = hs.window.allWindows()
  local byID = {}
  for _, window in ipairs(windows) do byID[window:id()] = window end

  local taken = {}
  local pending = {}
  local apps = {}
  local closed = {}
  for _, cluster in ipairs(clusters.all()) do
    for _, slot in ipairs(cluster.slots) do
      local window = slot.windowID and byID[slot.windowID]
      local state = "open"
      if not (window and clusters.bundleOf(window) == slot.bundleID) then state, window = clusters.lookup(slot) end
      if state == "open" then
        clusters.assign(slot, window)
        taken[window:id()] = true
      elseif state == "closed" then
        table.insert(closed, { cluster = cluster, slot = slot })
      elseif state == "unknown" then
        slot.window = nil
      else
        slot.window = nil
        local app = slot.bundleID or ""
        if not pending[app] then
          pending[app] = {}
          table.insert(apps, app)
        end
        table.insert(pending[app], { cluster = cluster, slot = slot })
      end
    end
  end

  for _, entry in ipairs(closed) do clusters.removeSlot(entry.cluster, entry.slot) end

  local unresolved = {}
  for _, app in ipairs(apps) do
    local entries = pending[app]
    local candidates = candidatesFor(windows, entries[1].slot.bundleID, taken)
    if #candidates == #entries then
      match(entries, candidates)
      for _, window in ipairs(candidates) do taken[window:id()] = true end
    elseif #candidates > 0 then
      for _, entry in ipairs(entries) do table.insert(unresolved, entry) end
    end
  end
  clusters.persist()
  return unresolved
end

--- Walks the unresolved slots one by one with a search limited to the slot's
--- app. Escape skips a slot; "Remove this slot" unbinds it. Calls onDone at
--- the end.
function recovery.reassign(unresolved, onDone)
  local function prompt(position)
    local entry = unresolved[position]
    if not entry then
      clusters.persist()
      return onDone()
    end

    local slotNumber
    for index, slot in ipairs(entry.cluster.slots) do
      if slot == entry.slot then slotNumber = index end
    end
    local screen = clusters.screenOf(entry.cluster)
    local choices = {}
    local byID = {}
    for _, window in ipairs(candidatesFor(hs.window.allWindows(), entry.slot.bundleID, clusters.takenWindowIDs())) do
      byID[window:id()] = window
      table.insert(choices, { windowID = window:id() })
    end
    table.insert(choices, {
      text = "Remove this slot",
      subText = "Unbind it from its cluster",
      remove = true,
      slot = slotNumber,
      slots = #entry.cluster.slots,
      screen = screen and screen:name() or "",
      pickLabel = "Remove slot",
    })

    local appName = entry.slot.bundleID and hs.application.nameForBundleID(entry.slot.bundleID)
    picker.show({
      choices = choices,
      windowsByID = byID,
      placeholder = appName and "Search " .. appName .. " windows" or "Search windows",
      context = {
        text = "Window was",
        quote = entry.slot.title,
        rest = string.format("(%d of %d): pick it again", position, #unresolved),
        step = position,
        steps = #unresolved,
      },
      pickLabel = "Assign to slot " .. slotNumber,
      cancelLabel = "skip slot",
      onChoice = function(choice)
        if choice and choice.remove then
          clusters.removeSlot(entry.cluster, entry.slot)
        elseif choice then
          clusters.assign(entry.slot, byID[choice.windowID])
        end
        -- a short pause, so the next slot reads as a new search
        nextPrompt = hs.timer.doAfter(0.2, function() prompt(position + 1) end)
      end,
    })
  end
  prompt(1)
end

return recovery
