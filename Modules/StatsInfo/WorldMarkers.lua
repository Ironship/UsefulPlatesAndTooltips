-- UsefulPlatesAndTooltips module StatsInfo: the bag verdict on loot, need/greed rolls and the merchant.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Same answer as the bag arrows (M.BagVerdict) and the same Blizzard stream textures
-- (M.PaintVerdictMarker). No second set of weights. Frames are created only out of combat.

local _, BIT = ...
local M = BIT.Module("StatsInfo")

local markers = {}
local lastPainted = setmetatable({}, { __mode = "k" }) -- [button] = { rev, link }
local pendingIds, pendingCount = {}, 0
local revision = 0
local scheduled, wantLoot, wantRolls, wantMerchant = false, false, false, false
local hooksInstalled = false
local enabled = true
local driver

local isSecret = BIT.IsSecret

local inCombat = BIT.InCombat

local function allowed()
  return enabled and M.settings and M.settings.worldMarkers ~= false
    and BIT.IsRunning and BIT.IsRunning("StatsInfo")
    and (not BIT.IsSwitchedOn or BIT.IsSwitchedOn("StatsInfo"))
end

local function isVisible(frame)
  if type(frame) ~= "table" then return false end
  if type(frame.IsVisible) ~= "function" then return true end
  local ok, v = pcall(frame.IsVisible, frame)
  return ok and not isSecret(v) and v == true
end

local function itemIDOf(link)
  if M.ItemIDOf then return M.ItemIDOf(link) end
  if type(link) ~= "string" or isSecret(link) then return nil end
  return tonumber(link:match("item:(%d+)"))
end

local function notePendingID(id)
  if type(id) ~= "number" or isSecret(id) or pendingIds[id] then return end
  if pendingCount >= 256 then
    for k in pairs(pendingIds) do pendingIds[k] = nil end
    pendingCount = 0
  end
  pendingIds[id] = true
  pendingCount = pendingCount + 1
end

local function notePending(link)
  notePendingID(itemIDOf(link))
end

local function ensure(button)
  if type(button) ~= "table" then return nil end
  local marker = markers[button]
  if marker then return marker end
  if inCombat() then return nil end
  marker = CreateFrame("Frame", nil, button)
  marker:SetSize(24, 24)
  marker:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -2)
  if type(button.GetFrameLevel) == "function" then
    marker:SetFrameLevel((button:GetFrameLevel() or 1) + 5)
  end
  marker:EnableMouse(false)
  marker:Hide()
  markers[button] = marker
  return marker
end

local function hideButton(button)
  lastPainted[button] = nil
  local marker = markers[button]
  if marker and type(marker.Hide) == "function" then marker:Hide() end
end

local function resetPainted()
  revision = revision + 1
  for k in pairs(lastPainted) do lastPainted[k] = nil end
end

local function paintButton(button, link)
  if type(button) ~= "table" then return end
  if not allowed() or type(link) ~= "string" or isSecret(link) or link == "" then
    hideButton(button)
    return
  end
  local last = lastPainted[button]
  if last and last.rev == revision and last.link == link then return end
  -- Repaint an existing marker even in combat (only frame creation is blocked); the initial
  -- paint of a new button waits for PLAYER_REGEN_ENABLED.
  local marker = markers[button] or ensure(button)
  if not marker or type(M.PaintVerdictMarker) ~= "function" then return end
  -- Only a settled "ok" answer may be memoized: in combat hidden/secret stats or data give a
  -- temporary "dead"/"wait", and caching it would keep the arrow hidden past combat.
  local verdict, settled = nil, false
  if type(M.BagVerdictState) == "function" then
    local state, answer = M.BagVerdictState(link)
    if state == "wait" then
      notePending(link)
    elseif state == "ok" then
      verdict = answer
      settled = true
    end
  elseif type(M.BagVerdict) == "function" then
    verdict = M.BagVerdict(link)
    if verdict == nil then
      notePending(link)
    else
      settled = true
    end
  else
    return
  end
  if type(M.SeatMarker) == "function" then M.SeatMarker(marker, button) end -- the corner chosen for the arrows
  M.PaintVerdictMarker(marker, verdict)
  if settled then
    if not last then
      last = {}
      lastPainted[button] = last
    end
    last.rev, last.link = revision, link
  else
    lastPainted[button] = nil
  end
end

local function slotLink(reader, slot)
  if type(reader) ~= "function" then return nil end
  local ok, link = pcall(reader, slot)
  if ok and type(link) == "string" and not isSecret(link) then return link end
  return nil
end

local function slotID(reader, slot)
  if type(reader) ~= "function" then return nil end
  local ok, id = pcall(reader, slot)
  if ok and type(id) == "number" and not isSecret(id) then return id end
  return nil
end

local function shownButton(button)
  if type(button) ~= "table" then return false end
  if type(button.IsShown) ~= "function" then return true end
  local ok, shown = pcall(button.IsShown, button)
  return ok and not isSecret(shown) and shown ~= false
end

local lastLootHosts = {}

local function paintLoot()
  local seen = {}
  local lootFrame = _G.LootFrame
  local shownFrame = type(lootFrame) == "table" and isVisible(lootFrame)
  local sb = shownFrame and lootFrame.ScrollBox or nil
  if shownFrame and type(sb) == "table" and type(sb.ForEachFrame) == "function" then
    -- Current Forever / Retail LootFrame: pooled ScrollBox elements, each with an Item button
    -- and GetSlotIndex(). Reused elements are re-evaluated on LOOT_SLOT_* and Init hooks.
    pcall(sb.ForEachFrame, sb, function(el)
      if type(el) ~= "table" or isSecret(el) then return end
      local host = el.Item
      if type(host) ~= "table" then return end
      if not shownButton(host) or not isVisible(el) then
        hideButton(host)
        return
      end
      local slot
      if type(el.GetSlotIndex) == "function" then
        local ok, s = pcall(el.GetSlotIndex, el)
        if ok and type(s) == "number" and not isSecret(s) then slot = s end
      end
      seen[host] = true
      paintButton(host, slot and slotLink(GetLootSlotLink, slot) or nil)
    end)
  elseif shownFrame then
    local n = _G.LOOTFRAME_NUMBUTTONS
    if type(n) ~= "number" or n < 1 or n > 20 then n = 4 end
    for i = 1, n do
      local button = _G["LootButton" .. i]
      if type(button) == "table" then
        -- LootFrame_Update writes button.slot. On a later page that is not the button index.
        local slot = button.slot
        if type(slot) ~= "number" or isSecret(slot) then slot = i end
        local link = shownButton(button) and slotLink(GetLootSlotLink, slot) or nil
        seen[button] = true
        paintButton(button, link)
      end
    end
  end
  -- Hide markers on pooled/recycled hosts that were not part of this pass.
  for host in pairs(lastLootHosts) do
    if not seen[host] then hideButton(host) end
  end
  lastLootHosts = seen
end

local function paintRolls()
  local numFrames = (type(NUM_GROUP_LOOT_FRAMES) == "number" and not isSecret(NUM_GROUP_LOOT_FRAMES))
    and NUM_GROUP_LOOT_FRAMES or 4
  for i = 1, numFrames do
    local frame = _G["GroupLootFrame" .. i]
    if type(frame) == "table" then
      local host = frame.IconFrame or frame
      if not isVisible(frame) then
        hideButton(host)
      else
        local rollID = frame.rollID
        local link = slotLink(GetLootRollItemLink, rollID)
        paintButton(host, link)
      end
    end
  end
end

local function merchantLink(button, index)
  local frame = _G.MerchantFrame
  local tab = type(frame) == "table" and frame.selectedTab or nil
  if tab ~= nil and not isSecret(tab) and tab ~= 1 then
    local bbID = (type(GetBuybackItemID) == "function" and GetBuybackItemID)
      or (type(C_MerchantFrame) == "table" and C_MerchantFrame.GetBuybackItemID)
    return slotLink(GetBuybackItemLink, index), slotID(bbID, index)
  end
  if type(button) == "table" and type(button.link) == "string" and not isSecret(button.link) and button.link ~= "" then
    return button.link, itemIDOf(button.link)
  end
  local per = _G.MERCHANT_ITEMS_PER_PAGE
  if type(per) ~= "number" or isSecret(per) or per < 1 or per > 20 then per = 10 end
  local rawPage = type(frame) == "table" and (not isSecret(frame.page) and frame.page) or nil
  local page = tonumber(rawPage) or 1
  if type(page) ~= "number" or page < 1 then page = 1 end
  local slot = (page - 1) * per + index
  return slotLink(GetMerchantItemLink, slot), slotID(GetMerchantItemID, slot)
end

local function paintMerchant()
  local frame = _G.MerchantFrame
  local tab = type(frame) == "table" and frame.selectedTab or nil
  local buyback = not isSecret(tab) and tab == 2
  local n
  if buyback then n = _G.BUYBACK_ITEMS_PER_PAGE else n = _G.MERCHANT_ITEMS_PER_PAGE end
  if type(n) ~= "number" or n < 1 or n > 20 then n = buyback and 12 or 10 end
  if type(frame) == "table" and not isVisible(frame) then
    for i = 1, n do
      local button = _G["MerchantItem" .. i .. "ItemButton"]
      if type(button) == "table" then hideButton(button) end
    end
    return
  end
  for i = 1, n do
    local button = _G["MerchantItem" .. i .. "ItemButton"]
    local link, id
    if shownButton(button) then link, id = merchantLink(button, i) end
    if not link and id then notePendingID(id) end -- first merchant open often has no link yet
    paintButton(button, link)
  end
end

local function paintVisible(l, r, m)
  -- Combat-safe: paintButton reuses existing markers and ensure() refuses CreateFrame in combat;
  -- PLAYER_REGEN_ENABLED schedules a refresh for anything deferred.
  if l then paintLoot() end
  if r then paintRolls() end
  if m then paintMerchant() end
end

local function refresh()
  paintVisible(true, true, true)
end

local function flushRefresh()
  scheduled = false
  local l, r, m = wantLoot, wantRolls, wantMerchant
  wantLoot, wantRolls, wantMerchant = false, false, false
  paintVisible(l, r, m)
end

local function scheduleRefresh(l, r, m)
  if not allowed() then return end
  if l then wantLoot = true end
  if r then wantRolls = true end
  if m then wantMerchant = true end
  if scheduled then return end
  scheduled = true
  if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
    C_Timer.After(0.05, flushRefresh)
  else
    flushRefresh()
  end
end

local function scheduleLoot() scheduleRefresh(true, false, false) end
local function scheduleRolls() scheduleRefresh(false, true, false) end
local function scheduleMerchant() scheduleRefresh(false, false, true) end

local WORLD_EVENTS = {
  "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_SLOT_CHANGED", "LOOT_CLOSED",
  "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS",
  "MERCHANT_SHOW", "MERCHANT_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD",
  "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED",
  "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE",
}

local function registerEvents()
  -- Some events exist only on newer clients (e.g. CANCEL_ALL_LOOT_ROLLS on Classic Era 1.15 does
  -- not exist): an unguarded RegisterEvent on an unknown name would throw and stop the rest.
  for _, e in ipairs(WORLD_EVENTS) do pcall(driver.RegisterEvent, driver, e) end
  pcall(driver.RegisterEvent, driver, "ITEM_DATA_LOAD_RESULT")
end

local function installHooks()
  if hooksInstalled then return end
  hooksInstalled = true
  if type(hooksecurefunc) == "function" then
    if type(LootFrame_Update) == "function" then hooksecurefunc("LootFrame_Update", scheduleLoot) end
    if type(MerchantFrame_Update) == "function" then hooksecurefunc("MerchantFrame_Update", scheduleMerchant) end
    -- Current client: GroupLootContainer_OpenNewFrame / GroupLootContainer_Update manage GroupLootFrame1..N
    -- (plus waitingRolls and rehydrated rolls). Legacy GroupLootFrame_OpenNewFrame kept if present.
    if type(GroupLootContainer_OpenNewFrame) == "function" then
      pcall(hooksecurefunc, "GroupLootContainer_OpenNewFrame", scheduleRolls)
    end
    if type(GroupLootContainer_Update) == "function" then
      pcall(hooksecurefunc, "GroupLootContainer_Update", scheduleRolls)
    end
    if type(GroupLootFrame_OpenNewFrame) == "function" then
      pcall(hooksecurefunc, "GroupLootFrame_OpenNewFrame", scheduleRolls)
    end
    -- ScrollBox element recycling calls Init on pooled frames without firing a loot event.
    for i = 1, 3 do
      local mixin = (i == 1 and LootFrameItemElementMixin) or (i == 2 and LootFrameElementMixin) or LootFrameMixin
      if type(mixin) == "table" then
        if type(mixin.Init) == "function" then pcall(hooksecurefunc, mixin, "Init", scheduleLoot) end
        if mixin == LootFrameMixin and type(mixin.Open) == "function" then
          pcall(hooksecurefunc, mixin, "Open", scheduleLoot)
        end
      end
    end
  end
  if type(BIT.SetSwitchedOn) == "function" and type(hooksecurefunc) == "function" then
    hooksecurefunc(BIT, "SetSwitchedOn", function(name, on)
      if name ~= "StatsInfo" then return end
      if on then M.EnableWorldMarkers() else M.DisableWorldMarkers() end
    end)
  end
end

function M.EnableWorldMarkers()
  enabled = (M.settings and M.settings.worldMarkers ~= false and true or false)
  if not enabled or not (BIT.IsRunning and BIT.IsRunning("StatsInfo"))
      or (BIT.IsSwitchedOn and not BIT.IsSwitchedOn("StatsInfo")) then
    M.DisableWorldMarkers()
    return
  end
  resetPainted()
  installHooks()
  registerEvents()
  refresh()
end

function M.DisableWorldMarkers()
  enabled = false
  driver:UnregisterAllEvents()
  scheduled, wantLoot, wantRolls, wantMerchant = false, false, false, false
  for k in pairs(pendingIds) do pendingIds[k] = nil end
  pendingCount = 0
  for k in pairs(lastPainted) do lastPainted[k] = nil end
  lastLootHosts = {}
  for _, marker in pairs(markers) do
    if type(marker) == "table" and type(marker.Hide) == "function" then marker:Hide() end
  end
end

function M.RefreshWorldMarkers()
  resetPainted()
  if allowed() then scheduleRefresh(true, true, true) end
end

driver = CreateFrame("Frame")
driver:RegisterEvent("PLAYER_LOGIN")
driver:SetScript("OnEvent", function(self, event, arg1)
  if event == "PLAYER_LOGIN" then
    self:UnregisterEvent("PLAYER_LOGIN")
    if BIT.ShouldRun and not BIT.ShouldRun("StatsInfo") then return end
    M.EnableWorldMarkers()
    return
  end
  if not allowed() then return end
  if event == "LOOT_CLOSED" then
    paintLoot()
    return
  end
  if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
    if type(arg1) ~= "number" or isSecret(arg1) then return end
    if not pendingIds[arg1] then return end
    pendingIds[arg1] = nil
    if pendingCount > 0 then pendingCount = pendingCount - 1 end
    revision = revision + 1
    scheduleRefresh(true, true, true)
    return
  end
  if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" or event == "PLAYER_REGEN_ENABLED" then
    revision = revision + 1
    scheduleRefresh(true, true, true)
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    resetPainted()
    scheduleRefresh(true, true, true)
  elseif event == "LOOT_OPENED" or event == "LOOT_SLOT_CLEARED" or event == "LOOT_SLOT_CHANGED" then
    if event == "LOOT_OPENED" then resetPainted() end
    scheduleLoot()
  elseif event == "START_LOOT_ROLL" or event == "CANCEL_LOOT_ROLL" or event == "CANCEL_ALL_LOOT_ROLLS" then
    resetPainted()
    scheduleRolls()
  elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
    if event == "MERCHANT_SHOW" then resetPainted() end
    scheduleMerchant()
  else
    scheduleRefresh(true, true, true)
  end
end)
if BIT.Perf then BIT.Perf.Watch(driver, "OnEvent", "StatsInfo.world") end

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
  BIT.Art.Subscribe(function()
    if not allowed() then return end
    resetPainted()
    scheduleRefresh(true, true, true)
  end)
end
