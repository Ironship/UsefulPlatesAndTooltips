-- UsefulPlatesAndTooltips: Declarative Settings Registry, Search Engine & Pooled Card Renderer.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Decouples presentation (6 user-centric groups, cards, collapsible Advanced sections, live search)
-- from module ownership and SavedVariables layout. Modules register lightweight metadata tables at
-- load time (zero frames created until /upt opens, zero SavedVariables touched for switched-off
-- modules). Plain frames only: combat-safe, taint-free and gamepad-friendly.

local _, BIT = ...

local Reg = {}
BIT.SettingsRegistry = Reg

---------------------------------------------------------------------------------------------
-- UTF-8 case folding (ASCII + German umlauts + Russian Cyrillic) & escape stripping
---------------------------------------------------------------------------------------------

local UTF8_LOWER = {
  ["\195\132"] = "\195\164", -- Ä -> ä
  ["\195\150"] = "\195\182", -- Ö -> ö
  ["\195\156"] = "\195\188", -- Ü -> ü
  ["\208\129"] = "\209\145", -- Ё -> ё
}
-- Cyrillic А..П (0xD0 0x90..0x9F) -> а..п (0xD0 0xB0..0xBF)
for b = 0x90, 0x9F do
  UTF8_LOWER["\208" .. string.char(b)] = "\208" .. string.char(b + 0x20)
end
-- Cyrillic Р..Я (0xD0 0xA0..0xAF) -> р..я (0xD1 0x80..0x8F)
for b = 0xA0, 0xAF do
  UTF8_LOWER["\208" .. string.char(b)] = "\209" .. string.char(b - 0x20)
end

local function stripEscapes(text)
  if BIT.UI and type(BIT.UI.StripEscapes) == "function" then
    return BIT.UI.StripEscapes(text)
  end
  if type(text) ~= "string" then return "" end
  return text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", " ")
end

local function foldText(text)
  if type(text) ~= "string" or text == "" then return "" end
  local clean = stripEscapes(text):lower()
  -- Replace 2-byte UTF-8 uppercase sequences (German/Cyrillic) in one linear pass.
  clean = clean:gsub("[\195\208][\128-\191]", UTF8_LOWER)
  return clean
end
Reg.FoldText = foldText

---------------------------------------------------------------------------------------------
-- Registry storage & canonical 6 groups
---------------------------------------------------------------------------------------------

local groups = {}
local groupById = {}
local pages = {}
local pageById = {}
local legacyToPage = {}
local sectionsByPage = {}
local sectionByKey = {}
local optionsList = {}
local optionById = {}
local optionsBySection = {}
local seq = 0

local function nextOrder()
  seq = seq + 1
  return seq
end

local function clientAllowed(filter)
  if not filter then return true end
  local retail = type(BIT.IsRetail) == "function" and BIT.IsRetail() or false
  if filter == "retail" then return retail end
  if filter == "forever" or filter == "classic" then return not retail end
  return true
end
Reg.ClientAllowed = clientAllowed

local function classAllowed(filter)
  if not filter then return true end
  local cls = type(BIT.PlayerClass) == "function" and BIT.PlayerClass() or nil
  if not cls then return true end
  if type(filter) == "string" then return cls == filter end
  if type(filter) == "table" then return filter[cls] == true end
  return true
end
Reg.ClassAllowed = classAllowed

function Reg.IsModuleReady(moduleName)
  if not moduleName then return true end
  if type(BIT.IsRunning) == "function" and BIT.IsRunning(moduleName) then return true end
  if type(BIT.woke) == "table" and BIT.woke[moduleName] then return true end
  return false
end

function Reg.RegisterGroup(def)
  if type(def) ~= "table" or type(def.id) ~= "string" then return end
  local existing = groupById[def.id]
  if existing then
    for k, v in pairs(def) do existing[k] = v end
    return existing
  end
  def.order = def.order or nextOrder()
  groupById[def.id] = def
  groups[#groups + 1] = def
  table.sort(groups, function(a, b) return (a.order or 999) < (b.order or 999) end)
  return def
end

-- Six user-centric parent groups matching where features appear on screen.
Reg.RegisterGroup({ id = "overview",   title = "Overview & Quick Style",         order = 1 })
Reg.RegisterGroup({ id = "healthbars", title = "Health Bars & Predictions",      order = 2 })
Reg.RegisterGroup({ id = "actionbars", title = "Action Bars",                    order = 3 })
Reg.RegisterGroup({ id = "tooltips",   title = "Tooltips & Gear Upgrades",       order = 4 })
Reg.RegisterGroup({ id = "hud",        title = "Class HUD & Range",              order = 5 })
Reg.RegisterGroup({ id = "system",     title = "Frames & Profiles", order = 6 })

function Reg.RegisterPage(def)
  if type(def) ~= "table" or type(def.id) ~= "string" then return end
  def.order = def.order or nextOrder()
  def.groupId = def.groupId or "system"
  local existing = pageById[def.id]
  if existing then
    for k, v in pairs(def) do existing[k] = v end
    def = existing
  else
    pageById[def.id] = def
    pages[#pages + 1] = def
  end
  if def.legacyTabName then
    legacyToPage[def.legacyTabName] = def.id
    legacyToPage[def.legacyTabName:lower()] = def.id
  end
  if type(def.tabWords) == "table" then
    BIT.tabWords = BIT.tabWords or {}
    for _, word in ipairs(def.tabWords) do
      if type(word) == "string" and word ~= "" then
        BIT.tabWords[word:lower()] = def.id
      end
    end
  end
  if type(def.legacyAliases) == "table" then
    for _, alias in ipairs(def.legacyAliases) do
      legacyToPage[alias] = def.id
      legacyToPage[alias:lower()] = def.id
    end
  end
  table.sort(pages, function(a, b)
    if a.groupId ~= b.groupId then
      local ga = groupById[a.groupId] and groupById[a.groupId].order or 99
      local gb = groupById[b.groupId] and groupById[b.groupId].order or 99
      return ga < gb
    end
    return (a.order or 999) < (b.order or 999)
  end)
  return def
end

function Reg.RegisterSection(def)
  if type(def) ~= "table" or type(def.pageId) ~= "string" or type(def.id) ~= "string" then return end
  local key = def.pageId .. ":" .. def.id
  def.order = def.order or nextOrder()
  if def.collapsedByDefault == nil then
    def.collapsedByDefault = (def.advanced == true)
  end
  local list = sectionsByPage[def.pageId]
  if not list then list = {}; sectionsByPage[def.pageId] = list end
  local existing = sectionByKey[key]
  if existing then
    for k, v in pairs(def) do existing[k] = v end
    def = existing
  else
    sectionByKey[key] = def
    list[#list + 1] = def
  end
  table.sort(list, function(a, b) return (a.order or 999) < (b.order or 999) end)
  return def
end

function Reg.RegisterOption(opt)
  if type(opt) ~= "table" or type(opt.id) ~= "string" or type(opt.pageId) ~= "string" then return end
  opt.sectionId = opt.sectionId or "general"
  opt.order = opt.order or nextOrder()
  local page = pageById[opt.pageId]
  if opt.moduleName == nil and page and page.moduleName then
    opt.moduleName = page.moduleName
  end
  local secKey = opt.pageId .. ":" .. opt.sectionId
  local sec = sectionByKey[secKey]
  if opt.advanced == nil and sec and sec.advanced then
    opt.advanced = true
  end
  local bucket = optionsBySection[secKey]
  if not bucket then bucket = {}; optionsBySection[secKey] = bucket end
  local existing = optionById[opt.id]
  if existing then
    for k, v in pairs(opt) do existing[k] = v end
    opt = existing
  else
    optionById[opt.id] = opt
    optionsList[#optionsList + 1] = opt
    bucket[#bucket + 1] = opt
  end
  table.sort(bucket, function(a, b) return (a.order or 999) < (b.order or 999) end)
  return opt
end

function Reg.RegisterOptions(list)
  if type(list) ~= "table" then return end
  for i = 1, #list do Reg.RegisterOption(list[i]) end
end

function Reg.GetGroups()
  local out = {}
  for _, g in ipairs(groups) do
    local p = Reg.GetPagesForGroup(g.id)
    if #p > 0 then out[#out + 1] = g end
  end
  return out
end

function Reg.GetPagesForGroup(groupId)
  local out = {}
  for _, p in ipairs(pages) do
    if p.groupId == groupId and clientAllowed(p.clientFilter) then
      out[#out + 1] = p
    end
  end
  table.sort(out, function(a, b) return (a.order or 999) < (b.order or 999) end)
  return out
end

function Reg.GetAllPages()
  local out = {}
  for _, g in ipairs(groups) do
    for _, p in ipairs(Reg.GetPagesForGroup(g.id)) do
      out[#out + 1] = p
    end
  end
  return out
end

function Reg.GetPage(pageId)
  return pageById[pageId]
end

function Reg.GetGroup(groupId)
  return groupById[groupId]
end

function Reg.GetSections(pageId)
  return sectionsByPage[pageId] or {}
end

function Reg.GetSectionOptions(pageId, sectionId)
  local key = pageId .. ":" .. sectionId
  local static = optionsBySection[key] or {}
  local sec = sectionByKey[key]
  if not (sec and type(sec.dynamicOptions) == "function") then
    return static
  end
  local out = {}
  for i = 1, #static do out[#out + 1] = static[i] end
  local ok, dyn = pcall(sec.dynamicOptions)
  if ok and type(dyn) == "table" then
    local page = pageById[pageId]
    for i = 1, #dyn do
      local o = dyn[i]
      if type(o) == "table" then
        o.pageId = o.pageId or pageId
        o.sectionId = o.sectionId or sectionId
        if o.moduleName == nil and page and page.moduleName then o.moduleName = page.moduleName end
        if o.advanced == nil and sec.advanced then o.advanced = true end
        out[#out + 1] = o
      end
    end
  end
  return out
end

function Reg.GetOption(optId)
  return optionById[optId]
end

function Reg.GetAllOptions()
  return optionsList
end

function Reg.ResolvePageId(token)
  if type(token) ~= "string" or token == "" then return nil end
  if pageById[token] and clientAllowed(pageById[token].clientFilter) then return token end
  if legacyToPage[token] then
    local pid = legacyToPage[token]
    if pageById[pid] and clientAllowed(pageById[pid].clientFilter) then return pid end
  end
  local low = token:lower()
  if legacyToPage[low] then
    local pid = legacyToPage[low]
    if pageById[pid] and clientAllowed(pageById[pid].clientFilter) then return pid end
  end
  local wordTarget = BIT.tabWords and BIT.tabWords[low] or nil
  if wordTarget then
    if pageById[wordTarget] and clientAllowed(pageById[wordTarget].clientFilter) then return wordTarget end
    if legacyToPage[wordTarget] then
      local pid = legacyToPage[wordTarget]
      if pageById[pid] and clientAllowed(pageById[pid].clientFilter) then return pid end
    end
  end
  for _, p in ipairs(Reg.GetAllPages()) do
    if p.id:lower() == low then return p.id end
  end
  return nil
end

---------------------------------------------------------------------------------------------
-- Helper text evaluators (safe even before module runtime or with dynamic labels)
---------------------------------------------------------------------------------------------

local function resolveLabel(opt)
  if type(opt.getLabel) == "function" then
    local ok, txt = pcall(opt.getLabel)
    if ok and type(txt) == "string" then return txt end
  end
  if type(opt.label) ~= "string" then return "" end
  if opt.literal then return opt.label end
  return BIT.L(opt.label)
end

local function resolveTooltip(opt)
  if type(opt.getTooltip) == "function" then
    local ok, title, body = pcall(opt.getTooltip)
    if ok and (title or body) then
      return title or resolveLabel(opt), body
    end
  end
  local tip = opt.tooltip
  if not tip and BIT.Looks and BIT.Looks.COMMON_TIPS and type(opt.label) == "string" and not opt.literal then
    tip = BIT.Looks.COMMON_TIPS[opt.label]
  end
  if type(tip) == "string" and tip ~= "" then
    return resolveLabel(opt), opt.literalTooltip and tip or BIT.L(tip)
  end
  return nil, nil
end

local function resolveOptionsList(opt)
  if type(opt.options) == "function" then
    local ok, res = pcall(opt.options)
    if ok and type(res) == "table" then return res end
    return {}
  end
  if type(opt.options) == "table" then return opt.options end
  if opt.type == "color" and BIT.Looks and type(BIT.Looks.ColorList) == "function" then
    return BIT.Looks.ColorList(opt.extraColors)
  end
  return {}
end

local function isOptionHidden(opt)
  if not clientAllowed(opt.clientFilter) then return true end
  if type(opt.hidden) == "function" then
    local ok, hide = pcall(opt.hidden)
    if ok and hide then return true end
  end
  return false
end

-- Options a liquid stands in for (Core/SettingsEssentials.lua): dimmed while liquid animations are on.
local liquidReplaces = {}
function Reg.SetLiquidReplaces(ids)
  for i = 1, #ids do liquidReplaces[ids[i]] = true end
end

local function isLiquidInstead(opt)
  return liquidReplaces[opt.id] == true and BIT.LiquidFX ~= nil and BIT.LiquidFX.On()
end

local function isOptionDisabled(opt)
  if isLiquidInstead(opt) then return true end
  if opt.moduleName and not Reg.IsModuleReady(opt.moduleName) then return true end
  if type(opt.disabled) == "function" then
    local ok, dis = pcall(opt.disabled)
    if ok and dis then return true end
  end
  return false
end

---------------------------------------------------------------------------------------------
-- Short pages: the essentials of a big page first (Core/SettingsEssentials.lua), the rest on demand
---------------------------------------------------------------------------------------------

local essentialsByPage = {}
local expandedPages = {} -- opened in full for this session only: a search result leads to an option not listed there

-- cards: array of { title, layout?, flatOnly?, option ids... }. Ids of other pages' options work as well.
-- { id, label } instead of an id gives the option a label that is clear without its section's title.
-- flatOnly: set of ids left out while liquid animations are on.
function Reg.SetEssentials(pageId, cards)
  essentialsByPage[pageId] = cards
end

local function fullPages(create)
  local saved = type(BIT.GlobalDB) == "function" and BIT.GlobalDB() or nil
  if type(saved) ~= "table" then return nil end
  if type(saved.settingsFullPages) ~= "table" then
    if not create then return nil end
    saved.settingsFullPages = {}
  end
  return saved.settingsFullPages
end

-- nil: the page has no short version. true: it is shown short.
function Reg.IsShort(pageId)
  if not essentialsByPage[pageId] then return nil end
  if expandedPages[pageId] then return false end
  local full = fullPages(false)
  return not (full and full[pageId])
end

-- forNow: until the next reload only.
function Reg.SetShort(pageId, short, forNow)
  expandedPages[pageId] = (not short and forNow) and true or nil
  if forNow then return end
  local full = fullPages(not short)
  if full then full[pageId] = not short and true or nil end
end

local function isEssential(pageId, optId)
  for _, card in ipairs(essentialsByPage[pageId] or {}) do
    for i = 1, #card do
      local entry = card[i]
      if (type(entry) == "table" and entry[1] or entry) == optId then return true end
    end
  end
  return false
end

-- Opens the page in full when a jump leads to an option its short version does not show.
function Reg.Reveal(opt)
  if Reg.IsShort(opt.pageId) and (not isEssential(opt.pageId, opt.id) or isOptionDisabled(opt)) then
    Reg.SetShort(opt.pageId, false, true)
  end
end

-- The options a card of a short page shows right now.
local function essentialOptions(card, out)
  local without = card.flatOnly and BIT.LiquidFX and BIT.LiquidFX.On() and card.flatOnly or nil
  for i = 1, #card do
    local opt = card[i]
    if type(opt) == "table" then
      if not opt.option and optionById[opt[1]] then
        opt.option = setmetatable({ label = opt[2] }, { __index = optionById[opt[1]] })
      end
      opt = opt.option
    else
      opt = optionById[opt]
    end
    if opt and not (without and without[opt.id]) and not isOptionHidden(opt) and not isOptionDisabled(opt) then
      out[#out + 1] = opt
    end
  end
  return out
end

-- Everything visible on a page, notes aside.
function Reg.CountOptions(pageId)
  local count = 0
  for _, sec in ipairs(Reg.GetSections(pageId)) do
    local hide = false
    if type(sec.hidden) == "function" then
      local ok, h = pcall(sec.hidden)
      hide = ok and h and true or false
    end
    if not hide then
      for _, opt in ipairs(Reg.GetSectionOptions(pageId, sec.id)) do
        if opt.type ~= "note" and not isOptionHidden(opt) then count = count + 1 end
      end
    end
  end
  return count
end

---------------------------------------------------------------------------------------------
-- Search Indexer & Live Query Engine
---------------------------------------------------------------------------------------------

local MAX_SEARCH_RESULTS = 60

local function matchScore(tokens, labelFold, rawLabelFold, extraFold, tipFold)
  local score = 0
  for i = 1, #tokens do
    local tok = tokens[i]
    local hit = false
    if labelFold:find(tok, 1, true) then
      hit = true
      score = score + (labelFold:sub(1, #tok) == tok and 40 or 25)
    elseif rawLabelFold ~= "" and rawLabelFold:find(tok, 1, true) then
      hit = true
      score = score + (rawLabelFold:sub(1, #tok) == tok and 35 or 20)
    elseif extraFold:find(tok, 1, true) then
      hit = true
      score = score + 14
    elseif tipFold:find(tok, 1, true) then
      hit = true
      score = score + 8
    end
    if not hit then return 0 end
  end
  return score
end

function Reg.Search(rawQuery)
  local folded = foldText(rawQuery)
  if folded == "" then return {}, 0 end
  local tokens = {}
  for tok in folded:gmatch("%S+") do tokens[#tokens + 1] = tok end
  if #tokens == 0 then return {}, 0 end

  local matches = {}
  local allPages = Reg.GetAllPages()
  for pi, page in ipairs(allPages) do
    local group = groupById[page.groupId]
    local gTitle = group and BIT.L(group.title) or ""
    local pTitle = page.literalTitle and (page.title or "") or BIT.L(page.title or "")
    local pRawTitle = page.title or ""

    local secs = Reg.GetSections(page.id)
    for si, sec in ipairs(secs) do
      local secHidden = false
      if type(sec.hidden) == "function" then
        local okH, h = pcall(sec.hidden)
        if okH and h then secHidden = true end
      end
      if not secHidden then
        local sTitle = sec.literalTitle and (sec.title or "") or BIT.L(sec.title or "")
        local secKw = type(sec.keywords) == "table" and table.concat(sec.keywords, " ") or ""
        local opts = Reg.GetSectionOptions(page.id, sec.id)
        for oi, opt in ipairs(opts) do
          if opt.type ~= "note" and not isOptionHidden(opt) then
            local lbl = resolveLabel(opt)
            local rawLbl = type(opt.label) == "string" and opt.label or ""
            local _, tipBody = resolveTooltip(opt)
            local rawTip = type(opt.tooltip) == "string" and opt.tooltip or ""
            local kwParts = { opt.id or "", secKw, sTitle, sec.title or "", pTitle, pRawTitle, gTitle }
            if type(opt.keywords) == "table" then
              for k = 1, #opt.keywords do kwParts[#kwParts + 1] = opt.keywords[k] end
            end
            -- Index dropdown option labels too so users can search e.g. "Per cost", "Rainbow", "Blizzard proc".
            if opt.type == "dropdown" then
              local list = resolveOptionsList(opt)
              if type(list) == "table" and list.kind ~= "texture" and list.kind ~= "color" then
                for k = 1, #list do
                  local e = list[k]
                  if type(e) == "table" and type(e.label) == "string" and not e.header then
                    kwParts[#kwParts + 1] = e.label
                    if type(opt.labelOf) == "function" then
                      local okL, txt = pcall(opt.labelOf, e)
                      if okL and type(txt) == "string" then kwParts[#kwParts + 1] = txt end
                    elseif not e.literal then
                      kwParts[#kwParts + 1] = BIT.L(e.label)
                    end
                  end
                end
              end
            end
            local score = matchScore(
              tokens,
              foldText(lbl),
              foldText(rawLbl),
              foldText(table.concat(kwParts, " ")),
              foldText((tipBody or "") .. " " .. rawTip)
            )
            if score > 0 then
              matches[#matches + 1] = {
                score = score,
                page = page,
                group = group,
                section = sec,
                option = opt,
                orderKey = pi * 100000 + si * 1000 + oi,
              }
            end
          end
        end
      end
    end
  end

  table.sort(matches, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.orderKey < b.orderKey
  end)

  local total = #matches
  if total > MAX_SEARCH_RESULTS then
    local trimmed = {}
    for i = 1, MAX_SEARCH_RESULTS do trimmed[i] = matches[i] end
    return trimmed, total
  end
  return matches, total
end

---------------------------------------------------------------------------------------------
-- Pooled Declarative Page & Search Renderer
---------------------------------------------------------------------------------------------

local DISABLED_ALPHA = 0.35
local ROW_HEIGHT = 26
local CARD_PAD = 10
local CARD_GAP = 10

local function attachTooltip(frame, opt)
  frame:SetScript("OnEnter", function(self)
    local title, body = resolveTooltip(opt)
    if isLiquidInstead(opt) then
      local why = BIT.L("Liquid animations draw this themselves. Switch them off to use it.")
      body = body and body ~= "" and (body .. "\n\n|cffffcb40" .. why .. "|r") or why
    end
    if not body or body == "" then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title or resolveLabel(opt), 1, 0.82, 0)
    GameTooltip:AddLine(body, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)
end

function Reg.CreateRenderer(scrollCol, hostApi)
  local UI = BIT.UI
  local content = scrollCol.content
  local renderer = {}
  local accordionState = {} -- "pageId:sectionId" -> bool (open/closed)
  local customCache = {}    -- opt.id -> { frame, refresh, height }

  local pools = {
    card = {}, checkbox = {}, gridCheck = {}, slider = {},
    dropdown = {}, button = {}, editbox = {}, note = {},
    searchHeader = {}, customJump = {},
  }
  local active = {}         -- all frames currently checked out from pools
  local activeRows = {}     -- rows with :Refresh()
  local rowByOptId = {}     -- opt.id -> { row, widget, yTop, height }
  local activeCustoms = {}  -- custom frames currently shown
  local currentMode = nil   -- "page" | "search"
  local currentPageId = nil
  local currentQuery = ""
  local lastRenderWidth = 0
  local shownEssentials = nil -- ids on the short page as drawn: it is drawn again when a click adds or removes some
  local moreButton            -- under a short page: shows the rest
  local suppressResize = false

  function renderer:SetSuppressResize(on)
    suppressResize = on == true
  end

  local function seatIn(frame, parent)
    if frame:GetParent() ~= parent then frame:SetParent(parent) end
    if parent and type(frame.SetFrameLevel) == "function" and type(parent.GetFrameLevel) == "function" then
      frame:SetFrameLevel((parent:GetFrameLevel() or 0) + 1)
    end
  end

  local function acquire(kind, factory)
    local pool = pools[kind]
    local item = table.remove(pool)
    if not item then item = factory() end
    item._poolKind = kind
    if kind == "card" then
      if item:GetParent() ~= content then item:SetParent(content) end
    end
    item:ClearAllPoints()
    item:Show()
    active[#active + 1] = item
    return item
  end

  local function clearRowHandlers(item)
    item._updating = true
    if item._poolKind == "slider" and item.widget then
      item.widget:SetScript("OnValueChanged", nil)
      item.widget:SetScript("OnMouseWheel", nil)
    elseif item._poolKind == "editbox" and item.widget then
      item.widget:SetScript("OnEditFocusLost", nil)
      item.widget:SetScript("OnEnterPressed", nil)
      item.widget:SetScript("OnEscapePressed", nil)
      if type(item.widget.HasFocus) == "function" and item.widget:HasFocus() and type(item.widget.ClearFocus) == "function" then
        item.widget:ClearFocus()
      end
      if item.inlineBtn then item.inlineBtn:SetScript("OnClick", nil) end
    elseif (item._poolKind == "checkbox" or item._poolKind == "gridCheck" or item._poolKind == "dropdown"
        or item._poolKind == "button") and item.widget then
      item.widget:SetScript("OnClick", nil)
    elseif item._poolKind == "customJump" and item.jumpBtn then
      item.jumpBtn:SetScript("OnClick", nil)
    end
    item:SetScript("OnEnter", nil)
    item:SetScript("OnLeave", nil)
  end

  local function releaseAll()
    for i = #active, 1, -1 do
      local item = active[i]
      clearRowHandlers(item)
      item:Hide()
      item:ClearAllPoints()
      local kind = item._poolKind
      if kind and pools[kind] then pools[kind][#pools[kind] + 1] = item end
      active[i] = nil
    end
    for i = #activeCustoms, 1, -1 do
      local c = activeCustoms[i]
      c.frame:Hide()
      c.frame:ClearAllPoints()
      activeCustoms[i] = nil
    end
    if moreButton then moreButton:Hide() end
    shownEssentials = nil
    BIT.ClearArray(activeRows)
    BIT.ClearMap(rowByOptId)
  end

  -- A page with a short version reads as a table of contents in full: every section folds, the first one is open.
  local function isCollapsible(pageId, sec)
    return sec.advanced == true or sec.collapsible == true or essentialsByPage[pageId] ~= nil
  end

  local function isAccordionOpen(pageId, sec)
    if not sec then return true end
    if not isCollapsible(pageId, sec) then return true end
    local key = pageId .. ":" .. sec.id
    if accordionState[key] == nil then
      if essentialsByPage[pageId] then return Reg.GetSections(pageId)[1] == sec end
      return not (sec.collapsedByDefault ~= false)
    end
    return accordionState[key] == true
  end

  function renderer:SetAccordionOpen(pageId, sectionId, open)
    accordionState[pageId .. ":" .. sectionId] = open and true or false
  end

  local function essentialIds(pageId)
    local ids = {}
    for _, card in ipairs(essentialsByPage[pageId] or {}) do
      for _, opt in ipairs(essentialOptions(card, {})) do ids[#ids + 1] = opt.id end
    end
    return table.concat(ids, " ")
  end

  -- On a short page a switched-off parent takes its options along. Drawn on the next frame: the row that was clicked
  -- is still running its handler.
  local function syncEssentials()
    local before, pageId = shownEssentials, currentPageId
    if not before or essentialIds(pageId) == before then return end
    C_Timer.After(0, function()
      if shownEssentials ~= before or currentPageId ~= pageId then return end
      renderer:RenderPage(pageId)
      if hostApi and hostApi.onLayoutChanged then hostApi.onLayoutChanged() end
    end)
  end

  local function afterUserChange(opt)
    if type(opt.onAfterChange) == "function" then pcall(opt.onAfterChange) end
    renderer:RefreshValues()
    if hostApi and type(hostApi.onOptionChanged) == "function" then
      hostApi.onOptionChanged(opt)
    end
  end

  -- Highlight matching query tokens inside plain label strings for Search Results.
  local function highlightQuery(text, rawQuery)
    if type(text) ~= "string" or text == "" or type(rawQuery) ~= "string" or rawQuery == "" then return text end
    local clean = stripEscapes(text)
    local q = stripEscapes(rawQuery)
    if #q < 2 then return clean end
    local escaped = q:gsub("([%%%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
    local loClean = foldText(clean)
    local loQ = foldText(q)
    -- Fast case-insensitive match for ASCII tokens (safe UTF-8 slicing).
    if q:match("^[%w%s%-]+$") then
      local out = clean:gsub("([" .. q:sub(1, 1):lower() .. q:sub(1, 1):upper() .. "]" .. escaped:sub(2) .. ")",
        "|cffffe47a%1|r")
      if out ~= clean then return out end
    end
    local sIdx = loClean:find(loQ, 1, true)
    if sIdx then
      local eIdx = sIdx + #loQ - 1
      if eIdx <= #clean then
        return clean:sub(1, sIdx - 1) .. "|cffffe47a" .. clean:sub(sIdx, eIdx) .. "|r" .. clean:sub(eIdx + 1)
      end
    end
    return clean
  end

  -- Widget factories -----------------------------------------------------------------------
  local F = UI.SURFACE
  local function newCard()
    local card = UI.HairlineCard(content, { bg = F.cardBg, border = F.border })
    local headBtn = CreateFrame("Button", nil, card)
    headBtn:SetHeight(28)
    headBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -2)
    headBtn:SetPoint("RIGHT", card, "RIGHT", -CARD_PAD, 0)
    UI.RowHighlight(headBtn)
    local chevron = UI.Chevron(headBtn, 16)
    chevron:SetPoint("LEFT", 4, 0)
    local title = headBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)

    local rule = card:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(F.borderSoft[1], F.borderSoft[2], F.borderSoft[3], F.borderSoft[4])
    rule:SetHeight(1)

    local badge = CreateFrame("Frame", nil, card)
    badge:SetHeight(18)
    badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    badge.text:SetPoint("CENTER", 0, 0)
    badge.text:SetTextColor(0.6, 0.6, 0.6)
    badge:Hide()

    local actBtn = UI.FlatButton(card, "", 96, nil, { height = 20, kind = "ghost" })
    actBtn:Hide()

    local note = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetJustifyH("LEFT")
    note:SetWordWrap(true)
    note:SetTextColor(0.65, 0.65, 0.65)
    note:Hide()

    card.headBtn, card.chevron, card.title, card.rule, card.badge, card.actBtn, card.note =
      headBtn, chevron, title, rule, badge, actBtn, note
    return card
  end

  local function addRowChrome(row)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(F.hoverRow[1], F.hoverRow[2], F.hoverRow[3], F.hoverRow[4])
  end

  local function newCheckbox()
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROW_HEIGHT)
    addRowChrome(row)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetJustifyH("LEFT")
    row.label:SetTextColor(1, 1, 1)
    local box = CreateFrame("CheckButton", nil, row)
    box:SetSize(22, 22)
    UI.SkinCheck(box)
    row.widget = box
    box.settingsRow = row
    return row
  end

  local function newGridCheck()
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(24)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(F.hoverRow[1], F.hoverRow[2], F.hoverRow[3], F.hoverRow[4])
    local box = CreateFrame("CheckButton", nil, row)
    box:SetSize(20, 20)
    box:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -2)
    UI.SkinCheck(box)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, -3)
    row.label:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(true)
    row.label:SetTextColor(1, 1, 1)
    row.widget = box
    box.settingsRow = row
    return row
  end

  local function newSlider()
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROW_HEIGHT)
    addRowChrome(row)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetJustifyH("LEFT")
    row.label:SetTextColor(1, 1, 1)
    local sl = CreateFrame("Slider", nil, row)
    sl:SetOrientation("HORIZONTAL")
    sl:SetHeight(16)
    sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    UI.SkinSlider(sl, 5)
    local val = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    val:SetWidth(44)
    val:SetJustifyH("RIGHT")
    val:SetTextColor(1, 1, 1)
    row.widget = sl
    row.valueText = val
    sl.settingsRow = row
    return row
  end

  local function newDropdown()
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROW_HEIGHT)
    addRowChrome(row)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetJustifyH("LEFT")
    row.label:SetTextColor(1, 1, 1)
    local btn = CreateFrame("Button", nil, row)
    btn:SetHeight(24)
    UI.DropdownArt(btn)
    local swatch = btn:CreateTexture(nil, "ARTWORK")
    swatch:SetPoint("LEFT", 8, 0)
    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    btn.label, btn.swatch = text, swatch
    row.widget = btn
    btn.settingsRow = row
    return row
  end

  local function newButtonRow()
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROW_HEIGHT)
    addRowChrome(row)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetJustifyH("LEFT")
    row.label:SetTextColor(1, 1, 1)
    local btn = UI.FlatButton(row, "", 160, nil, { height = 22, kind = "subtle" })
    row.widget = btn
    btn.settingsRow = row
    return row
  end

  local function newEditBoxRow()
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROW_HEIGHT)
    addRowChrome(row)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetJustifyH("LEFT")
    row.label:SetTextColor(1, 1, 1)
    local box = CreateFrame("EditBox", nil, row)
    box:SetSize(160, 22)
    UI.InputArt(box)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetTextInsets(6, 6, 0, 0)
    box:SetAutoFocus(false)
    local subBtn = UI.FlatButton(row, "", 56, nil, { height = 22, kind = "subtle" })
    subBtn:Hide()
    row.widget = box
    row.inlineBtn = subBtn
    box.settingsRow = row
    subBtn.settingsRow = row
    return row
  end

  local function newNoteRow()
    local row = CreateFrame("Frame", nil, content)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.text:SetPoint("TOPLEFT", 6, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(true)
    row.text:SetTextColor(0.65, 0.65, 0.65)
    return row
  end

  local function newCustomJump()
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(38)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("TOPLEFT", 6, -4)
    row.label:SetJustifyH("LEFT")
    row.label:SetTextColor(1, 1, 1)
    row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.desc:SetPoint("TOPLEFT", 6, -20)
    row.desc:SetJustifyH("LEFT")
    row.desc:SetWordWrap(false)
    row.jumpBtn = UI.FlatButton(row, "", 108, nil, { height = 22, kind = "ghost" })
    row.jumpBtn:SetPoint("RIGHT", -4, 0)
    row.label:SetPoint("RIGHT", row.jumpBtn, "LEFT", -8, 0)
    row.desc:SetPoint("RIGHT", row.jumpBtn, "LEFT", -8, 0)
    row.widget = row.jumpBtn
    return row
  end

  -- Bind one option into a pooled row inside `card` ----------------------------------------
  local function applyRowDim(row, widget, extraWidget, dimmed)
    row:SetAlpha(dimmed and DISABLED_ALPHA or 1)
    row.dimmed = dimmed and true or false
    if widget then
      widget.settingsRow = row
      widget:EnableMouse(not dimmed)
      if type(widget.SetEnabled) == "function" then pcall(widget.SetEnabled, widget, not dimmed) end
      if widget.EnableMouseWheel then widget:EnableMouseWheel(not dimmed) end
    end
    if extraWidget and extraWidget:IsShown() then
      extraWidget.settingsRow = row
      extraWidget:EnableMouse(not dimmed)
      if type(extraWidget.SetEnabled) == "function" then pcall(extraWidget.SetEnabled, extraWidget, not dimmed) end
    end
  end

  local function bindOptionRow(card, opt, innerW, yCard, yAbsBase, isSearch)
    local isIndented = (not isSearch) and ((opt.indent or 0) > 0)
    local indent = isIndented and ((opt.indent or 0) * 14) or 0
    local controlW = math.min(254, math.max(168, math.floor(innerW * 0.44)))
    local controlX = innerW - controlW - 4
    local labelW = math.max(120, controlX - 16 - indent)
    local modOff = opt.moduleName and not Reg.IsModuleReady(opt.moduleName)
    local function displayLabel()
      local raw = resolveLabel(opt)
      if isSearch and currentQuery ~= "" then return highlightQuery(raw, currentQuery) end
      return raw
    end

    -- In Search Results, custom widgets and switched-off modules render a clean Jump card.
    if isSearch and (opt.type == "custom" or modOff) then
      local row = acquire("customJump", newCustomJump)
      seatIn(row, card)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -yCard)
      row:SetWidth(innerW)
      row.label:SetText(resolveLabel(opt))
      local _, body = resolveTooltip(opt)
      row.desc:SetText(modOff
        and BIT.L("Module switched off — open section to enable and edit.")
        or (body and stripEscapes(body) or BIT.L("Interactive panel — click Go to section.")))
      row.jumpBtn:SetText(BIT.L("Go to section"))
      local fs = row.jumpBtn:GetFontString()
      local tw = fs and fs:GetStringWidth() or 90
      row.jumpBtn:SetWidth(math.max(96, math.ceil(tw) + 18))
      row.jumpBtn:SetScript("OnClick", function()
        if hostApi and hostApi.jumpToOption then hostApi.jumpToOption(opt) end
      end)
      attachTooltip(row, opt)
      return row, 38
    end

    if opt.type == "note" then
      local row = acquire("note", newNoteRow)
      seatIn(row, card)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + indent, -yCard)
      row:SetWidth(innerW - indent)
      row.text:SetWidth(math.max(80, innerW - indent - 8))
      function row:Refresh()
        self.text:SetText(resolveLabel(opt))
      end
      row:Refresh()
      local h = math.max(16, math.ceil((row.text:GetStringHeight() or 14) + 6))
      row:SetHeight(h)
      activeRows[#activeRows + 1] = row
      return row, h + 2
    end

    if opt.type == "custom" then
      local entry = customCache[opt.id]
      if not entry then
        local holder = CreateFrame("Frame", nil, card)
        holder:SetWidth(innerW)
        local h, refreshFn = 40, nil
        if type(opt.buildCustom) == "function" then
          local ok, retH, retRefresh = pcall(opt.buildCustom, holder, innerW, {
            relayout = function() renderer:Relayout() end,
            refreshValues = function() renderer:RefreshValues() end,
            openPage = hostApi and hostApi.openPage or nil,
          })
          if ok then
            if type(retH) == "number" and retH > 0 then h = retH end
            if type(retRefresh) == "function" then refreshFn = retRefresh end
          elseif BIT.Say then
            BIT.Say("Custom settings section " .. tostring(opt.id) .. " failed: " .. tostring(retH))
          end
        end
        holder:SetHeight(h)
        entry = { frame = holder, refresh = refreshFn, height = h }
        customCache[opt.id] = entry
      end
      seatIn(entry.frame, card)
      entry.frame:ClearAllPoints()
      entry.frame:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -yCard)
      entry.frame:SetWidth(innerW)
      entry.frame:Show()
      if type(entry.refresh) == "function" then
        local ok, newH = pcall(entry.refresh, innerW)
        if ok and type(newH) == "number" and newH > 0 then
          entry.height = newH
          entry.frame:SetHeight(newH)
        end
      end
      local h = math.max(20, math.ceil(entry.frame:GetHeight() or entry.height or 40))
      activeCustoms[#activeCustoms + 1] = entry
      rowByOptId[opt.id] = { row = entry.frame, widget = entry.frame, yTop = yAbsBase + yCard, height = h }
      return entry.frame, h + 4
    end

    if opt.type == "checkbox" then
      local row = acquire("checkbox", newCheckbox)
      seatIn(row, card)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -yCard)
      row:SetWidth(innerW)
      row.label:ClearAllPoints()
      row.label:SetPoint("LEFT", 6 + indent, 0)
      row.label:SetWidth(labelW)
      row.label:SetText(displayLabel())
      row.widget:ClearAllPoints()
      row.widget:SetPoint("LEFT", row, "LEFT", controlX, 0)
      UI.FitRow(row, ROW_HEIGHT)
      attachTooltip(row, opt)
      row.widget:SetScript("OnClick", function(self)
        local v = self:GetChecked() and true or false
        if type(opt.set) == "function" then opt.set(v) end
        afterUserChange(opt)
      end)
      function row:Refresh()
        if type(opt.getLabel) == "function" then self.label:SetText(displayLabel()) end
        local v = type(opt.get) == "function" and (opt.get() and true or false) or false
        self.widget:SetChecked(v)
        applyRowDim(self, self.widget, nil, isOptionDisabled(opt))
      end
      row:Refresh()
      activeRows[#activeRows + 1] = row
      local h = math.max(ROW_HEIGHT, math.ceil(row:GetHeight() or ROW_HEIGHT))
      rowByOptId[opt.id] = { row = row, widget = row.widget, yTop = yAbsBase + yCard, height = h }
      return row, h + 2
    end

    if opt.type == "slider" then
      local row = acquire("slider", newSlider)
      seatIn(row, card)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -yCard)
      row:SetWidth(innerW)
      row.label:ClearAllPoints()
      row.label:SetPoint("LEFT", 6 + indent, 0)
      row.label:SetWidth(labelW)
      row.label:SetText(displayLabel())
      local sl = row.widget
      local valText = row.valueText
      sl:ClearAllPoints()
      sl:SetPoint("LEFT", row, "LEFT", controlX, 0)
      sl:SetWidth(math.max(96, controlW - 50))
      valText:ClearAllPoints()
      valText:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      valText:SetWidth(44)
      local minV, maxV, step = opt.min or 0, opt.max or 100, opt.step or 1
      -- Detach OnValueChanged and guard before SetMinMaxValues / SetValueStep / SetValue so
      -- pooled sliders never fire a previous option's callback and corrupt SavedVariables.
      row._updating = true
      sl:SetScript("OnValueChanged", nil)
      sl:SetScript("OnMouseWheel", nil)
      sl:SetMinMaxValues(minV, maxV)
      sl:SetValueStep(step)
      if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
      UI.FitRow(row, ROW_HEIGHT)
      attachTooltip(row, opt)

      local suffix = opt.suffix or ""
      local fmt = opt.format or opt.display
      local function showVal(v)
        if type(fmt) == "function" then valText:SetText(fmt(v))
        elseif step < 1 then valText:SetText(string.format("%.2f", v) .. suffix)
        else valText:SetText(string.format("%d", math.floor(v + 0.5)) .. suffix) end
      end
      function row:Refresh()
        if type(opt.getLabel) == "function" then self.label:SetText(displayLabel()) end
        self._updating = true
        local ok, v = pcall(function() return type(opt.get) == "function" and tonumber(opt.get()) or minV end)
        if ok then
          v = BIT.Clamp(v or minV, minV, maxV)
          pcall(sl.SetValue, sl, v)
          pcall(showVal, math.floor(v / step + 0.5) * step)
        end
        self._updating = false
        applyRowDim(self, sl, nil, isOptionDisabled(opt))
      end
      row:Refresh()
      sl:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        showVal(v)
        if row._updating then return end
        if type(opt.set) == "function" then opt.set(v) end
        afterUserChange(opt)
      end)
      sl:SetScript("OnMouseWheel", function(self, delta)
        if row.dimmed then return end
        self:SetValue(self:GetValue() + (delta or 0) * step)
      end)
      activeRows[#activeRows + 1] = row
      local h = math.max(ROW_HEIGHT, math.ceil(row:GetHeight() or ROW_HEIGHT))
      rowByOptId[opt.id] = { row = row, widget = sl, yTop = yAbsBase + yCard, height = h }
      return row, h + 2
    end

    if opt.type == "dropdown" or opt.type == "color" then
      local row = acquire("dropdown", newDropdown)
      seatIn(row, card)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -yCard)
      row:SetWidth(innerW)
      row.label:ClearAllPoints()
      row.label:SetPoint("LEFT", 6 + indent, 0)
      row.label:SetWidth(labelW)
      row.label:SetText(displayLabel())
      local btn = row.widget
      btn:ClearAllPoints()
      btn:SetPoint("LEFT", row, "LEFT", controlX, 0)
      btn:SetWidth(controlW)
      UI.FitRow(row, ROW_HEIGHT)
      attachTooltip(row, opt)

      local labelOf = opt.labelOf or function(entry)
        return entry.literal and entry.label or BIT.L(entry.label)
      end

      local function getList()
        local list = resolveOptionsList(opt)
        if opt.type == "color" and list.kind == nil then list.kind = "color" end
        return list
      end

      local function entryFor(list, value)
        local Looks = BIT.Looks
        local kind = list.kind
        if kind == "texture" and Looks and Looks.Merge then Looks.Merge(list) end
        for _, e in ipairs(list) do
          if e.id == value then return e end
        end
        if kind == "color" and Looks and Looks.ColorEntry then
          local e = Looks.ColorEntry(list, value)
          if e then return e end
        end
        if kind == "texture" and Looks and Looks.Texture then
          return Looks.Texture(value)
        end
        return nil
      end

      local function pick(id)
        if type(opt.set) == "function" then opt.set(id) end
        afterUserChange(opt)
      end

      btn:SetScript("OnClick", function(self)
        local Looks = BIT.Looks
        if not (Looks and Looks.PickList) then return end
        local list = getList()
        local cur = type(opt.get) == "function" and opt.get() or nil
        if list.kind == "color" then
          Looks.Choose(self, list, cur, pick)
        else
          if list.kind == "texture" and Looks.Merge then Looks.Merge(list) end
          local menuList = list
          if opt.labelOf then
            menuList = { kind = list.kind }
            for i, e in ipairs(list) do
              local copy = {}
              for k, v in pairs(e) do copy[k] = v end
              copy.label, copy.literal = labelOf(e), true
              menuList[i] = copy
            end
          end
          Looks.PickList(self, menuList, cur, pick)
        end
      end)

      function row:Refresh()
        if type(opt.getLabel) == "function" then self.label:SetText(displayLabel()) end
        local list = getList()
        local kind = list.kind
        local cur = type(opt.get) == "function" and opt.get() or nil
        local entry = entryFor(list, cur)
        btn.label:SetText(entry and labelOf(entry) or tostring(cur or ""))
        local sw = btn.swatch
        sw:SetHorizTile(false)
        sw:SetVertTile(false)
        local offset = 8
        if entry and entry.rgb then
          sw:SetSize(14, 12)
          sw:SetVertexColor(1, 1, 1, 1)
          sw:SetColorTexture(entry.rgb[1], entry.rgb[2], entry.rgb[3], 1)
          sw:Show()
          offset = 28
        elseif entry and entry.path and kind == "icon" then
          sw:SetSize(16, 16)
          sw:SetVertexColor(1, 1, 1, 1)
          sw:SetTexture(entry.path)
          sw:Show()
          offset = 30
        elseif entry and entry.path then
          sw:SetSize(34, 12)
          sw:SetTexture(entry.path, entry.tiled and "REPEAT" or nil, entry.tiled and "REPEAT" or nil)
          sw:SetHorizTile(entry.tiled or false)
          sw:SetVertTile(entry.tiled or false)
          if entry.raw then sw:SetVertexColor(1, 1, 1, 1) else sw:SetVertexColor(1, 0.62, 0.2, 1) end
          sw:Show()
          offset = 48
        else
          sw:Hide()
        end
        btn.label:ClearAllPoints()
        btn.label:SetPoint("LEFT", offset, 0)
        btn.label:SetPoint("RIGHT", -26, 0)
        applyRowDim(self, btn, nil, isOptionDisabled(opt))
      end
      row:Refresh()
      activeRows[#activeRows + 1] = row
      local h = math.max(ROW_HEIGHT, math.ceil(row:GetHeight() or ROW_HEIGHT))
      rowByOptId[opt.id] = { row = row, widget = btn, yTop = yAbsBase + yCard, height = h }
      return row, h + 2
    end

    if opt.type == "button" then
      local row = acquire("button", newButtonRow)
      seatIn(row, card)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -yCard)
      row:SetWidth(innerW)
      row.label:ClearAllPoints()
      row.label:SetPoint("LEFT", 6 + indent, 0)
      row.label:SetWidth(labelW)
      row.label:SetText(displayLabel())
      local btn = row.widget
      btn:ClearAllPoints()
      btn:SetPoint("LEFT", row, "LEFT", controlX, 0)
      btn:SetWidth(controlW)
      UI.FitRow(row, ROW_HEIGHT)
      attachTooltip(row, opt)
      btn:SetScript("OnClick", function()
        if type(opt.onClick) == "function" then opt.onClick() end
        afterUserChange(opt)
      end)
      function row:Refresh()
        if type(opt.getLabel) == "function" then self.label:SetText(displayLabel()) end
        local btxt = type(opt.buttonText) == "function" and opt.buttonText()
          or (opt.literalButton and opt.buttonText or BIT.L(opt.buttonText or "Run"))
        btn:SetText(btxt or "")
        applyRowDim(self, btn, nil, isOptionDisabled(opt))
      end
      row:Refresh()
      activeRows[#activeRows + 1] = row
      local h = math.max(ROW_HEIGHT, math.ceil(row:GetHeight() or ROW_HEIGHT))
      rowByOptId[opt.id] = { row = row, widget = btn, yTop = yAbsBase + yCard, height = h }
      return row, h + 2
    end

    if opt.type == "editbox" then
      local row = acquire("editbox", newEditBoxRow)
      seatIn(row, card)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -yCard)
      row:SetWidth(innerW)
      row.label:ClearAllPoints()
      row.label:SetPoint("LEFT", 6 + indent, 0)
      row.label:SetWidth(labelW)
      row.label:SetText(displayLabel())
      local box = row.widget
      local sub = row.inlineBtn
      box:ClearAllPoints()
      box:SetPoint("LEFT", row, "LEFT", controlX, 0)
      box:SetMaxLetters(opt.maxLetters or 120)
      local boxW = controlW
      if type(opt.inlineButton) == "table" then
        sub:SetText(opt.inlineButton.literal and opt.inlineButton.text or BIT.L(opt.inlineButton.text or "Pick"))
        local fs = sub:GetFontString()
        local sw = math.max(54, math.ceil((fs and fs:GetStringWidth() or 40)) + 20)
        sub:SetWidth(sw)
        sub:ClearAllPoints()
        sub:SetPoint("LEFT", box, "RIGHT", 6, 0)
        sub:SetScript("OnClick", function()
          if type(opt.inlineButton.onClick) == "function" then
            opt.inlineButton.onClick(box, function() afterUserChange(opt) end)
          end
        end)
        sub:Show()
        boxW = math.max(80, controlW - sw - 6)
      else
        sub:Hide()
      end
      box:SetWidth(boxW)
      UI.FitRow(row, ROW_HEIGHT)
      attachTooltip(row, opt)

      local function commit()
        if row._updating then return end
        local txt = BIT.Trim(box:GetText() or "")
        local prev = type(opt.get) == "function" and tostring(opt.get() or "") or ""
        if txt ~= prev then
          if type(opt.set) == "function" then opt.set(txt) end
          afterUserChange(opt)
        end
      end
      function row:Refresh()
        if type(opt.getLabel) == "function" then self.label:SetText(displayLabel()) end
        if not (type(box.HasFocus) == "function" and box:HasFocus()) then
          self._updating = true
          local ok, cur = pcall(function() return type(opt.get) == "function" and tostring(opt.get() or "") or "" end)
          if ok then pcall(box.SetText, box, cur) end
          self._updating = false
        end
        applyRowDim(self, box, sub, isOptionDisabled(opt))
      end
      row._updating = true
      row:Refresh()
      row._updating = false
      box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
      box:SetScript("OnEditFocusLost", commit)
      box:SetScript("OnEscapePressed", function(self)
        row._updating = true
        local cur = type(opt.get) == "function" and tostring(opt.get() or "") or ""
        self:SetText(cur)
        self:ClearFocus()
        row._updating = false
      end)
      activeRows[#activeRows + 1] = row
      local h = math.max(ROW_HEIGHT, math.ceil(row:GetHeight() or ROW_HEIGHT))
      rowByOptId[opt.id] = { row = row, widget = box, yTop = yAbsBase + yCard, height = h }
      return row, h + 2
    end

    return nil, 0
  end

  local function bindGridCheck(card, opt, colX, colW, yCard, yAbsBase)
    local row = acquire("gridCheck", newGridCheck)
    seatIn(row, card)
    row:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + colX, -yCard)
    row:SetWidth(colW)
    row.label:SetWidth(math.max(40, colW - 30))
    row.label:SetText(resolveLabel(opt))
    local sh = type(row.label.GetStringHeight) == "function" and row.label:GetStringHeight() or 14
    local h = math.max(24, math.ceil((type(sh) == "number" and sh or 14) + 10))
    row:SetHeight(h)
    attachTooltip(row, opt)
    row.widget:SetScript("OnClick", function(self)
      local v = self:GetChecked() and true or false
      if type(opt.set) == "function" then opt.set(v) end
      afterUserChange(opt)
    end)
    function row:Refresh()
      if type(opt.getLabel) == "function" then self.label:SetText(resolveLabel(opt)) end
      local v = type(opt.get) == "function" and (opt.get() and true or false) or false
      self.widget:SetChecked(v)
      applyRowDim(self, self.widget, nil, isOptionDisabled(opt))
    end
    row:Refresh()
    activeRows[#activeRows + 1] = row
    rowByOptId[opt.id] = { row = row, widget = row.widget, yTop = yAbsBase + yCard, height = h }
    return row, h
  end

  local function setupCardHeader(card, titleText, innerW, opts)
    local collapsible = opts and opts.collapsible
    local open = not collapsible or (opts and opts.open)
    if collapsible then
      card.chevron:SetExpanded(open)
      card.chevron:Show()
      card.title:ClearAllPoints()
      card.title:SetPoint("LEFT", card.chevron, "RIGHT", 7, 0)
      card.headBtn:EnableMouse(true)
      card.headBtn.gamepadSkip = nil
      card.headBtn:SetScript("OnClick", opts.onToggle)
    else
      card.chevron:Hide()
      card.title:ClearAllPoints()
      card.title:SetPoint("LEFT", 8, 0)
      card.headBtn:EnableMouse(false)
      card.headBtn.gamepadSkip = true
      card.headBtn:SetScript("OnClick", nil)
    end
    card.title:SetText(opts and opts.rawHeader and titleText or titleText)

    local rightAnchor = card
    local rightEdgePad = 10
    if opts and type(opts.headerAction) == "table" and (open or opts.showActionWhenCollapsed) then
      local ha = opts.headerAction
      local label = ha.literal and ha.label or BIT.L(ha.label or "")
      card.actBtn:SetText(label)
      card.actBtn:Fit(78, 160)
      card.actBtn:ClearAllPoints()
      card.actBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -rightEdgePad, -6)
      card.actBtn:SetScript("OnClick", function()
        if type(ha.onClick) == "function" then ha.onClick() end
        renderer:RefreshValues()
        if hostApi and type(hostApi.onOptionChanged) == "function" then hostApi.onOptionChanged(nil) end
      end)
      if ha.tooltip then
        card.actBtn:SetScript("OnEnter", function(self)
          GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
          GameTooltip:SetText(label, 1, 0.82, 0)
          GameTooltip:AddLine(BIT.L(ha.tooltip), 1, 1, 1, true)
          GameTooltip:Show()
        end)
        card.actBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      else
        card.actBtn:SetScript("OnEnter", nil)
        card.actBtn:SetScript("OnLeave", nil)
      end
      card.actBtn:Show()
      rightAnchor = card.actBtn
      rightEdgePad = 6
    else
      card.actBtn:Hide()
    end

    if opts and type(opts.badgeText) == "string" and opts.badgeText ~= "" then
      card.badge.text:SetText(opts.badgeText)
      local bw = math.max(52, math.ceil((card.badge.text:GetStringWidth() or 40)) + 16)
      card.badge:SetWidth(bw)
      card.badge:ClearAllPoints()
      if rightAnchor == card then
        card.badge:SetPoint("TOPRIGHT", card, "TOPRIGHT", -rightEdgePad, -7)
      else
        card.badge:SetPoint("RIGHT", rightAnchor, "LEFT", -rightEdgePad, 0)
      end
      card.badge:Show()
      rightAnchor = card.badge
      rightEdgePad = 6
    else
      card.badge:Hide()
    end

    -- Anchor headBtn strictly left of right-side badge/action button so clicks never overlap!
    card.headBtn:ClearAllPoints()
    card.headBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -2)
    if rightAnchor == card then
      card.headBtn:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    else
      card.headBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -6, 0)
    end
    card.title:SetPoint("RIGHT", card.headBtn, "RIGHT", -6, 0)

    local y = 32
    if open then
      card.rule:ClearAllPoints()
      card.rule:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -31)
      card.rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -31)
      card.rule:Show()
      y = 38
      local noteText = opts and opts.note or nil
      if type(noteText) == "function" then
        local ok, res = pcall(noteText)
        noteText = ok and res or nil
      end
      if type(noteText) == "string" and noteText ~= "" then
        card.note:ClearAllPoints()
        card.note:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + 2, -y)
        card.note:SetWidth(math.max(80, innerW - 4))
        card.note:SetText(opts.literalNote and noteText or BIT.L(noteText))
        card.note:Show()
        y = y + math.max(16, math.ceil((card.note:GetStringHeight() or 14) + 8))
      else
        card.note:Hide()
      end
    else
      card.rule:Hide()
      card.note:Hide()
    end
    return y
  end

  local function measureWidth()
    local w = type(scrollCol.scroll.GetWidth) == "function" and scrollCol.scroll:GetWidth() or 0
    if type(w) ~= "number" or w < 120 then w = 480 end
    return math.floor(w)
  end

  -- The rows of an open card, one below the other or its checkboxes in two columns. Returns the height so far.
  local function layRows(card, list, layout, innerW, cy, y)
    if layout ~= "grid2" then
      for _, opt in ipairs(list) do
        local _, h = bindOptionRow(card, opt, innerW, cy, y, false)
        cy = cy + h
      end
      return cy
    end
    local colGap = 14
    local colW = math.floor((innerW - colGap) / 2)
    local gridIdx = 0
    local rowMaxH = 24
    for _, opt in ipairs(list) do
      if opt.type == "checkbox" then
        local col = gridIdx % 2
        if col == 0 and gridIdx > 0 then
          cy = cy + rowMaxH + 4
          rowMaxH = 24
        end
        local _, h = bindGridCheck(card, opt, col * (colW + colGap), colW, cy, y)
        if h > rowMaxH then rowMaxH = h end
        gridIdx = gridIdx + 1
      else
        if gridIdx > 0 then
          cy = cy + rowMaxH + 6
          gridIdx = 0
          rowMaxH = 24
        end
        local _, h = bindOptionRow(card, opt, innerW, cy, y, false)
        cy = cy + h
      end
    end
    if gridIdx > 0 then cy = cy + rowMaxH + 4 end
    return cy
  end

  function renderer:SetShort(pageId, short)
    Reg.SetShort(pageId, short)
    self:RenderPage(pageId)
    if type(scrollCol.scroll.SetVerticalScroll) == "function" then
      scrollCol.scroll:SetVerticalScroll(0)
      if type(scrollCol.scroll.syncScroll) == "function" then scrollCol.scroll.syncScroll() end
    end
    if hostApi and hostApi.onLayoutChanged then hostApi.onLayoutChanged() end
    if hostApi and hostApi.onShortChanged then hostApi.onShortChanged() end
  end

  local function renderEssentials(pageId, cardW, innerW, y)
    for _, def in ipairs(essentialsByPage[pageId]) do
      local list = essentialOptions(def, {})
      if #list > 0 then
        local card = acquire("card", newCard)
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
        card:SetWidth(cardW)
        local cy = setupCardHeader(card, BIT.L(def.title), innerW, nil)
        cy = layRows(card, list, def.layout, innerW, cy, y)
        card:SetHeight(cy + 8)
        y = y + card:GetHeight() + CARD_GAP
      end
    end
    shownEssentials = essentialIds(pageId)
    if not moreButton then
      moreButton = UI.FlatButton(content, "", 220, function() renderer:SetShort(currentPageId, false) end,
        { height = 26, kind = "subtle" })
    end
    moreButton:SetText(string.format(BIT.L("Show all %d settings"), Reg.CountOptions(pageId)))
    moreButton:Fit(180, 320)
    moreButton:ClearAllPoints()
    moreButton:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -(y + 2))
    moreButton:Show()
    return y + 34
  end

  -- Render one declarative page ------------------------------------------------------------
  function renderer:RenderPage(pageId)
    currentMode = "page"
    currentPageId = pageId
    releaseAll()
    local page = Reg.GetPage(pageId)
    if not page then scrollCol:Fit(1); return end

    local fullW = measureWidth()
    lastRenderWidth = fullW
    local cardW = math.max(240, fullW - 8)
    local innerW = cardW - 2 * CARD_PAD
    local y = 6

    -- Switched-off module gate: show lightweight notice (and OFF appearance editor if supported) without waking DB.
    if page.moduleName and not Reg.IsModuleReady(page.moduleName) then
      local card = acquire("card", newCard)
      card:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
      card:SetWidth(cardW)
      local cy = setupCardHeader(card, BIT.L("Module switched off"), innerW, {
        note = page.subtitle and (BIT.L(page.subtitle) .. "\n\n"
          .. BIT.L("This module is switched off. Tick Enable above to open its settings and live preview before the next reload."))
          or BIT.L("This module is switched off. Tick Enable above to open its settings and live preview before the next reload."),
        literalNote = true,
      })
      local tab = BIT.tabs and BIT.tabs[page.moduleName]
      if tab and tab.usesStyle and type(BIT.UI.Appearance) == "function" then
        local offKey = "__off_appearance_" .. page.moduleName
        local entry = customCache[offKey]
        if not entry then
          local holder = CreateFrame("Frame", nil, card)
          local caps = BIT.DeepCopy(tab.capabilities or {})
          caps.width = math.max(320, innerW)
          local ok, panel = pcall(BIT.UI.Appearance, holder, page.moduleName, caps, function()
            if renderer.Relayout then renderer:Relayout() end
          end, tab.legacy)
          if ok and panel then
            panel:SetPoint("TOPLEFT", 0, 0)
            panel.onLayout = function()
              holder:SetHeight(math.max(40, panel:GetHeight() or 120))
              renderer:Relayout()
            end
            holder:SetSize(innerW, math.max(40, panel:GetHeight() or 120))
            entry = { frame = holder, panel = panel, height = holder:GetHeight() }
            customCache[offKey] = entry
          end
        end
        if entry then
          seatIn(entry.frame, card)
          entry.frame:SetWidth(innerW)
          entry.frame:ClearAllPoints()
          entry.frame:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -cy)
          entry.frame:Show()
          if entry.panel and entry.panel.Refresh then entry.panel:Refresh() end
          cy = cy + math.max(40, entry.frame:GetHeight() or 120) + 8
          activeCustoms[#activeCustoms + 1] = entry
        end
      end
      card:SetHeight(cy + 8)
      y = y + card:GetHeight() + CARD_GAP
      scrollCol:Fit(y + 10)
      return
    end

    if Reg.IsShort(pageId) then
      scrollCol:Fit(renderEssentials(pageId, cardW, innerW, y) + 12)
      return
    end

    local secs = Reg.GetSections(pageId)
    for _, sec in ipairs(secs) do
      local secHidden = false
      if type(sec.hidden) == "function" then
        local okH, h = pcall(sec.hidden)
        if okH and h then secHidden = true end
      end
      if not secHidden then
        local opts = Reg.GetSectionOptions(pageId, sec.id)
        local visibleOpts = {}
        for _, opt in ipairs(opts) do
          if not isOptionHidden(opt) then visibleOpts[#visibleOpts + 1] = opt end
        end
        if #visibleOpts > 0 or (sec.note and sec.showWhenEmpty) then
          local collapsible = isCollapsible(pageId, sec)
          local open = isAccordionOpen(pageId, sec)
          local card = acquire("card", newCard)
          card:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
          card:SetWidth(cardW)
          local title = sec.literalTitle and (sec.title or "") or BIT.L(sec.title or "")
          local optBadge
          if collapsible and not open then
            local cnt = 0
            for _, o in ipairs(visibleOpts) do
              if o.type ~= "note" then cnt = cnt + 1 end
            end
            if cnt > 0 then optBadge = string.format(BIT.L("%d options"), cnt) end
          elseif type(sec.badge) == "function" then
            local okB, bTxt = pcall(sec.badge)
            if okB and type(bTxt) == "string" and bTxt ~= "" then optBadge = bTxt end
          elseif type(sec.badge) == "string" and sec.badge ~= "" then
            optBadge = BIT.L(sec.badge)
          end
          local cy = setupCardHeader(card, title, innerW, {
            collapsible = collapsible,
            open = open,
            note = sec.note,
            literalNote = sec.literalNote,
            headerAction = sec.headerAction,
            badgeText = optBadge,
            showActionWhenCollapsed = sec.showActionWhenCollapsed,
            onToggle = function()
              renderer:SetAccordionOpen(pageId, sec.id, not open)
              renderer:RenderPage(pageId)
              if hostApi and hostApi.onLayoutChanged then hostApi.onLayoutChanged() end
            end,
          })

          if open then cy = layRows(card, visibleOpts, sec.layout, innerW, cy, y) end

          card:SetHeight(open and (cy + 8) or 32)
          y = y + card:GetHeight() + CARD_GAP
        end
      end
    end

    scrollCol:Fit(y + 12)
  end

  -- Render live Search Results grouped by Group > Page > Section ---------------------------
  function renderer:RenderSearch(query)
    currentMode = "search"
    currentQuery = query or ""
    releaseAll()
    local matches, total = Reg.Search(currentQuery)
    local fullW = measureWidth()
    lastRenderWidth = fullW
    local cardW = math.max(240, fullW - 8)
    local innerW = cardW - 2 * CARD_PAD
    local y = 6

    if #matches == 0 then
      local card = acquire("card", newCard)
      card:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
      card:SetWidth(cardW)
      local cy = setupCardHeader(card, BIT.L("No matching settings"), innerW, {
        note = string.format(BIT.L("No options matched \"%s\". Try another word (for example: kill, mana, nameplate, arrow, glow, sound)."),
          stripEscapes(currentQuery)),
        literalNote = true,
      })
      card:SetHeight(cy + 10)
      scrollCol:Fit(y + card:GetHeight() + 16)
      return 0, 0
    end

    -- Group consecutive/related matches by page + section while preserving top relevance order.
    local bucketList, bucketMap = {}, {}
    for _, m in ipairs(matches) do
      local secId = m.section and m.section.id or "__page__"
      local key = m.page.id .. ":" .. secId
      local b = bucketMap[key]
      if not b then
        b = { page = m.page, group = m.group, section = m.section, items = {} }
        bucketMap[key] = b
        bucketList[#bucketList + 1] = b
      end
      b.items[#b.items + 1] = m.option
    end

    for _, b in ipairs(bucketList) do
      local card = acquire("card", newCard)
      card:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
      card:SetWidth(cardW)
      local gName = b.group and BIT.L(b.group.title) or ""
      local pName = b.page.literalTitle and (b.page.title or "") or BIT.L(b.page.title or "")
      local sName = b.section and (b.section.literalTitle and b.section.title or BIT.L(b.section.title or "")) or nil
      local crumb = sName and (gName .. "  |cff7e8a9f>|r  " .. pName .. "  |cff7e8a9f>|r  " .. sName)
        or (gName .. "  |cff7e8a9f>|r  " .. pName)
      local firstOpt = b.items[1]
      local cy = setupCardHeader(card, crumb, innerW, {
        rawHeader = true,
        headerAction = {
          label = BIT.L("Go to section"),
          literal = true,
          onClick = function()
            if hostApi and hostApi.jumpToOption then hostApi.jumpToOption(firstOpt) end
          end,
        },
      })
      for _, opt in ipairs(b.items) do
        local _, h = bindOptionRow(card, opt, innerW, cy, y, true)
        cy = cy + h
      end
      card:SetHeight(cy + 8)
      y = y + card:GetHeight() + CARD_GAP
    end

    if total > #matches then
      local note = acquire("note", newNoteRow)
      note:SetPoint("TOPLEFT", content, "TOPLEFT", 10, -y)
      note:SetWidth(cardW - 12)
      note.text:SetWidth(cardW - 20)
      note.text:SetText(string.format(BIT.L("Showing top %d of %d matches. Type more letters to narrow down."), #matches, total))
      local nh = math.max(18, math.ceil((note.text:GetStringHeight() or 14) + 6))
      note:SetHeight(nh)
      y = y + nh + 8
    end

    scrollCol:Fit(y + 12)
    return #matches, total
  end

  function renderer:RefreshValues()
    for i = 1, #activeRows do
      local r = activeRows[i]
      if r and type(r.Refresh) == "function" then pcall(r.Refresh, r) end
    end
    syncEssentials()
  end

  function renderer:Relayout()
    if BIT.GamePadUI then BIT.GamePadUI.Clear() end
    if currentMode == "search" then
      self:RenderSearch(currentQuery)
    elseif currentMode == "page" and currentPageId then
      self:RenderPage(currentPageId)
    end
  end

  function renderer:CheckWidthChange()
    if suppressResize then return end
    local w = measureWidth()
    if math.abs(w - lastRenderWidth) >= 8 then
      self:Relayout()
    end
  end

  function renderer:ScrollToOption(optId)
    local info = rowByOptId[optId]
    if not info then return nil end
    local viewH = scrollCol.scroll:GetHeight() or 300
    local maxS = math.max(0, (content:GetHeight() or 0) - viewH)
    local targetY = math.max(0, math.min(maxS, info.yTop - math.floor(viewH * 0.3)))
    if type(scrollCol.scroll.SetVerticalScroll) == "function" then
      scrollCol.scroll:SetVerticalScroll(targetY)
      if type(scrollCol.scroll.syncScroll) == "function" then scrollCol.scroll.syncScroll() end
    end
    if UI.FlashHighlight and info.row then UI.FlashHighlight(info.row, 1.5) end
    return info.widget
  end

  function renderer:Clear()
    currentMode = nil
    releaseAll()
    scrollCol:Fit(1)
  end

  return renderer
end
