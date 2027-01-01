-- UsefulPlatesAndTooltips: secret-safe health bar text overlay (BIT.TextOverlay).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
-- Secret-safe FontString mirroring pattern (PlateTexts / CopyOtherTexts, SetAlphaFromBoolean)
-- adapted from Smooth Animated Bars (MIT License, Copyright (c) 2026 Jordan; see
-- Core/LICENSE-SmoothAnimatedBars.txt).
--
-- Keeps native bar text (nameplate unit names inside bars, health numbers/percents on
-- TargetFrame / FocusFrame / PlayerFrame / Nameplates, and third-party bar FontStrings like
-- HealthBarTextForever) crisp and readable strictly ABOVE DoesItDiePlus bar overlays,
-- without ever mutating Blizzard's FontStrings or reading combat-secret text/visibility/alpha values.

local _, BIT = ...
if not BIT then return end

local TO = {}
BIT.TextOverlay = TO

local STRATA_RANK = BIT.STRATA_RANK or {
    BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}
local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
local isSecret = BIT.IsSecret or function(v)
    return type(issecretvalue) == "function" and issecretvalue(v) or false
end

local SYNC_INTERVAL = 0.2
local STYLE_INTERVAL = 1.0
local HIDDEN_RETRY_INTERVAL = 0.5
local NAMED_KEYS = { "Text", "TextString", "LeftText", "RightText", "HealthBarText" }

local entries = setmetatable({}, { __mode = "k" })
local hookedRegions = setmetatable({}, { __mode = "k" })
local mirroredEntry = setmetatable({}, { __mode = "k" })
local activeEntries = {}
local activeCount = 0
local driver = nil
local elapsedAcc = 0
local regionsScratch = {}

local function pass(mine, setName, theirs, getName)
    local get = theirs[getName]
    local set = mine[setName]
    if type(get) == "function" and type(set) == "function" then
        set(mine, get(theirs))
    end
end

local function syncSourceText(mine, theirs)
    if type(theirs.GetText) ~= "function" or type(mine.SetText) ~= "function" then return end
    local ok, txt = pcall(theirs.GetText, theirs)
    if not ok then return end
    if isSecret(txt) then
        mine._lastText = nil
        pcall(mine.SetText, mine, txt)
    elseif mine._lastText ~= txt then
        mine._lastText = txt
        pcall(mine.SetText, mine, txt)
    end
end

local function onTheirsTextChanged(theirs)
    if isSecret(theirs) or type(theirs) ~= "table" then return end
    local entry = mirroredEntry[theirs]
    if not entry or not entry.active then return end
    local mine = entry.copies[theirs]
    if not mine then return end
    syncSourceText(mine, theirs)
end

local function hookSourceText(theirs)
    if hookedRegions[theirs] or type(hooksecurefunc) ~= "function" then return end
    hookedRegions[theirs] = true
    if type(theirs.SetText) == "function" then
        pcall(hooksecurefunc, theirs, "SetText", onTheirsTextChanged)
    end
    if type(theirs.SetFormattedText) == "function" then
        pcall(hooksecurefunc, theirs, "SetFormattedText", onTheirsTextChanged)
    end
end

local function isBarVisible(bar)
    if isSecret(bar) or type(bar) ~= "table" then return false end
    if type(bar.IsVisible) == "function" then
        local ok, vis = pcall(bar.IsVisible, bar)
        if ok and not isSecret(vis) and vis == false then return false end
    end
    if type(bar.GetEffectiveAlpha) == "function" then
        local ok, a = pcall(bar.GetEffectiveAlpha, bar)
        if ok and not isSecret(a) and type(a) == "number" and a < 0.01 then return false end
    end
    return true
end

local function nameInsideBar()
    local opts = rawget(_G, "NamePlateSetupOptions")
    local style = type(opts) == "table" and opts.unitNameAnchorStyle
    if type(style) ~= "number" or isSecret(style) then return nil end
    local consts = rawget(_G, "NamePlateConstants")
    local styles = type(consts) == "table" and consts.NAME_ANCHOR_STYLES
    local inside = type(styles) == "table" and styles.InsideHealthBar or 1
    return style == inside
end

local function plateTextHeight()
    local opts = rawget(_G, "NamePlateSetupOptions")
    local h = type(opts) == "table" and opts.healthBarFontHeight
    if type(h) == "number" and not isSecret(h) and h > 0 then return h end
    return nil
end

local function regionInsideBar(region, bar)
    if type(region.GetCenter) ~= "function" or type(bar.GetRect) ~= "function" then return false end
    local ok1, x, y = pcall(region.GetCenter, region)
    if not ok1 or type(x) ~= "number" or type(y) ~= "number" or isSecret(x) or isSecret(y) then return false end
    local ok2, l, b, w, h = pcall(bar.GetRect, bar)
    if not ok2 or type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number"
        or isSecret(l) or isSecret(b) or isSecret(w) or isSecret(h) then
        return false
    end
    return x >= l and x <= l + w and y >= b and y <= b + h
end

-- True when the source FontString's own parent is already drawn strictly above our TextOverlay frame
-- (so mirroring it would draw a duplicate underneath or redundantly).
local function alreadyAboveOverlay(theirs, overlayFrame)
    if type(theirs.GetParent) ~= "function" then return false end
    local okP, parent = pcall(theirs.GetParent, theirs)
    if not okP or isSecret(parent) or type(parent) ~= "table" then return false end
    if BIT.OwnOverlays and BIT.OwnOverlays[parent] then return true end
    local okS1, sTheirs = pcall(parent.GetFrameStrata, parent)
    local okS2, sOurs = pcall(overlayFrame.GetFrameStrata, overlayFrame)
    if okS1 and okS2 and not isSecret(sTheirs) and not isSecret(sOurs)
        and type(sTheirs) == "string" and type(sOurs) == "string" then
        local rT, rO = STRATA_RANK[sTheirs] or 0, STRATA_RANK[sOurs] or 0
        if rT > rO then return true end
        if rT < rO then return false end
    end
    local okL1, lTheirs = pcall(parent.GetFrameLevel, parent)
    local okL2, lOurs = pcall(overlayFrame.GetFrameLevel, overlayFrame)
    if okL1 and okL2 and not isSecret(lTheirs) and not isSecret(lOurs)
        and type(lTheirs) == "number" and type(lOurs) == "number" then
        return lTheirs > lOurs
    end
    return false
end

local function copyFont(mine, theirs, isPlate)
    local okObj, obj = pcall(theirs.GetFontObject, theirs)
    local height = isPlate and plateTextHeight() or nil
    if okObj and type(obj) == "table" then
        local overridden = false
        if type(theirs.GetFont) == "function" and type(obj.GetFont) == "function" then
            local okT, tp, ts, tf = pcall(theirs.GetFont, theirs)
            local okO, op, os, of = pcall(obj.GetFont, obj)
            if okT and okO and not isSecret(tp) and not isSecret(ts) and not isSecret(op) and not isSecret(os)
                and not isSecret(tf) and not isSecret(of)
                and type(tp) == "string" and type(ts) == "number"
                and (tp ~= op or math.abs(ts - (os or 0)) > 0.01 or (tf or "") ~= (of or "")) then
                overridden = true
                local fl = type(tf) == "string" and tf or ""
                if mine._fontObj ~= nil or mine._fontPath ~= tp or mine._fontSize ~= ts or mine._fontFlags ~= fl then
                    mine._fontObj, mine._fontPath, mine._fontSize, mine._fontFlags = nil, tp, ts, fl
                    mine._textH, mine._lineH = nil, nil
                    pcall(mine.SetFont, mine, tp, ts, fl)
                end
            end
        end
        if not overridden and mine._fontObj ~= obj then
            mine._fontObj, mine._fontPath, mine._fontSize, mine._fontFlags = obj, nil, nil, nil
            mine._textH, mine._lineH = nil, nil
            pcall(mine.SetFontObject, mine, obj)
        end
    elseif type(theirs.GetFont) == "function" then
        local okF, path, size, flags = pcall(theirs.GetFont, theirs)
        if okF and type(path) == "string" and type(size) == "number"
            and not isSecret(path) and not isSecret(size) then
            local fl = (not isSecret(flags) and type(flags) == "string") and flags or ""
            if mine._fontObj ~= nil or mine._fontPath ~= path or mine._fontSize ~= size or mine._fontFlags ~= fl then
                mine._fontObj, mine._fontPath, mine._fontSize, mine._fontFlags = nil, path, size, fl
                mine._textH, mine._lineH = nil, nil
                pcall(mine.SetFont, mine, path, size, fl)
            end
        end
    end
    if height and mine._textH ~= height and type(mine.SetTextHeight) == "function" then
        mine._textH, mine._lineH = height, nil
        pcall(mine.SetTextHeight, mine, height)
    end
end

local function copyFontString(mine, theirs, shown, wholeLine, isPlate, hostFrame, now)
    local secretShown = isSecret(shown)
    if not secretShown and not shown then
        if mine._shown ~= false then
            mine._shown = false
            mine:Hide()
        end
        return
    end
    local fullStyle = not mine._styleAt or (now - mine._styleAt) >= STYLE_INTERVAL or mine._anchor ~= theirs
    if fullStyle then
        mine._styleAt = now
        copyFont(mine, theirs, isPlate)
        if wholeLine and not mine._lineH and type(mine.GetLineHeight) == "function" and type(mine.SetFontHeight) == "function" then
            local okH, lh = pcall(mine.GetLineHeight, mine)
            if okH and type(lh) == "number" and not isSecret(lh) and lh > 0 then
                mine._lineH = lh
                pcall(mine.SetFontHeight, mine, lh)
            end
        end
        if type(theirs.GetTextColor) == "function" then
            local okC, r, g, b, a = pcall(theirs.GetTextColor, theirs)
            if okC then
                if isSecret(r) or isSecret(g) or isSecret(b) or isSecret(a) then
                    mine._tcR = nil
                    pcall(mine.SetTextColor, mine, r, g, b, a)
                elseif mine._tcR ~= r or mine._tcG ~= g or mine._tcB ~= b or mine._tcA ~= a then
                    mine._tcR, mine._tcG, mine._tcB, mine._tcA = r, g, b, a
                    pcall(mine.SetTextColor, mine, r, g, b, a)
                end
            end
        end
        if type(theirs.GetVertexColor) == "function" then
            local okC, r, g, b = pcall(theirs.GetVertexColor, theirs)
            if okC and (isSecret(r) or isSecret(g) or isSecret(b) or r ~= mine._vr or g ~= mine._vg or b ~= mine._vb) then
                if isSecret(r) or isSecret(g) or isSecret(b) then
                    mine._vr = nil
                else
                    mine._vr, mine._vg, mine._vb = r, g, b
                end
                pcall(mine.SetVertexColor, mine, r, g, b)
            end
        end
        if type(theirs.GetShadowColor) == "function" then
            local okS, r, g, b, a = pcall(theirs.GetShadowColor, theirs)
            if okS then
                if isSecret(r) or isSecret(g) or isSecret(b) or isSecret(a) then
                    mine._scR = nil
                    pcall(mine.SetShadowColor, mine, r, g, b, a)
                elseif mine._scR ~= r or mine._scG ~= g or mine._scB ~= b or mine._scA ~= a then
                    mine._scR, mine._scG, mine._scB, mine._scA = r, g, b, a
                    pcall(mine.SetShadowColor, mine, r, g, b, a)
                end
            end
        end
        if type(theirs.GetShadowOffset) == "function" then
            local okO, x, y = pcall(theirs.GetShadowOffset, theirs)
            if okO then
                if isSecret(x) or isSecret(y) then
                    mine._soX = nil
                    pcall(mine.SetShadowOffset, mine, x, y)
                elseif mine._soX ~= x or mine._soY ~= y then
                    mine._soX, mine._soY = x, y
                    pcall(mine.SetShadowOffset, mine, x, y)
                end
            end
        end
        local okJH, jh = pcall(theirs.GetJustifyH, theirs)
        if okJH then
            if isSecret(jh) then
                mine._jH = nil
                pcall(mine.SetJustifyH, mine, jh)
            elseif mine._jH ~= jh then
                mine._jH = jh
                pcall(mine.SetJustifyH, mine, jh)
            end
        end
        if type(theirs.GetJustifyV) == "function" then
            local okJV, jv = pcall(theirs.GetJustifyV, theirs)
            if okJV then
                if isSecret(jv) then
                    mine._jV = nil
                    pcall(mine.SetJustifyV, mine, jv)
                elseif mine._jV ~= jv then
                    mine._jV = jv
                    pcall(mine.SetJustifyV, mine, jv)
                end
            end
        end
        if type(theirs.IsSnappingToPixelGrid) == "function" and type(mine.SetSnapToPixelGrid) == "function" then
            local okSn, sn = pcall(theirs.IsSnappingToPixelGrid, theirs)
            if okSn then
                if isSecret(sn) then
                    mine._snap = nil
                    pcall(mine.SetSnapToPixelGrid, mine, sn)
                elseif mine._snap ~= sn then
                    mine._snap = sn
                    pcall(mine.SetSnapToPixelGrid, mine, sn)
                end
            end
        end

        if type(theirs.GetScale) == "function" then
            local okIg, ign = pcall(theirs.IsIgnoringParentScale, theirs)
            local okSc, sc = pcall(theirs.GetScale, theirs)
            if not (okIg and not isSecret(ign) and type(ign) == "boolean") then ign = mine._ignScale or false end
            if not (okSc and type(sc) == "number" and not isSecret(sc) and sc > 0) then sc = mine._scale or 1 end
            if not ign and type(hostFrame) == "table" and type(hostFrame.GetEffectiveScale) == "function"
                and type(theirs.GetParent) == "function" then
                local okTp, tp = pcall(theirs.GetParent, theirs)
                if okTp and type(tp) == "table" and not isSecret(tp) and type(tp.GetEffectiveScale) == "function" then
                    local okTs, ts = pcall(tp.GetEffectiveScale, tp)
                    local okHs, hs = pcall(hostFrame.GetEffectiveScale, hostFrame)
                    if okTs and okHs and not isSecret(ts) and not isSecret(hs)
                        and type(ts) == "number" and type(hs) == "number" and ts > 0 and hs > 0 then
                        local ratio = ts / hs
                        if math.abs(ratio - 1) > 0.0005 then sc = sc * ratio end
                    end
                end
            end
            if mine._ignScale ~= ign or not mine._scale or math.abs(sc - mine._scale) > 0.0005 then
                mine._ignScale, mine._scale = ign, sc
                if type(mine.SetIgnoreParentScale) == "function" then
                    pcall(mine.SetIgnoreParentScale, mine, not ign)
                    pcall(mine.SetScale, mine, sc)
                    pcall(mine.SetIgnoreParentScale, mine, ign)
                else
                    pcall(mine.SetScale, mine, sc)
                end
            end
        end

        if wholeLine then
            if mine._wrap ~= false then
                mine._wrap = false
                pcall(mine.SetWordWrap, mine, false)
            end
            if mine._maxLines ~= 1 and type(mine.SetMaxLines) == "function" then
                mine._maxLines = 1
                pcall(mine.SetMaxLines, mine, 1)
            end
        elseif type(theirs.CanWordWrap) == "function" then
            local okW, ww = pcall(theirs.CanWordWrap, theirs)
            if okW then
                if isSecret(ww) then
                    mine._wrap = nil
                    pcall(mine.SetWordWrap, mine, ww)
                elseif mine._wrap ~= ww then
                    mine._wrap = ww
                    pcall(mine.SetWordWrap, mine, ww)
                end
            end
        end

        local pt = wholeLine and "ENDS" or (okJH and not isSecret(jh) and (jh == "LEFT" or jh == "RIGHT") and jh) or "CENTER"
        if mine._anchor ~= theirs or mine._pt ~= pt then
            mine._anchor, mine._pt = theirs, pt
            mine:ClearAllPoints()
            if pt == "ENDS" then
                mine:SetPoint("LEFT", theirs, "LEFT")
                mine:SetPoint("RIGHT", theirs, "RIGHT")
            else
                mine:SetPoint(pt, theirs, pt)
            end
        end
    end

    syncSourceText(mine, theirs)

    local okA, alpha = pcall(theirs.GetAlpha, theirs)
    if not okA or (not isSecret(alpha) and type(alpha) ~= "number") then alpha = 1 end
    if secretShown then
        local okF = type(mine.SetAlphaFromBoolean) == "function"
            and (pcall(mine.SetAlphaFromBoolean, mine, shown, alpha, 0)
                or pcall(mine.SetAlphaFromBoolean, mine, shown, 1, 0))
        if not okF then
            mine._shown = false
            mine:Hide()
            return
        end
    elseif isSecret(alpha) then
        pcall(mine.SetAlpha, mine, alpha)
    elseif mine._alpha ~= alpha then
        mine._alpha = alpha
        pcall(mine.SetAlpha, mine, alpha)
    end
    if mine._shown ~= true then
        mine._shown = true
        mine:Show()
    end
end

local function makeCopy(frame)
    local fs = frame:CreateFontString(nil, "OVERLAY", nil, 7)
    pcall(fs.SetFont, fs, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 10, "")
    fs:Hide()
    fs._shown = false
    return fs
end

local function canParentTo(target)
    if isSecret(target) or type(target) ~= "table" then return false end
    if type(target.DoesClipChildren) == "function" then
        local okC, clipped = pcall(target.DoesClipChildren, target)
        if okC and not isSecret(clipped) and clipped == true then return false end
    end
    if type(InCombatLockdown) == "function" and InCombatLockdown() == true
        and type(target.IsProtected) == "function" then
        local okP, prot = pcall(target.IsProtected, target)
        if not okP or prot == true then return false end
    end
    return true
end

local function syncFrameParentAndScale(entry)
    local bar = entry.bar
    local frame = entry.frame
    -- Prefer parenting directly to healthBar so EffectiveScale, pixel grid, and visibility match 1:1.
    if entry.parent ~= bar and canParentTo(bar) then
        if pcall(frame.SetParent, frame, bar) then
            entry.parent = bar
            pcall(frame.SetAllPoints, frame, bar)
            if entry.frameScale ~= 1 then
                entry.frameScale = 1
                pcall(frame.SetScale, frame, 1)
            end
            entry.strata, entry.level = nil, nil
            return true
        end
    end
    if entry.parent == bar then
        if entry.frameScale ~= 1 then
            entry.frameScale = 1
            pcall(frame.SetScale, frame, 1)
        end
    elseif type(bar.GetEffectiveScale) == "function" and type(entry.parent.GetEffectiveScale) == "function" then
        local okB, bs = pcall(bar.GetEffectiveScale, bar)
        local okP, ps = pcall(entry.parent.GetEffectiveScale, entry.parent)
        if okB and okP and not isSecret(bs) and not isSecret(ps)
            and type(bs) == "number" and type(ps) == "number" and bs > 0 and ps > 0 then
            local ratio = bs / ps
            if not entry.frameScale or math.abs(ratio - entry.frameScale) > 0.001 then
                entry.frameScale = ratio
                pcall(frame.SetScale, frame, ratio)
            end
        end
    end
    return false
end

local function packRegions(out, ...)
    local n = select("#", ...)
    for i = 1, n do out[i] = select(i, ...) end
    for i = #out, n + 1, -1 do out[i] = nil end
    return out
end

local function fetchRegions(frame)
    return packRegions(regionsScratch, frame:GetRegions())
end

local function fillRegions(frame)
    local ok, res = pcall(fetchRegions, frame)
    return ok and res or nil
end

local seenScratch = {}
local applyTopHold

local function mirrorOne(entry, frame, isPlate, theirs, wholeLine, now, checkLayout)
    if isSecret(theirs) or type(theirs) ~= "table" or seenScratch[theirs] then return end
    if type(theirs.GetText) ~= "function" then return end
    local mine = entry.copies[theirs]
    if not mine and type(theirs.GetObjectType) == "function" then
        local okT, t = pcall(theirs.GetObjectType, theirs)
        if not okT or isSecret(t) or t ~= "FontString" then return end
    end
    seenScratch[theirs] = true
    local above
    if checkLayout or entry._aboveCache[theirs] == nil then
        above = alreadyAboveOverlay(theirs, frame)
        entry._aboveCache[theirs] = above
    else
        above = entry._aboveCache[theirs]
    end
    if above then
        if mirroredEntry[theirs] == entry then mirroredEntry[theirs] = nil end
        if mine and mine._shown ~= false then
            mine._shown = false
            mine:Hide()
        end
        return
    end
    if not mine then
        mine = makeCopy(frame)
        entry.copies[theirs] = mine
    end
    mirroredEntry[theirs] = entry
    hookSourceText(theirs)
    local okS, shown = pcall(theirs.IsVisible or theirs.IsShown, theirs)
    if not okS then
        shown = false
    elseif not isSecret(shown) then
        shown = shown == true
    end
    copyFontString(mine, theirs, shown, wholeLine, isPlate, frame, now)
end

local function syncEntry(entry, forceLayout)
    local now = type(GetTime) == "function" and GetTime() or 0
    if not forceLayout and entry._hiddenAt and (now - entry._hiddenAt) < HIDDEN_RETRY_INTERVAL then
        return
    end
    local bar = entry.bar
    if not isBarVisible(bar) then
        entry._hiddenAt = now
        if entry.shown then
            entry.shown = false
            entry.frame:Hide()
        end
        return
    end
    entry._hiddenAt = nil
    local checkLayout = forceLayout or not entry._layoutAt or (now - entry._layoutAt) >= STYLE_INTERVAL
    if checkLayout then
        entry._layoutAt = now
        if syncFrameParentAndScale(entry) and applyTopHold then
            applyTopHold(entry)
        end
    end
    if not entry.shown then
        entry.shown = true
        entry.frame:Show()
    end

    for k in pairs(seenScratch) do seenScratch[k] = nil end
    local frame = entry.frame
    local isPlate = entry.plate ~= nil

    -- 1. Named Blizzard texts on the bar itself AND its container (Blizzard modern HealthBarsContainer).
    for i = 1, #NAMED_KEYS do
        local key = NAMED_KEYS[i]
        mirrorOne(entry, frame, isPlate, bar[key], false, now, checkLayout)
    end
    if checkLayout or entry._barParent == nil then
        if type(bar.GetParent) == "function" then
            local okP, parent = pcall(bar.GetParent, bar)
            entry._barParent = (okP and not isSecret(parent) and type(parent) == "table" and parent ~= UIParent) and parent or false
        else
            entry._barParent = false
        end
    end
    local parent = entry._barParent
    if parent then
        for i = 1, #NAMED_KEYS do
            mirrorOne(entry, frame, isPlate, parent[NAMED_KEYS[i]], false, now, checkLayout)
        end
    end

    -- 2. Nameplate mob name when drawn inside the health bar (Forever / Retail Modern & Block styles).
    -- Processed before bar:GetRegions() so a plate addon that parents `name` onto healthBar still gets wholeLine=true.
    local plate = entry.plate
    local uf = type(plate) == "table" and not isSecret(plate) and plate.UnitFrame or nil
    local nameFS = type(uf) == "table" and not isSecret(uf) and uf.name or nil
    if type(nameFS) == "table" and type(nameFS.GetText) == "function" then
        local inside = nameInsideBar()
        if inside == nil then inside = regionInsideBar(nameFS, bar) end
        if inside then
            mirrorOne(entry, frame, isPlate, nameFS, true, now, checkLayout)
        else
            if mirroredEntry[nameFS] == entry then mirroredEntry[nameFS] = nil end
            if entry.copies[nameFS] and entry.copies[nameFS]._shown ~= false then
                entry.copies[nameFS]._shown = false
                entry.copies[nameFS]:Hide()
            end
        end
    end

    -- 3. Any other FontStrings directly on the health bar (e.g. HealthBarTextForever, custom UI addons).
    if checkLayout or not entry._extraRegions then
        local extras = entry._extraRegions
        if not extras then extras = {}; entry._extraRegions = extras end
        for i = #extras, 1, -1 do extras[i] = nil end
        if type(bar.GetRegions) == "function" then
            local regs = fillRegions(bar)
            if regs then
                for i = 1, #regs do
                    local r = regs[i]
                    if not isSecret(r) and type(r) == "table" and type(r.GetText) == "function" then
                        extras[#extras + 1] = r
                    end
                end
            end
        end
    end
    local extras = entry._extraRegions
    if extras then
        for i = 1, #extras do
            mirrorOne(entry, frame, isPlate, extras[i], false, now, checkLayout)
        end
    end

    -- Hide any stale copies whose source FontString disappeared from this bar.
    for src, mine in pairs(entry.copies) do
        if not seenScratch[src] then
            if mirroredEntry[src] == entry then mirroredEntry[src] = nil end
            if mine._shown ~= false then
                mine._shown = false
                mine:Hide()
            end
        end
    end
end

local function updateDriver()
    if activeCount > 0 then
        if not driver then
            driver = CreateFrame("Frame")
            driver:SetScript("OnUpdate", function(_, elapsed)
                elapsedAcc = elapsedAcc + elapsed
                if elapsedAcc < SYNC_INTERVAL then return end
                elapsedAcc = 0
                for entry in pairs(activeEntries) do
                    pcall(syncEntry, entry)
                end
            end)
            if BIT.Perf then BIT.Perf.Watch(driver, "OnUpdate", "TextOverlay") end
        end
        driver:Show()
    elseif driver then
        driver:Hide()
    end
end

applyTopHold = function(entry)
    local bestRank, bestStrata, bestLevel = -1, nil, -1
    for _, h in pairs(entry.holds) do
        local s = h.strata
        local r = (type(s) == "string" and STRATA_RANK[s]) or 0
        local l = (type(h.level) == "number") and h.level or 0
        if r > bestRank or (r == bestRank and l > bestLevel) then
            bestRank, bestStrata, bestLevel = r, s, l
        end
    end
    local changed = false
    if bestStrata and entry.strata ~= bestStrata then
        entry.strata = bestStrata
        pcall(entry.frame.SetFrameStrata, entry.frame, bestStrata)
        changed = true
    end
    if bestLevel >= 0 then
        local clamped = math.min(bestLevel, 9999)
        if entry.level ~= clamped then
            entry.level = clamped
            if type(entry.frame.SetUsingParentLevel) == "function" then
                pcall(entry.frame.SetUsingParentLevel, entry.frame, false)
            end
            pcall(entry.frame.SetFrameLevel, entry.frame, clamped)
            changed = true
        end
    end
    return changed
end

function TO.Hold(healthBar, ownerKey, strata, level, plate)
    if isSecret(healthBar) or type(healthBar) ~= "table" or not ownerKey then return end
    local entry = entries[healthBar]
    local plateChanged = false
    if not entry then
        local parent
        if canParentTo(healthBar) then
            parent = healthBar
        elseif type(plate) == "table" and not isSecret(plate) then
            local wh = BIT.Plate and type(BIT.Plate.WidgetHost) == "function" and BIT.Plate.WidgetHost(plate) or plate
            parent = (type(wh) == "table" and not isSecret(wh)) and wh or UIParent
        else
            parent = UIParent
        end
        local ok, frame = pcall(createOverlayFrame, "Frame", nil, parent)
        if not ok or type(frame) ~= "table" then
            if parent ~= UIParent then
                parent = UIParent
                ok, frame = pcall(createOverlayFrame, "Frame", nil, UIParent)
            end
            if not ok or type(frame) ~= "table" then return end
        end
        frame:SetAllPoints(healthBar)
        frame:Hide()
        if BIT.OwnOverlays then BIT.OwnOverlays[frame] = true end
        entry = { bar = healthBar, plate = plate, parent = parent, frame = frame, frameScale = 1, holds = {}, copies = {}, _aboveCache = setmetatable({}, { __mode = "k" }), shown = false, active = false }
        entries[healthBar] = entry
        syncFrameParentAndScale(entry)
    elseif plate and entry.plate ~= plate then
        entry.plate = plate
        plateChanged = true
    end

    local h = entry.holds[ownerKey]
    if not h then
        h = {}
        entry.holds[ownerKey] = h
    end
    h.strata = (not isSecret(strata) and type(strata) == "string") and strata or nil
    h.level = (not isSecret(level) and type(level) == "number") and level or nil

    local wasActive = activeEntries[entry] == true
    if not wasActive then
        entry.active = true
        activeEntries[entry] = true
        activeCount = activeCount + 1
        updateDriver()
    end
    local layerChanged = applyTopHold(entry)
    if not wasActive or layerChanged or plateChanged then
        pcall(syncEntry, entry, true)
    end
end

function TO.Release(healthBar, ownerKey)
    if isSecret(healthBar) or type(healthBar) ~= "table" or not ownerKey then return end
    local entry = entries[healthBar]
    if not entry or not entry.holds[ownerKey] then return end
    entry.holds[ownerKey] = nil
    if next(entry.holds) ~= nil then
        applyTopHold(entry)
        return
    end
    entry.active = false
    if activeEntries[entry] then
        activeEntries[entry] = nil
        activeCount = math.max(0, activeCount - 1)
        updateDriver()
    end
    if entry.shown then
        entry.shown = false
        pcall(entry.frame.Hide, entry.frame)
    end
end
