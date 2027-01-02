local _, BIT = ...
local UI = {}
BIT.GamePadUI = UI

local windows = setmetatable({}, { __mode = "k" })
local registered = setmetatable({}, { __mode = "k" })
local buttonFrames = setmetatable({}, { __mode = "k" })
local zonesByHost = setmetatable({}, { __mode = "k" })
local activeZoneByHost = setmetatable({}, { __mode = "k" })
local inCombat = BIT.InCombat

local function visible(frame)
  return frame and (frame.IsVisible and frame:IsVisible() or not frame.IsVisible and frame:IsShown())
end
local function onScreenKeyboardOpen()
  local kb = _G.ClassicConsoleGamepadUIKeyboard
  return type(kb) == "table" and type(kb.IsShown) == "function" and kb:IsShown() == true
end

function UI.ConsolePortActive()
  return ConsolePort and type(ConsolePort.IsCursorActive) == "function" and ConsolePort:IsCursorActive()
end

function UI.Register(frame)
  windows[frame] = true
  if not inCombat() and not registered[frame] and ConsolePort
      and type(ConsolePort.AddInterfaceCursorFrame) == "function" then
    registered[frame] = ConsolePort:AddInterfaceCursorFrame(frame) or nil
  end
end

function UI.EnableButtons(frame)
  buttonFrames[frame] = true
  if not inCombat() and type(frame.EnableGamePadButton) == "function" then
    frame:EnableGamePadButton(true)
    frame:SetPropagateKeyboardInput(true)
  end
end

function UI.Key(key)
  if ConsolePort and type(ConsolePort.GetFormattedButtonCombination) == "function" then
    local glyph = ConsolePort:GetFormattedButtonCombination(key, "")
    if glyph then return glyph end
  end
  return GetBindingText and GetBindingText(key, 1) or _G["KEY_" .. key] or key
end

function UI.Hint()
  if UI.ConsolePortActive() then return BIT.L("ConsolePort: D-pad: select · use the cursor's button hints") end
  return string.format(BIT.L("%s/%s: select  ·  %s/%s: move / adjust  ·  %s: activate  ·  %s: back"),
    UI.Key("PADDUP"), UI.Key("PADDDOWN"), UI.Key("PADDLEFT"), UI.Key("PADDRIGHT"), UI.Key("PAD1"), UI.Key("PAD2"))
end

local selected, selectionHost, mark
local function script(node, name, ...)
  local handler = node and node:GetScript(name)
  if handler then handler(node, ...) end
end

function UI.SelectedNode()
  return selected, selectionHost
end

function UI.Clear()
  if selected then
    script(selected, "OnLeave")
    if selected:IsObjectType("EditBox") == true and selected:HasFocus() then selected:ClearFocus() end
  end
  selected, selectionHost = nil, nil
  if mark then mark:Hide() end
end

-- Register ordered focus zones on a multi-pane window (e.g. top bar, sidebar, preview, content).
-- Each entry: { id = "sidebar", frame = frameObj }. Empty/hidden zones are skipped automatically.
function UI.SetZones(host, zoneList)
  zonesByHost[host] = zoneList
  activeZoneByHost[host] = nil
end

function UI.ActiveZone(host)
  return activeZoneByHost[host]
end

local function reveal(node, host)
  local scroll = node:GetParent()
  while scroll and scroll ~= host do
    if scroll:IsObjectType("ScrollFrame") then
      local top, bottom, high, low = node:GetTop(), node:GetBottom(), scroll:GetTop(), scroll:GetBottom()
      if top and bottom and high and low then
        local offset = scroll:GetVerticalScroll() or 0
        local nodeScale = (node.GetEffectiveScale and node:GetEffectiveScale()) or 1
        local scrollScale = (scroll.GetEffectiveScale and scroll:GetEffectiveScale()) or 1
        local scale = scrollScale > 0 and (nodeScale / scrollScale) or 1
        if top * scale > high then offset = offset - (top * scale - high) - 4
        elseif bottom * scale < low then offset = offset + (low - bottom * scale) + 4 end
        local range = (scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()) or 0
        scroll:SetVerticalScroll(math.max(0, math.min(range, offset)))
        if type(scroll.syncScroll) == "function" then scroll.syncScroll() end
      end
    end
    scroll = scroll:GetParent()
  end
end

local function focus(host, node, zoneId)
  UI.Clear()
  selected, selectionHost = node, host
  if zoneId then activeZoneByHost[host] = zoneId end
  if not mark then
    mark = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    mark:EnableMouse(false)
    local hasNineSlice = type(Enum) == "table" and Enum.UITextureSliceMode ~= nil
    if hasNineSlice and BIT.UI and BIT.UI.RoundBorder then
      BIT.UI.RoundBorder(mark, BIT.UI.COLOR and BIT.UI.COLOR.heading or { 1, 0.82, 0, 1 }, "BORDER", true)
    elseif type(mark.SetBackdrop) == "function" then
      mark:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
      mark:SetBackdropBorderColor(1, .82, 0, 1)
    end
    mark.actionHint = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mark.actionHint:SetPoint("RIGHT", mark, "RIGHT", -5, 0)
  end
  mark:SetParent(node)
  mark:ClearAllPoints()
  mark:SetPoint("TOPLEFT", node, "TOPLEFT", -2, 2)
  mark:SetPoint("BOTTOMRIGHT", node, "BOTTOMRIGHT", 2, -2)
  mark:SetFrameLevel((node:GetFrameLevel() or 1) + 5)
  local isButton = node:IsObjectType("Button") == true
  local label = rawget(node, "label") or (node.GetFontString and node:GetFontString())
  local hasArrow = rawget(node, "arrow") ~= nil
  local swatch = rawget(node, "swatch")
  local leftPad = (swatch and swatch.IsShown and swatch:IsShown()) and ((swatch:GetWidth() or 0) + 14) or 0
  local rightPad = hasArrow and 22 or 5
  mark.actionHint:ClearAllPoints()
  mark.actionHint:SetPoint("RIGHT", mark, "RIGHT", -rightPad, 0)
  mark.actionHint:SetText(isButton and UI.Key("PAD1") or "")
  local labelWidth = (label and type(label.GetStringWidth) == "function" and label:GetStringWidth()) or node:GetWidth()
  local hintWidth = (mark.actionHint.GetStringWidth and mark.actionHint:GetStringWidth()) or 0
  mark.actionHint:SetShown(isButton and (leftPad + labelWidth + hintWidth + rightPad + 12 <= node:GetWidth()))
  mark:Show()
  reveal(node, host)
  script(node, "OnEnter")
end

local function isNavigable(frame)
  if not visible(frame) then return false end
  if rawget(frame, "gamepadSkip") then return false end
  local enabled = not frame.IsEnabled or frame:IsEnabled()
  local row = rawget(frame, "settingsRow")
  if type(row) == "table" and row.dimmed then enabled = false end
  local slider = frame:IsObjectType("Slider") and frame:GetOrientation() == "HORIZONTAL"
  local interactive = frame:IsObjectType("Button") == true or frame:IsObjectType("EditBox") == true or slider == true
  return enabled and interactive and (frame:GetWidth() or 0) > 0 and (frame:GetHeight() or 0) > 0
    and not (frame.IsProtected and frame:IsProtected())
end

local function candidates(root)
  local out, seen = {}, {}
  local function visit(frame)
    if seen[frame] or not visible(frame) or rawget(frame, "gamepadSkip") then return end
    seen[frame] = true
    if isNavigable(frame) then
      out[#out + 1] = frame
    end
    if type(frame.GetChildren) == "function" then
      for _, child in ipairs({ frame:GetChildren() }) do visit(child) end
    end
  end
  if type(root) == "table" and root.IsObjectType == nil then
    for i = 1, #root do
      if root[i] then visit(root[i]) end
    end
  else
    visit(root)
  end
  table.sort(out, function(a, b)
    local ax, ay = a:GetCenter(); local bx, by = b:GetCenter()
    if (ay == nil) ~= (by == nil) then return ay ~= nil end
    if ay == nil then return false end
    local rowA, rowB = math.floor(ay / 6), math.floor(by / 6)
    if rowA ~= rowB then return rowA > rowB end
    return (ax or 0) < (bx or 0)
  end)
  return out
end

local function liveZones(host)
  local defs = zonesByHost[host]
  if type(defs) ~= "table" or #defs == 0 then return nil end
  local out = {}
  for _, z in ipairs(defs) do
    local target = z.frames or z.frame
    if target then
      local nodes = (z.frames and candidates(z.frames)) or (visible(z.frame) and candidates(z.frame)) or nil
      if nodes and #nodes > 0 then
        out[#out + 1] = { id = z.id, frame = z.frame, nodes = nodes }
      end
    end
  end
  return out
end

local function findZoneById(zones, id)
  for i, z in ipairs(zones) do
    if z.id == id then return i, z end
  end
  return nil, nil
end

function UI.FocusNode(host, node, zoneId)
  if inCombat() or not node or not isNavigable(node) then return false end
  focus(host, node, zoneId)
  return true
end

function UI.SwitchZone(host, deltaOrId)
  if inCombat() or UI.ConsolePortActive() or onScreenKeyboardOpen() then return false end
  local zones = liveZones(host)
  if not zones or #zones == 0 then return false end
  local target
  if type(deltaOrId) == "string" then
    local _, z = findZoneById(zones, deltaOrId)
    target = z
  else
    local delta = (deltaOrId and deltaOrId < 0) and -1 or 1
    local curIdx = findZoneById(zones, activeZoneByHost[host])
    if not curIdx then
      target = zones[1]
    else
      target = zones[(curIdx - 1 + delta) % #zones + 1]
    end
  end
  if target and target.nodes[1] then
    focus(host, target.nodes[1], target.id)
    return true
  end
  return false
end

local function activateNode(node)
  if node:IsObjectType("EditBox") then
    if node:HasFocus() then node:ClearFocus() else node:SetFocus() end
    return
  end
  if node:IsObjectType("Slider") then return end
  -- Click preserves the client's CheckButton toggle and OnClick hooks.
  local ok, err = pcall(function()
    if node.Click then node:Click("LeftButton") else script(node, "OnClick", "LeftButton") end
  end)
  if not ok then error(err, 0) end
  if not visible(node) then UI.Clear() end
end

local function sameRowNeighbor(nodes, index, dir)
  local cur = nodes[index]
  local cx, cy = cur:GetCenter()
  if not cy then return nil end
  local best, bestDist
  for i, n in ipairs(nodes) do
    if i ~= index then
      local nx, ny = n:GetCenter()
      if nx and ny and math.abs(ny - cy) <= 10 then
        local dx = nx - (cx or 0)
        if (dir > 0 and dx > 4) or (dir < 0 and dx < -4) then
          local d = math.abs(dx)
          if not bestDist or d < bestDist then best, bestDist = n, d end
        end
      end
    end
  end
  return best
end

local function navigateZones(host, key, zones)
  local direction = ({ PADDUP = -1, PADDDOWN = 1, PADDLEFT = -1, PADDRIGHT = 1 })[key]
  if not direction and key ~= "PAD1" then return false end

  local curZoneIdx, curZone, nodeIdx
  if selected and selectionHost == host then
    for zi, z in ipairs(zones) do
      for ni, n in ipairs(z.nodes) do
        if n == selected then
          curZoneIdx, curZone, nodeIdx = zi, z, ni
          break
        end
      end
      if curZone then break end
    end
  end

  if not curZone then
    local wantId = activeZoneByHost[host]
    local idx, z = findZoneById(zones, wantId)
    curZoneIdx = idx or 1
    curZone = z or zones[1]
    if curZone and curZone.nodes[1] then
      focus(host, curZone.nodes[1], curZone.id)
      return true
    end
    return false
  end

  local node = curZone.nodes[nodeIdx]
  if key == "PAD1" then
    activateNode(node)
    return true
  end

  -- Horizontal adjustment on sliders always adjusts the value rather than leaving the widget.
  if node:IsObjectType("Slider") and (key == "PADDLEFT" or key == "PADDRIGHT") then
    local low, high = node:GetMinMaxValues()
    local step = node:GetValueStep()
    if not step or step <= 0 then step = (high - low) / 100 end
    node:SetValue(math.max(low, math.min(high, node:GetValue() + direction * step)))
    return true
  end

  if key == "PADDLEFT" or key == "PADDRIGHT" then
    local neighbor = sameRowNeighbor(curZone.nodes, nodeIdx, direction)
    if neighbor then
      focus(host, neighbor, curZone.id)
      return true
    end
    if curZone.id == "top" then
      local nextIdx = math.max(1, math.min(#curZone.nodes, nodeIdx + direction))
      focus(host, curZone.nodes[nextIdx], curZone.id)
      return true
    end
    -- Seamless horizontal pane transitions: sidebar <-> preview <-> content
    local targetId
    if key == "PADDRIGHT" then
      if curZone.id == "sidebar" then
        targetId = select(2, findZoneById(zones, "preview")) and "preview" or "content"
      elseif curZone.id == "preview" then
        targetId = "content"
      end
    elseif key == "PADDLEFT" then
      if curZone.id == "content" then
        targetId = select(2, findZoneById(zones, "preview")) and "preview" or "sidebar"
      elseif curZone.id == "preview" then
        targetId = "sidebar"
      end
    end
    if targetId then
      local _, tz = findZoneById(zones, targetId)
      if tz and tz.nodes[1] then
        focus(host, tz.nodes[1], tz.id)
        return true
      end
    end
    return true
  end

  -- Vertical movement within the current zone, with smooth hop to/from top bar at top edge.
  if key == "PADDUP" and nodeIdx == 1 and curZone.id ~= "top" then
    local _, topZone = findZoneById(zones, "top")
    if topZone and topZone.nodes[1] then
      focus(host, topZone.nodes[1], topZone.id)
      return true
    end
  elseif key == "PADDDOWN" and curZone.id == "top" then
    local _, nextZone = findZoneById(zones, "content")
    if not nextZone then _, nextZone = findZoneById(zones, "sidebar") end
    if nextZone and nextZone.nodes[1] then
      focus(host, nextZone.nodes[1], nextZone.id)
      return true
    end
  end

  local nextIdx = math.max(1, math.min(#curZone.nodes, nodeIdx + direction))
  focus(host, curZone.nodes[nextIdx], curZone.id)
  return true
end

function UI.Navigate(host, key)
  if inCombat() or UI.ConsolePortActive() or onScreenKeyboardOpen() then return false end
  local zones = liveZones(host)
  if zones then
    if #zones == 0 then return false end
    return navigateZones(host, key, zones)
  end
  local direction = ({ PADDUP = -1, PADDDOWN = 1, PADDLEFT = -1, PADDRIGHT = 1 })[key]
  if not direction and key ~= "PAD1" then return false end
  local nodes, index = candidates(host)
  if #nodes == 0 then return false end
  for i, node in ipairs(nodes) do if node == selected and selectionHost == host then index = i end end
  if not index then
    if nodes[1] then focus(host, nodes[1]) end
    return true
  end
  local node = nodes[index]
  if direction then
    if node:IsObjectType("Slider") and (key == "PADDLEFT" or key == "PADDRIGHT") then
      local low, high = node:GetMinMaxValues()
      local step = node:GetValueStep()
      if not step or step <= 0 then step = (high - low) / 100 end
      node:SetValue(math.max(low, math.min(high, node:GetValue() + direction * step)))
    else
      focus(host, nodes[math.max(1, math.min(#nodes, index + direction))])
    end
  else
    activateNode(node)
  end
  return true
end

function UI.Attach(frame, handler)
  UI.Register(frame)
  if not frame.EnableGamePadButton then return end
  UI.EnableButtons(frame)
  frame:SetScript("OnGamePadButtonDown", function(self, key)
    if inCombat() then return end
    local handled = not UI.ConsolePortActive() and not onScreenKeyboardOpen() and handler(self, key)
    self:SetPropagateKeyboardInput(not handled)
  end)
  frame:HookScript("OnHide", UI.Clear)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_REGEN_ENABLED" }) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function()
  for frame in pairs(windows) do UI.Register(frame) end
  for frame in pairs(buttonFrames) do UI.EnableButtons(frame) end
end)
