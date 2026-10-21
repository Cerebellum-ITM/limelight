local clusters = require("limelight.clusters")
local commands = require("limelight.commands")
local ui = require("limelight.ui")

local claude = {}

local BUNDLE_ID = "com.anthropic.claudefordesktop"

-- Claude Desktop's accessibility and menu labels, as its Spanish UI shows
-- them. Claude updates rename them now and then; this table is the one place
-- to fix. Menu entries list every title the item takes (they flip between
-- "Mostrar" and "Ocultar" with the state of the key window).
local LABELS = {
  -- each open panel has a toolbar "Controles de <panel>"
  panel_toolbar = "^Controles de (.+)$",
  -- "Plugin" is the user's own panel mod, shown as "Agentes"
  panel_names = { Plugin = "Agentes" },
  expand = "Expandir",
  collapse = "Contraer",
  close_panel = "Cerrar",
  -- the placement menu of the Expandir/Contraer button, one checked item per
  -- group. Expanded is the same as Relleno, with no Mover item checked;
  -- collapsing brings the panel back to its Mover placement in Mosaico.
  placements = {
    { name = "Move left", group = "placement", label = "Mover a la izquierda" },
    { name = "Move right", group = "placement", label = "Mover a la derecha" },
    { name = "Move to top", group = "placement", label = "Mover al inicio" },
    { name = "Move to bottom", group = "placement", label = "Mover al final" },
    { name = "Fill", group = "arrangement", label = "Relleno" },
    { name = "Tile", group = "arrangement", label = "Mosaico" },
  },
  side_panel = "Panel lateral de la sesión",
  keep_on_top = "Mantener ventana al frente",
  prompt = "Prompt",
  view_menu = "Ver",
  menu = {
    sidebar = { "Mostrar barra lateral", "Ocultar barra lateral" },
    terminal = { "Mostrar terminal", "Ocultar terminal" },
    changes = { "Mostrar cambios", "Ocultar cambios" },
    browser = { "Mostrar navegador", "Ocultar navegador" },
    files = { "Mostrar archivos", "Ocultar archivos" },
    side_chat = { "Mostrar chat lateral", "Ocultar chat lateral" },
    next_split = { "Enfocar vista dividida siguiente" },
    previous_split = { "Enfocar vista dividida anterior" },
  },
}

local PLACEMENT_BY_LABEL = {}
for _, placement in ipairs(LABELS.placements) do PLACEMENT_BY_LABEL[placement.label] = placement end

-- Claude relayouts its panels for a moment after its window is resized, and
-- values set before that are lost.
local APPLY_DELAY_SECONDS = 0.4
-- the placement menu shows up in the tree a moment after AXShowMenu
local MENU_DELAY_SECONDS = 0.25
local ESCAPE_DELAY_SECONDS, ESCAPE_TRIES = 0.15, 3
-- Claude's tree is about 30 levels deep and a few thousand nodes.
local SEARCH_DEPTH, SEARCH_NODES = 45, 8000

local isEnlarged
local pending = {} -- window ID -> timer applying a saved layout
local queue = {}
-- referenced so they are not collected before they fire
local queueTimer, menuTimer

function claude.setup(isEnlargedSlot)
  isEnlarged = isEnlargedSlot
end

function claude.isClaude(window)
  return window ~= nil and clusters.bundleOf(window) == BUNDLE_ID
end

local function notFound(what)
  ui.toast("Claude control not found:", nil, what)
end

local function labelOf(element)
  return element:attributeValue("AXDescription") or element:attributeValue("AXTitle")
end

local function hasRole(element, role, label)
  return element:attributeValue("AXRole") == role and (label == nil or labelOf(element) == label)
end

-- Depth-first and bounded, since an unbounded walk of an Electron window can
-- take seconds. Nothing is cached: the tree changes with every panel toggle.
-- Matches are not descended into.
local function search(root, matches, limit)
  local found, visited = {}, 0
  local function walk(element, depth)
    visited = visited + 1
    if depth > SEARCH_DEPTH or visited > SEARCH_NODES or #found >= limit then return end
    if matches(element) then return table.insert(found, element) end
    for _, child in ipairs(element:attributeValue("AXChildren") or {}) do walk(child, depth + 1) end
  end
  walk(root, 0)
  return found
end

local function find(root, role, label)
  return search(root, function(element) return hasRole(element, role, label) end, 1)[1]
end

local function element(window, role, label)
  local found = find(hs.axuielement.windowElement(window), role, label)
  if not found then notFound(label) end
  return found
end

local function openPanels(window)
  local toolbars = search(hs.axuielement.windowElement(window), function(candidate)
    return hasRole(candidate, "AXToolbar") and (labelOf(candidate) or ""):match(LABELS.panel_toolbar) ~= nil
  end, math.huge)
  local panels = {}
  for _, toolbar in ipairs(toolbars) do
    local id = labelOf(toolbar):match(LABELS.panel_toolbar)
    local toggle = search(toolbar, function(candidate)
      local label = labelOf(candidate)
      return hasRole(candidate, "AXPopUpButton") and (label == LABELS.expand or label == LABELS.collapse)
    end, 1)[1]
    if toggle then
      table.insert(panels, {
        name = LABELS.panel_names[id] or id,
        toolbar = toolbar,
        toggle = toggle,
        expanded = labelOf(toggle) == LABELS.collapse,
      })
    end
  end
  return panels
end

local function panelNamed(window, name)
  for _, panel in ipairs(openPanels(window)) do
    if panel.name == name then return panel end
  end
  notFound(name)
end

-- Menu work runs one step at a time across every Claude window, so two
-- placement menus are never open at once and Escape cannot reach the wrong
-- one. A step calls its done argument when it is finished, on every path.
local function runNext()
  local step = queue[1]
  if not step then return end
  step(function()
    table.remove(queue, 1)
    queueTimer = hs.timer.doAfter(MENU_DELAY_SECONDS, runNext)
  end)
end

local function enqueue(step)
  table.insert(queue, step)
  if #queue == 1 then runNext() end
end

-- The menu ignores the first Escape after opening through accessibility, so
-- Escape is sent again while it is still there. Each check comes first: an
-- Escape with the menu gone would reach the chat.
local function closeMenu(window, menu, done, tries)
  tries = tries or ESCAPE_TRIES
  menuTimer = hs.timer.doAfter(ESCAPE_DELAY_SECONDS, function()
    if tries == 0 or not find(menu, "AXCheckBox") then return done() end
    hs.eventtap.keyStroke({}, "escape", nil, window:application())
    closeMenu(window, menu, done, tries - 1)
  end)
end

local function isChecked(checkbox)
  return checkbox:attributeValue("AXValue") == 1
end

local function setChecked(checkbox, checked)
  if isChecked(checkbox) ~= checked then checkbox:performAction("AXPress") end
end

-- The menu opens inside the panel's toolbar; use(menu) runs once it is there,
-- and the menu is closed afterwards if picking an item did not close it.
local function withPlacementMenu(window, panelName, done, use)
  local panel = panelNamed(window, panelName)
  if not panel then return done() end
  panel.toggle:performAction("AXShowMenu")
  menuTimer = hs.timer.doAfter(MENU_DELAY_SECONDS, function()
    use(panel.toolbar)
    closeMenu(window, panel.toolbar, done)
  end)
end

local function choosePlacement(window, panelName, placement, done)
  withPlacementMenu(window, panelName, done, function(menu)
    local item = find(menu, "AXCheckBox", placement.label)
    if not item then return notFound(placement.label) end
    -- a checked item keeps the menu open when pressed, and changes nothing
    if not isChecked(item) then item:performAction("AXPress") end
  end)
end

local function readPlacement(window, panelName, done, use)
  withPlacementMenu(window, panelName, done, function(menu)
    local current = {}
    local checked = search(menu, function(candidate)
      return hasRole(candidate, "AXCheckBox") and isChecked(candidate)
    end, math.huge)
    for _, item in ipairs(checked) do
      local placement = PLACEMENT_BY_LABEL[labelOf(item)]
      if placement then current[placement.group] = placement.label end
    end
    use(current)
  end)
end

local function setExpanded(window, panelName, expanded)
  local panel = panelNamed(window, panelName)
  if panel and panel.expanded ~= expanded then panel.toggle:performAction("AXPress") end
end

local function closePanel(window, panelName)
  local panel = panelNamed(window, panelName)
  if not panel then return end
  local button = find(panel.toolbar, "AXButton", LABELS.close_panel)
  if not button then return notFound(LABELS.close_panel) end
  button:performAction("AXPress")
end

local function toggleCheckbox(window, label)
  local checkbox = element(window, "AXCheckBox", label)
  if checkbox then checkbox:performAction("AXPress") end
end

local function focusPrompt(window)
  local prompt = element(window, "AXTextArea", LABELS.prompt)
  if prompt then prompt:setAttributeValue("AXFocused", true) end
end

-- Menu items act on the app's key window, so the target is focused first.
local function selectMenuItem(window, titles)
  window:focus()
  local app = window:application()
  for _, title in ipairs(titles) do
    local path = { LABELS.view_menu, title }
    local item = app:findMenuItem(path)
    if item then
      if not item.enabled then return ui.toast("Not available here:", nil, title) end
      return app:selectMenuItem(path)
    end
  end
  notFound(LABELS.view_menu .. " > " .. titles[1])
end

local function panelState(slot)
  return isEnlarged(slot) and "enlarged" or "grid"
end

local function saveLayout(window)
  local _, slot = clusters.slotOf(window)
  if not slot then return ui.toast("Only cluster windows remember panel layouts") end
  -- an expanded panel hides the session toolbar; side_panel stays nil then
  local sidePanel = find(hs.axuielement.windowElement(window), "AXCheckBox", LABELS.side_panel)
  local layout = { side_panel = sidePanel and isChecked(sidePanel), panels = {} }
  for _, panel in ipairs(openPanels(window)) do
    local saved = { expanded = panel.expanded }
    layout.panels[panel.name] = saved
    enqueue(function(done)
      readPlacement(window, panel.name, done, function(current)
        saved.placement = current.placement
      end)
    end)
  end
  enqueue(function(done)
    local state = panelState(slot)
    slot.panels = slot.panels or {}
    slot.panels[state] = layout
    clusters.persist()
    ui.toast("Panel layout saved", "check", state == "enlarged" and "for enlarged" or "for the grid")
    done()
  end)
end

--- Applies the panel layout saved for the slot's current state, a moment
--- after its window moved; slots without one are left alone, and so are saved
--- panels the window does not have open.
function claude.applyLayout(slot)
  local window = slot.window
  local layout = slot.panels and slot.panels[panelState(slot)]
  if not (layout and claude.isClaude(window)) then return end
  local id = window:id()
  if pending[id] then pending[id]:stop() end
  pending[id] = hs.timer.doAfter(APPLY_DELAY_SECONDS, function()
    pending[id] = nil
    local open = {}
    for _, panel in ipairs(openPanels(window)) do open[panel.name] = true end
    for name, saved in pairs(layout.panels or {}) do
      if open[name] then
        local placement = PLACEMENT_BY_LABEL[saved.placement or ""]
        if placement then
          enqueue(function(done) choosePlacement(window, name, placement, done) end)
        end
        -- after the placement: choosing one collapses an expanded panel
        enqueue(function(done)
          setExpanded(window, name, saved.expanded)
          done()
        end)
      end
    end
    if layout.side_panel ~= nil then
      enqueue(function(done)
        local sidePanel = find(hs.axuielement.windowElement(window), "AXCheckBox", LABELS.side_panel)
        if sidePanel then setChecked(sidePanel, layout.side_panel) end
        done()
      end)
    end
  end)
end

local function menuCommand(name, titles)
  return {
    kind = "panel",
    name = name,
    label = "Toggle",
    description = "View menu: " .. titles[1],
    run = function(window) selectMenuItem(window, titles) end,
  }
end

local function addPanelCommands(list, panel)
  local name = panel.name
  local action = panel.expanded and "Collapse" or "Expand"
  table.insert(list, {
    kind = "enlarge",
    name = name .. ": " .. action,
    label = action,
    description = "Panel button: " .. (panel.expanded and LABELS.collapse or LABELS.expand),
    run = function(window) setExpanded(window, name, not panel.expanded) end,
  })
  for _, placement in ipairs(LABELS.placements) do
    table.insert(list, {
      kind = "layout",
      name = name .. ": " .. placement.name,
      label = placement.name,
      description = "Panel menu: " .. placement.label,
      run = function(window)
        enqueue(function(done) choosePlacement(window, name, placement, done) end)
      end,
    })
  end
end

local function panelCommands(window)
  local list, closeRows = {}, {}
  for _, panel in ipairs(openPanels(window)) do
    addPanelCommands(list, panel)
    table.insert(closeRows, {
      kind = "close",
      name = panel.name .. ": Close",
      label = "Close panel",
      description = "Panel button: " .. LABELS.close_panel,
      run = function(target) closePanel(target, panel.name) end,
    })
  end
  table.insert(list, {
    kind = "panel",
    name = "Toggle session side panel",
    label = "Toggle",
    description = "Session toolbar: " .. LABELS.side_panel,
    run = function(target) toggleCheckbox(target, LABELS.side_panel) end,
  })
  local menu = LABELS.menu
  table.insert(list, menuCommand("Show/hide sidebar", menu.sidebar))
  table.insert(list, menuCommand("Show/hide terminal", menu.terminal))
  table.insert(list, menuCommand("Show/hide changes", menu.changes))
  table.insert(list, menuCommand("Show/hide browser", menu.browser))
  table.insert(list, menuCommand("Show/hide files", menu.files))
  table.insert(list, menuCommand("Show/hide side chat", menu.side_chat))
  table.insert(list, {
    kind = "split",
    name = "Focus next split view",
    label = "Focus",
    description = "View menu: " .. menu.next_split[1],
    run = function(target) selectMenuItem(target, menu.next_split) end,
  })
  table.insert(list, {
    kind = "split",
    name = "Focus previous split view",
    label = "Focus",
    description = "View menu: " .. menu.previous_split[1],
    run = function(target) selectMenuItem(target, menu.previous_split) end,
  })
  table.insert(list, {
    kind = "prompt",
    name = "Focus prompt",
    label = "Focus",
    description = "Puts the cursor in the message box",
    run = focusPrompt,
  })
  table.insert(list, {
    kind = "pin",
    name = "Keep window on top",
    label = "Toggle",
    description = "Session toolbar: " .. LABELS.keep_on_top,
    run = function(target) toggleCheckbox(target, LABELS.keep_on_top) end,
  })
  table.insert(list, {
    kind = "save",
    name = "Save panel layout",
    label = "Save",
    description = "Each panel's expanded state and placement, and the side panel, restored when this window is in the grid or enlarged again",
    run = saveLayout,
  })
  -- last, so Enter on a fresh list never closes a panel: Claude has no
  -- command to bring one back
  for _, row in ipairs(closeRows) do table.insert(list, row) end
  return list
end

function claude.showPanels()
  local window = hs.window.focusedWindow()
  if not claude.isClaude(window) then return ui.toast("Not a Claude window") end
  local list = panelCommands(window)
  for _, command in ipairs(list) do
    local run = command.run
    command.run = function() run(window) end
  end
  commands.show(list, window:screen())
end

return claude
