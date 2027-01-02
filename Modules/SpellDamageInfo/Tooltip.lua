-- UsefulPlatesAndTooltips module SpellDamageInfo: spell, item and pet tooltip lines.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local ns = BIT.Module("SpellDamageInfo")
local core = ns._core
local buttons = ns._buttons
local Format, L, Parser = core.Format, core.L, core.Parser
local isSecret, getDescription, getEntry = core.isSecret, core.getDescription, core.getEntry
local itemUseSpell, itemUseText = core.itemUseSpell, core.itemUseText
local percentHealView, poisonView = core.percentHealView, core.poisonView
local petSlots, petSpellOnSlot = buttons.petSlots, buttons.petSpellOnSlot
local requestUpdate = ns.Refresh

---------------------------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------------------------

-- The lines we added to each tooltip, so a combo change can rewrite them in place (never
-- append a second set): [tooltip] = { spellID = id, rows = the indices our rows occupy }.
-- AddLine documents no return (blank wowless binding), so no row handles are kept: the owned
-- rows are found back by index through the documented GetLeftLine accessor and rewritten
-- with SetText/SetTextColor, which never deletes a row and never touches rows that other
-- addons put there. New rows grow the set by an AddLine at the end; surplus rows are blanked,
-- not deleted. A native rebuild (ClearLines) drops the bookkeeping through OnTooltipCleared,
-- so nothing stale is rewritten or hidden later.
local tooltipLines = setmetatable({}, { __mode = "k" })
local tooltipClearedHooked = setmetatable({}, { __mode = "k" })
-- A pet action tooltip can reach us twice: through a tooltip data post-call (on clients that
-- build tooltips from data, and again when the tooltip refreshes) and through the SetPetAction
-- hook right after it. The post-call marks the tooltip so the hook does not add the lines again.
local petLinesDone = setmetatable({}, { __mode = "k" }) -- [tooltip] = true
local itemLinesDone = setmetatable({}, { __mode = "k" }) -- [tooltip] = last link handled

-- Forget our rows when the native content of a tooltip is rebuilt (ClearLines fires
-- OnTooltipCleared; the rows we added are gone with it), and drop a SetPetAction
-- duplicate mark the same way the hookTooltips handler below would.
local function forgetRowsOnClear(tooltip)
  if tooltipClearedHooked[tooltip] or type(tooltip.HookScript) ~= "function" then return end
  tooltipClearedHooked[tooltip] = true
  pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", function(t)
    tooltipLines[t] = nil
    petLinesDone[t] = nil
    itemLinesDone[t] = nil
  end)
end

-- The rows a tooltip holds right now, when the client numbers them.
local function rowsBefore(tooltip)
  if type(tooltip.NumLines) ~= "function" then return nil end
  local ok, n = pcall(tooltip.NumLines, tooltip)
  if not ok or isSecret(n) or type(n) ~= "number" then return nil end
  return n
end

-- Rewrite the rows we added before (their indices are prev.rows[i]) with the new set;
-- returns false when an owned row could not be addressed (a rebuild without our knowledge,
-- or no GetLeftLine). Rows with no matching new line are blanked, never deleted.
local function rewriteOwnedRows(tooltip, prev, lines, pet)
  if type(tooltip.GetLeftLine) ~= "function" then return false end
  local addressable = true
  for i, index in ipairs(prev.rows) do
    local ok, row = pcall(tooltip.GetLeftLine, tooltip, index)
    if not ok or type(row) ~= "table" or type(row.SetText) ~= "function" then
      addressable = false
    elseif i <= #lines then
      local text = pet and (lines[i][1] .. " (" .. L.PET .. ")") or lines[i][1]
      pcall(row.SetText, row, text)
      if type(row.SetTextColor) == "function" then
        pcall(row.SetTextColor, row, lines[i][2], lines[i][3], lines[i][4])
      end
    else
      pcall(row.SetText, row, "")
    end
  end
  return addressable
end

-- Add lines whose indices we record as they land at the end of the tooltip.
local function appendOwnedRows(tooltip, prev, rows, lines, pet)
  local base = rowsBefore(tooltip) or 0
  for i = 1, #lines do
    local text = pet and (lines[i][1] .. " (" .. L.PET .. ")") or lines[i][1]
    local ok = pcall(tooltip.AddLine, tooltip, text, lines[i][2], lines[i][3], lines[i][4])
    if ok then rows[#rows + 1] = base + i end
  end
  prev.count = #rows
  return #rows > 0
end

-- The row bookkeeping shared by the spell and the item paths: rewrite the rows this tooltip
-- already holds for the same key, else blank a previous key's rows (a native rebuild drops
-- them anyway) and append the new set at the end. "pet" only names the suffix the rows wear.
local function applyOwnedRows(tooltip, key, lines, pet)
  forgetRowsOnClear(tooltip)
  local prev = tooltipLines[tooltip]
  if prev and prev.spellID == key then
    -- the same effect on the same tooltip again: a refresh (a combo change while the tooltip
    -- is open). Rows the tooltip still shows are rewritten in place and the set grows or
    -- shrinks at the end; a tooltip that was rebuilt natively since falls through to a plain
    -- add at the end.
    if rewriteOwnedRows(tooltip, prev, lines, pet) then
      -- a smaller set leaves its surplus rows blanked but tracked, so a later larger set
      -- rewrites them instead of appending duplicates
      if #lines > #prev.rows then
        local extra = {}
        for i = #prev.rows + 1, #lines do extra[#extra + 1] = lines[i] end
        appendOwnedRows(tooltip, prev, prev.rows, extra, pet)
      end
      return #lines
    end
    if type(tooltip.GetLeftLine) ~= "function" then
      -- The rows cannot be addressed at all and the tooltip was not cleared (a clear drops
      -- prev through OnTooltipCleared): appending the same block again would leave two
      -- copies visible. A client without the accessor keeps the first block until the next
      -- native rebuild.
      return #lines
    end
  elseif prev then
    rewriteOwnedRows(tooltip, prev, {}, pet)
    tooltipLines[tooltip] = nil
    prev = nil
  end
  local added = { spellID = key, rows = {} }
  appendOwnedRows(tooltip, added, added.rows, lines, pet)
  if added.count > 0 then tooltipLines[tooltip] = added end
  return #lines
end

-- Adds our lines; returns how many. A pet's spell says so at the end of each line.
local function addTooltipLines(tooltip, spellID, pet)
  if not ns.db.tooltip or isSecret(spellID) or type(spellID) ~= "number" then return 0 end
  local view = ns.Compute(spellID, pet)
  local lines = Format.TooltipLines(view, L)
  local gray = Format.NOTE_COLOR
  -- how much damage, healing or absorb a point of the spell's resource cost buys (higher is better)
  if view and ns.db.showEfficiency ~= false and ns.SpellCost then
    local cost, powerType = ns.SpellCost(spellID)
    if cost and cost > 0 then
      local line = Format.EfficiencyLine(view, cost, powerType, L)
      if line then lines[#lines + 1] = line end
    end
  end
  -- what the recent casts of the spell really averaged (the damage meter's numbers, read after each fight): beside
  -- the description's own figures, and the only figures of a spell the description gives none for
  if not pet and ns.db.useHistory and ns.History then
    for _, line in ipairs(ns.History.Lines(spellID)) do lines[#lines + 1] = line end
  end
  -- Judgement's number is its seal's; without a seal there is none, and the tooltip says why
  if not view and not pet and ns.IsJudgementSpell(spellID) then
    lines[#lines + 1] = { L.NO_SEAL, gray[1], gray[2], gray[3] }
  end
  -- a seal's own tooltip also says what its Judgement does
  local judgement = not pet and ns.SealJudgement(spellID)
  if judgement then lines[#lines + 1] = Format.JudgementLine(judgement, L) end
  if ns.db.reduction then
    local reduction = ns.Reduction(spellID)
    if reduction then
      lines[#lines + 1] = Format.ReductionLine(reduction, L, ns.ReductionPerHit(reduction), ns.TargetSpeed())
    end
  end
  return applyOwnedRows(tooltip, spellID, lines, pet)
end
ns.AddTooltipLines = addTooltipLines

-- The same lines on an ITEM tooltip for a weapon poison: the per-trigger damage the coating
-- states, with the chance, so the item says what applying it buys. Only coating items reach
-- this path; every other item tooltip is left untouched. The rows go through the same
-- bookkeeping as spell rows, keyed by the item link.
-- Food or a drink that states a share of the maximum ("Restores 60% mana over 30 sec."): the
-- amounts that share comes to for this character, as tooltip rows. Nil for every other item,
-- and while the client hides the maximum.
function ns._percentItemLines(text)
  local parsed = Parser.ParseItemHeal(text, ns.DescriptionLang())
  if not parsed or not (parsed.healPercent or parsed.manaPercent) then return nil end
  local view = ns._percentMana(parsed.healPercent and percentHealView(parsed) or nil, parsed)
  if not view then return nil end
  local lines = {}
  local health = (view.hot and view.hot.total or 0) + (view.heal and (view.heal.min + view.heal.max) / 2 or 0)
  local mana = (view.manaOverTime and view.manaOverTime.total or 0) + (view.mana and (view.mana.min + view.mana.max) / 2 or 0)
  if health >= 0.5 then
    local c = Format.HEAL_COLOR
    lines[#lines + 1] = { Format.Thousands(math.floor(health + 0.5), L) .. " " .. (type(HEALTH) == "string" and HEALTH or "Health"), c[1], c[2], c[3] }
  end
  if mana >= 0.5 then
    local c = Format.WEAPON_COLOR
    lines[#lines + 1] = { Format.Thousands(math.floor(mana + 0.5), L) .. " " .. (type(MANA) == "string" and MANA or "Mana"), c[1], c[2], c[3] }
  end
  return #lines > 0 and lines or nil
end

local function isForbidden(frame)
  if isSecret(frame) or type(frame) ~= "table" then return true end
  if type(frame.IsForbidden) ~= "function" then return false end
  local ok, forbidden = pcall(frame.IsForbidden, frame)
  return not ok or isSecret(forbidden) or forbidden == true
end

local function addItemPoisonLines(tooltip, data)
  if not ns.db.tooltip or isForbidden(tooltip) or type(tooltip.GetItem) ~= "function" then return end
  local ok, _, link = pcall(tooltip.GetItem, tooltip)
  if not ok or isSecret(link) or type(link) ~= "string" then return end
  if itemLinesDone[tooltip] == link then return end
  local itemID = tonumber(link:match("item:(%d+)"))
  if not itemID then return end
  forgetRowsOnClear(tooltip)
  local spellID = itemUseSpell(itemID)
  local text = spellID and getDescription(spellID) or nil
  if not text then text = itemUseText(itemID, data) end
  local view = text and poisonView(text) or nil
  if not view and text then
    local lines = ns._percentItemLines(text)
    if lines then
      applyOwnedRows(tooltip, link, lines, false)
      itemLinesDone[tooltip] = link
      return
    end
  end
  if not view then
    if spellID and text then itemLinesDone[tooltip] = link end
    -- Nothing readable (yet): blank rows left by another item on the same tooltip, and
    -- leave this item's own rows alone (its data may still arrive).
    local prev = tooltipLines[tooltip]
    if prev and prev.spellID ~= link then
      rewriteOwnedRows(tooltip, prev, {}, false)
      tooltipLines[tooltip] = nil
    end
    return
  end
  local lines = Format.TooltipLines(view, L)
  applyOwnedRows(tooltip, link, lines, false)
  if #lines > 0 or (spellID and text) then itemLinesDone[tooltip] = link end
end

-- The pet action slot of the button a tooltip belongs to, or nil.
local function ownerPetSlot(tooltip)
  if isForbidden(tooltip) or type(tooltip.GetOwner) ~= "function" then return nil end
  local ok, owner = pcall(tooltip.GetOwner, tooltip)
  if ok and not isSecret(owner) and type(owner) == "table" then return petSlots[owner] end
  return nil
end

-- Is the tooltip's owner a spell on the spellbook's pet page? Forever's spellbook item keeps its
-- bank (Enum.SpellBookSpellBank) on the frame that holds the button the tooltip belongs to;
-- Classic Era's SpellButton reads the page from SpellBookFrame.bookType.
local function ownerIsPetSpellBook(tooltip)
  if isForbidden(tooltip) or type(tooltip.GetOwner) ~= "function" then return false end
  local ok, owner = pcall(tooltip.GetOwner, tooltip)
  if not ok or isSecret(owner) or type(owner) ~= "table" then return false end
  local banks = type(Enum) == "table" and Enum.SpellBookSpellBank
  if type(banks) == "table" and banks.Pet ~= nil then
    local item = owner
    if owner.spellBank == nil and type(owner.GetParent) == "function" then
      local okP, parent = pcall(owner.GetParent, owner)
      item = (okP and not isSecret(parent)) and parent or nil
    end
    if type(item) == "table" and not isSecret(item.spellBank) and item.spellBank == banks.Pet then return true end
  end
  if type(SpellButtonMixin) == "table" and not isSecret(owner.OnEnter) and owner.OnEnter ~= nil
    and owner.OnEnter == SpellButtonMixin.OnEnter and type(SpellBookFrame) == "table"
    and not isSecret(SpellBookFrame.bookType) then
    return SpellBookFrame.bookType == (BOOKTYPE_PET or "pet")
  end
  return false
end

-- A combo change while a finisher's tooltip is open: re-render its lines on the same tooltip,
-- so the number under the cursor follows the selected target's combo. addTooltipLines takes the
-- previous lines for the same spell off first, so this never appends a second set.
local function refreshOpenFinisherTooltip()
  if not ns.db.tooltip then return end
  if isForbidden(GameTooltip) or type(GameTooltip.IsShown) ~= "function" then return end
  local ok, shown = pcall(GameTooltip.IsShown, GameTooltip)
  if not ok or isSecret(shown) or not shown then return end
  if type(GameTooltip.GetSpell) ~= "function" then return end
  local ok2, _, spellID = pcall(GameTooltip.GetSpell, GameTooltip)
  -- Forever's native getter returns name, id (pinned TooltipUtil.GetDisplayedSpell), so pcall
  -- yields ok, name, id -- the id is the THIRD value, exactly as the OnTooltipSetSpell hook
  -- below reads it. A fourth slot would always be nil and the open tooltip would never refresh.
  if not ok2 or isSecret(spellID) or type(spellID) ~= "number" then return end
  local entry = getEntry(spellID)
  if not (entry and entry.show == "finisher") then return end
  addTooltipLines(GameTooltip, spellID, ownerIsPetSpellBook(GameTooltip))
end

-- A combo-related change: the finisher numbers on the buttons, and the open tooltip when it
-- shows a finisher.
local function refreshFinishers()
  requestUpdate()
  refreshOpenFinisherTooltip()
end

-- A pet action tooltip can reach us twice: through a tooltip data post-call (on clients that
-- build tooltips from data, and again when the tooltip refreshes) and through the SetPetAction
-- hook right after it. The post-call marks the tooltip so the hook does not add the lines again.
-- (The table itself is declared with the tooltip helpers above; the SetPetAction hook and the
-- OnTooltipCleared handler below both use the same local.)

local function addPetLines(tooltip, slot)
  return addTooltipLines(tooltip, petSpellOnSlot(slot), true)
end

local function hookTooltips()
  local postCalls = type(TooltipDataProcessor) == "table" and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
    and type(Enum) == "table" and type(Enum.TooltipDataType) == "table"
  if postCalls and Enum.TooltipDataType.Spell then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tooltip, data)
      if isForbidden(tooltip) then return end
      local slot = ownerPetSlot(tooltip)
      if slot then
        addPetLines(tooltip, slot)
        petLinesDone[tooltip] = true
      elseif not isSecret(data) and type(data) == "table" and not isSecret(data.id) then
        addTooltipLines(tooltip, data.id, ownerIsPetSpellBook(tooltip))
      end
    end)
  elseif GameTooltip and type(GameTooltip.HookScript) == "function" then
    GameTooltip:HookScript("OnTooltipSetSpell", function(tooltip)
      if isForbidden(tooltip) or ownerPetSlot(tooltip) then return end -- the SetPetAction hook below handles it
      if type(tooltip.GetSpell) ~= "function" then return end
      local ok, _, spellID = pcall(tooltip.GetSpell, tooltip)
      if not ok or isSecret(spellID) then return end
      addTooltipLines(tooltip, spellID, ownerIsPetSpellBook(tooltip))
    end)
  end
  if postCalls and Enum.TooltipDataType.PetAction and Enum.TooltipDataType.PetAction ~= Enum.TooltipDataType.Spell then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.PetAction, function(tooltip)
      if isForbidden(tooltip) then return end
      local slot = ownerPetSlot(tooltip)
      if slot then
        addPetLines(tooltip, slot)
        petLinesDone[tooltip] = true
      end
    end)
  end
  -- Weapon poison items: their coating text states the per-trigger damage, so the item
  -- tooltip gets the same lines a spell would (both hooks are harmless together: the row
  -- bookkeeping rewrites in place instead of appending twice).
  if postCalls and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, addItemPoisonLines)
  end
  if type(GameTooltip) == "table" and type(GameTooltip.HookScript) == "function" then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", addItemPoisonLines)
  end
  if type(ItemRefTooltip) == "table" and type(ItemRefTooltip.HookScript) == "function" then
    pcall(ItemRefTooltip.HookScript, ItemRefTooltip, "OnTooltipSetItem", addItemPoisonLines)
  end
  if type(hooksecurefunc) == "function" and GameTooltip and type(GameTooltip.SetPetAction) == "function" then
    forgetRowsOnClear(GameTooltip)
    hooksecurefunc(GameTooltip, "SetPetAction", function(tooltip, slot)
      if isForbidden(tooltip) then return end
      if petLinesDone[tooltip] then
        petLinesDone[tooltip] = nil
        return
      end
      if isSecret(slot) then return end
      if addPetLines(tooltip, slot) > 0 and type(tooltip.Show) == "function" then tooltip:Show() end
    end)
  end
end

ns.HookTooltips = hookTooltips
ns.RefreshFinishers = refreshFinishers
