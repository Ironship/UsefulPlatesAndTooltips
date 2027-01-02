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

local function readField(tbl, key)
    return tbl[key]
end

local function safeField(tbl, key)
    if isSecret(tbl) or type(tbl) ~= "table" then return nil end
    local ok, v = pcall(readField, tbl, key)
    if ok and not isSecret(v) then return v end
    return nil
end

local function plainNumber(obj, method, arg)
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj, arg)
    if ok and not isSecret(v) and type(v) == "number" and v == v then return v end
    return nil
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
    if mine._pt ~= "ENDS" and mine._pt ~= "BOX" and not mine._cloneW and type(theirs.IsTruncated) == "function" then
        local okTr, tr = pcall(theirs.IsTruncated, theirs)
        if okTr and not isSecret(tr) and tr == true then
            mine._pt = "BOX"
            mine._styleAt = nil
            mine:ClearAllPoints()
            if type(mine.SetWidth) == "function" then pcall(mine.SetWidth, mine, 0) end
            pcall(mine.SetPoint, mine, "TOPLEFT", theirs, "TOPLEFT")
            pcall(mine.SetPoint, mine, "BOTTOMRIGHT", theirs, "BOTTOMRIGHT")
        end
    elseif mine._pt == "BOX" and not mine._blizzPlate and type(theirs.IsTruncated) == "function" then
        local okTr, tr = pcall(theirs.IsTruncated, theirs)
        if okTr and not isSecret(tr) and tr == false then
            mine._pt = nil
            mine._styleAt = nil
        end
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

local function effectiveScaleOf(obj)
    if isSecret(obj) or type(obj) ~= "table" then return 1 end
    if type(obj.GetEffectiveScale) == "function" then
        local ok, es = pcall(obj.GetEffectiveScale, obj)
        if ok and type(es) == "number" and not isSecret(es) and es > 0 then return es end
    end
    local sc = 1
    if type(obj.GetScale) == "function" then
        local okS, s = pcall(obj.GetScale, obj)
        if okS and type(s) == "number" and not isSecret(s) and s > 0 then sc = s end
    end
    if type(obj.GetParent) == "function" then
        local okP, p = pcall(obj.GetParent, obj)
        if okP and type(p) == "table" and not isSecret(p) and type(p.GetEffectiveScale) == "function" then
            local okE, pe = pcall(p.GetEffectiveScale, p)
            if okE and type(pe) == "number" and not isSecret(pe) and pe > 0 then return sc * pe end
        end
    end
    return sc
end

local function scaledRect(obj)
    if isSecret(obj) or type(obj) ~= "table" or type(obj.GetRect) ~= "function" then return nil end
    local ok, l, b, w, h = pcall(obj.GetRect, obj)
    if not ok or type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number"
        or isSecret(l) or isSecret(b) or isSecret(w) or isSecret(h) or w <= 0 or h <= 0 then
        return nil
    end
    local s = effectiveScaleOf(obj)
    return l * s, b * s, (l + w) * s, (b + h) * s
end

local function regionInsideBar(region, bar)
    if type(region.GetCenter) ~= "function" then return false end
    local ok1, x, y = pcall(region.GetCenter, region)
    if not ok1 or type(x) ~= "number" or type(y) ~= "number" or isSecret(x) or isSecret(y) then return false end
    local bl, bb, br, bt = scaledRect(bar)
    if not bl then return false end
    local rs = effectiveScaleOf(region)
    x, y = x * rs, y * rs
    return x >= bl and x <= br and y >= bb and y <= bt
end

-- Returns true/false when geometry is readable, or nil when coordinates are secret/unavailable.
local function regionOverlapsBar(region, bar)
    local rl, rb, rr, rt = scaledRect(region)
    local bl, bb, br, bt = scaledRect(bar)
    if not rl or not bl then
        if type(region.GetCenter) ~= "function" then return nil end
        local ok1, x, y = pcall(region.GetCenter, region)
        if not ok1 or type(x) ~= "number" or type(y) ~= "number" or isSecret(x) or isSecret(y) or not bl then
            return nil
        end
        local rs = effectiveScaleOf(region)
        x, y = x * rs, y * rs
        return x >= bl and x <= br and y >= bb and y <= bt
    end
    local padX = math.min(1, (br - bl) * 0.2)
    local padY = math.min(1, (bt - bb) * 0.2)
    return rl < br - padX and rr > bl + padX and rb < bt - padY and rt > bb + padY
end

-- Pure anchor-point fallback when GetRect() is unavailable/secret (e.g. Plater unitName anchored above healthBar).
local function anchorOutsideBar(region, bar)
    if type(region.GetNumPoints) ~= "function" or type(region.GetPoint) ~= "function" then return false end
    local okN, n = pcall(region.GetNumPoints, region)
    if not okN or isSecret(n) or n ~= 1 then return false end
    local okP, pt, relTo, relPt = pcall(region.GetPoint, region, 1)
    if not okP or isSecret(pt) or isSecret(relTo) or isSecret(relPt) or relTo ~= bar then return false end
    if type(pt) ~= "string" or type(relPt) ~= "string" then return false end
    if pt:find("BOTTOM", 1, true) and relPt:find("TOP", 1, true) then return true end
    if pt:find("TOP", 1, true) and relPt:find("BOTTOM", 1, true) then return true end
    if pt == "LEFT" and relPt == "RIGHT" then return true end
    if pt == "RIGHT" and relPt == "LEFT" then return true end
    return false
end

local function isBlizzPlateBar(plate, bar)
    if isSecret(plate) or type(plate) ~= "table" or isSecret(bar) or type(bar) ~= "table" then return false end
    local uf = safeField(plate, "UnitFrame")
    if type(uf) ~= "table" then return false end
    if safeField(uf, "healthBar") == bar or safeField(uf, "HealthBar") == bar then return true end
    local hc = safeField(uf, "HealthBarsContainer")
    return type(hc) == "table" and (safeField(hc, "healthBar") == bar or safeField(hc, "HealthBar") == bar)
end

local function isBoundedFontString(theirs)
    if type(theirs.GetNumPoints) == "function" then
        local okN, n = pcall(theirs.GetNumPoints, theirs)
        if okN and not isSecret(n) and type(n) == "number" and n >= 2 then return true end
    end
    if type(theirs.IsTruncated) == "function" then
        local okTr, tr = pcall(theirs.IsTruncated, theirs)
        if okTr and not isSecret(tr) and tr == true then return true end
    end
    if type(theirs.GetNumLines) == "function" then
        local okL, lines = pcall(theirs.GetNumLines, theirs)
        if okL and not isSecret(lines) and type(lines) == "number" and lines > 1 then return true end
    end
    if type(theirs.GetWidth) == "function" and type(theirs.GetUnboundedStringWidth) == "function" then
        local okW, w = pcall(theirs.GetWidth, theirs)
        local okUW, uw = pcall(theirs.GetUnboundedStringWidth, theirs)
        if okW and okUW and not isSecret(w) and not isSecret(uw)
            and type(w) == "number" and type(uw) == "number" and w > 0 and uw > w + 0.5 then
            return true
        end
    end
    return false
end

-- Outermost ancestor (including `frame` itself) that flattens render layers (e.g. Platynator's
-- nameplate display frame, which calls SetFlattensRenderLayers(true) and composites all children
-- inside its own strata/level). Parenting TextOverlay inside such a subtree traps it underneath
-- overlays parented to the outer nameplate host.
local function isFlatteningFrame(f)
    if isSecret(f) or type(f) ~= "table" then return false end
    local fn = f.DoesFlattenRenderLayers or f.GetFlattensRenderLayers
    if type(fn) == "function" then
        local ok, flat = pcall(fn, f)
        if ok and not isSecret(flat) and flat == true then return true end
    end
    return type(safeField(f, "widgets")) == "table"
end

local function flattenedRoot(frame)
    local cur, root = frame, nil
    for _ = 1, 6 do
        if isSecret(cur) or type(cur) ~= "table" or cur == UIParent or cur == WorldFrame then break end
        if isFlatteningFrame(cur) then root = cur end
        if type(cur.GetParent) ~= "function" then break end
        local okP, p = pcall(cur.GetParent, cur)
        if not okP or isSecret(p) or type(p) ~= "table" or p == cur then break end
        cur = p
    end
    return root
end

local function isAncestorOf(anc, frame)
    if not anc or not frame then return false end
    local cur = frame
    for _ = 1, 8 do
        if cur == anc then return true end
        if isSecret(cur) or type(cur) ~= "table" or type(cur.GetParent) ~= "function" then break end
        local okP, p = pcall(cur.GetParent, cur)
        if not okP or isSecret(p) or type(p) ~= "table" or p == cur then break end
        cur = p
    end
    return false
end

local function platynatorDisplayFor(bar)
    local cur = bar
    for _ = 1, 4 do
        if isSecret(cur) or type(cur) ~= "table" or cur == UIParent or cur == WorldFrame then break end
        if type(safeField(cur, "widgets")) == "table" then return cur end
        if type(cur.GetParent) ~= "function" then break end
        local okP, p = pcall(cur.GetParent, cur)
        if not okP or isSecret(p) or type(p) ~= "table" or p == cur then break end
        cur = p
    end
    return nil
end

-- Fallback overlap check for Platynator text widgets when GetRect() returns secret numbers in combat.
local function platyAnchorInsideBar(widget, bar)
    local details = safeField(widget, "details")
    if type(details) ~= "table" then return false end
    local anchor = safeField(details, "anchor")
    if type(anchor) ~= "table" then return false end
    local n = #anchor
    if n == 0 then return true end
    local pt, ax, ay
    if n == 1 then
        pt, ax, ay = anchor[1], 0, 0
    elseif n == 2 then
        pt, ax, ay = "CENTER", anchor[1], anchor[2]
    else
        pt, ax, ay = anchor[1], anchor[2], anchor[3]
    end
    if type(ax) ~= "number" or type(ay) ~= "number" or isSecret(ax) or isSecret(ay) then return false end
    if type(pt) == "string" and (pt:find("TOP", 1, true) or pt:find("BOTTOM", 1, true)) then
        return false
    end
    local halfW, halfH = 68, 8
    local okP, bp = pcall(bar.GetParent, bar)
    if okP and type(bp) == "table" and not isSecret(bp) then
        local rw = safeField(bp, "rawWidth")
        local rh = safeField(bp, "rawHeight")
        local bdet = safeField(bp, "details")
        local bsc = type(bdet) == "table" and safeField(bdet, "scale") or nil
        local sc = (type(bsc) == "number" and bsc > 0) and bsc or 1
        if type(rw) == "number" and rw > 0 then halfW = rw * 0.5 * sc + 4 end
        if type(rh) == "number" and rh > 0 then halfH = rh * 0.5 * sc + 1 end
    end
    return math.abs(ax) <= halfW and math.abs(ay) <= halfH
end

-- True when the source FontString's effective compositing frame is already drawn strictly above
-- our TextOverlay frame (so mirroring it would draw a duplicate underneath or redundantly).
-- When the source lives inside a flattened render subtree (e.g. Platynator's display) that does
-- not contain `overlayFrame`, compare the flattened root's strata/level rather than the child's
-- internal level (which is composited flat inside that root).
local function alreadyAboveOverlay(theirs, overlayFrame)
    if type(theirs.GetParent) ~= "function" then return false end
    local okP, parent = pcall(theirs.GetParent, theirs)
    if not okP or isSecret(parent) or type(parent) ~= "table" then return false end
    if BIT.OwnOverlays and BIT.OwnOverlays[parent] then return true end
    local flat = flattenedRoot(parent)
    local comp = (flat and not isAncestorOf(flat, overlayFrame)) and flat or parent
    local okS1, sTheirs = pcall(comp.GetFrameStrata, comp)
    local okS2, sOurs = pcall(overlayFrame.GetFrameStrata, overlayFrame)
    if okS1 and okS2 and not isSecret(sTheirs) and not isSecret(sOurs)
        and type(sTheirs) == "string" and type(sOurs) == "string" then
        local rT, rO = STRATA_RANK[sTheirs] or 0, STRATA_RANK[sOurs] or 0
        if rT > rO then return true end
        if rT < rO then return false end
    end
    local okL1, lTheirs = pcall(comp.GetFrameLevel, comp)
    local okL2, lOurs = pcall(overlayFrame.GetFrameLevel, overlayFrame)
    if okL1 and okL2 and not isSecret(lTheirs) and not isSecret(lOurs)
        and type(lTheirs) == "number" and type(lOurs) == "number" then
        return lTheirs > lOurs
    end
    return false
end

-- The explicit width/height a single-anchored FontString was given (SetWidth / SetHeight), or nil. Giving the copy the
-- same box, anchor and wrap mode makes the client lay both out identically even while the text itself is secret (a
-- Platynator name wraps or truncates at details.maxWidth); guessing from the rendered rect could break the line elsewhere.
local function explicitBox(theirs)
    if plainNumber(theirs, "GetNumPoints") ~= 1 then return nil end
    local w = plainNumber(theirs, "GetWidth", true) -- ignoreRect: the size that was set, not the resolved one
    if not w or w <= 0 then return nil end
    -- A width equal to the text's own is an automatic one: pinning it would cut the next, longer text.
    local own = plainNumber(theirs, "GetUnboundedStringWidth") or plainNumber(theirs, "GetStringWidth")
    if own and math.abs(own - w) <= 0.5 then return nil end
    return w
end

-- False when the copy measurably renders at another size or breaks its lines differently than the source: drawn on top
-- of it, such a copy reads as doubled text. Unreadable (secret) sizes cannot be judged and count as a match.
local function copyMatches(mine, theirs)
    local ms, ts = effectiveScaleOf(mine), effectiveScaleOf(theirs)
    local function same(method)
        local a, b = plainNumber(mine, method), plainNumber(theirs, method)
        if not a or not b or b <= 0 then return true end
        a, b = a * ms, b * ts
        return math.abs(a - b) <= math.max(1.5, b * 0.05)
    end
    return same("GetUnboundedStringWidth") and same("GetStringHeight")
end

local function detectSmoothScaling(theirs)
    if type(theirs.IsSmoothScaling) == "function" then
        local ok, s = pcall(theirs.IsSmoothScaling, theirs)
        if ok and not isSecret(s) and type(s) == "boolean" then return s end
    elseif type(theirs.GetSmoothScaling) == "function" then
        local ok, s = pcall(theirs.GetSmoothScaling, theirs)
        if ok and not isSecret(s) and type(s) == "boolean" then return s end
    end
    if type(theirs.GetFont) == "function" then
        local okF, _, _, fl = pcall(theirs.GetFont, theirs)
        if okF and not isSecret(fl) and type(fl) == "string" and fl:upper():find("SLUG", 1, true) then
            return true
        end
    end
    if type(theirs.GetFontObject) == "function" then
        local okO, obj = pcall(theirs.GetFontObject, theirs)
        if okO and type(obj) == "table" and type(obj.GetFont) == "function" then
            local okOF, _, _, ofl = pcall(obj.GetFont, obj)
            if okOF and not isSecret(ofl) and type(ofl) == "string" and ofl:upper():find("SLUG", 1, true) then
                return true
            end
        end
    end
    return false
end

local function copyFont(mine, theirs, blizzPlateHeight)
    local okObj, obj = pcall(theirs.GetFontObject, theirs)
    local height = blizzPlateHeight and plateTextHeight() or nil
    if okObj and type(obj) == "table" then
        local overridden = false
        if type(theirs.GetFont) == "function" and type(obj.GetFont) == "function" then
            local okT, tp, ts, tf = pcall(theirs.GetFont, theirs)
            local okO, op, os, of = pcall(obj.GetFont, obj)
            if okT and okO and not isSecret(tp) and not isSecret(ts) and not isSecret(op) and not isSecret(os)
                and not isSecret(tf) and not isSecret(of)
                and (type(tp) == "string" or type(tp) == "number") and type(ts) == "number"
                and (tp ~= op or math.abs(ts - (os or 0)) > 0.01 or (tf or "") ~= (of or "")) then
                overridden = true
                -- Another addon gave this text its own size: Blizzard's nameplate text height does not apply to it.
                if height and math.abs(ts - height) > 0.5 then height = nil end
                local fl = type(tf) == "string" and tf or ""
                if mine._fontObj ~= nil or mine._fontPath ~= tp or mine._fontSize ~= ts or mine._fontFlags ~= fl then
                    mine._fontObj, mine._fontPath, mine._fontSize, mine._fontFlags = nil, tp, ts, fl
                    mine._textH, mine._lineH, mine._smooth = nil, nil, nil
                    pcall(mine.SetFont, mine, tp, ts, fl)
                end
            end
        end
        if not overridden and mine._fontObj ~= obj then
            mine._fontObj, mine._fontPath, mine._fontSize, mine._fontFlags = obj, nil, nil, nil
            mine._textH, mine._lineH, mine._smooth = nil, nil, nil
            mine._tcR, mine._scR, mine._soX, mine._jH, mine._jV, mine._spacing = nil, nil, nil, nil, nil, nil
            pcall(mine.SetFontObject, mine, obj)
        end
    elseif type(theirs.GetFont) == "function" then
        local okF, path, size, flags = pcall(theirs.GetFont, theirs)
        if okF and (type(path) == "string" or type(path) == "number") and type(size) == "number"
            and not isSecret(path) and not isSecret(size) then
            local fl = (not isSecret(flags) and type(flags) == "string") and flags or ""
            if mine._fontObj ~= nil or mine._fontPath ~= path or mine._fontSize ~= size or mine._fontFlags ~= fl then
                mine._fontObj, mine._fontPath, mine._fontSize, mine._fontFlags = nil, path, size, fl
                mine._textH, mine._lineH, mine._smooth = nil, nil, nil
                pcall(mine.SetFont, mine, path, size, fl)
            end
        end
    end
    if type(mine.SetSmoothScaling) == "function" then
        local wantSmooth = detectSmoothScaling(theirs)
        if mine._smooth ~= wantSmooth then
            mine._smooth = wantSmooth
            pcall(mine.SetSmoothScaling, mine, wantSmooth)
        end
    end
    local textScale = plainNumber(theirs, "GetTextScale")
    if textScale and textScale > 0 and mine._textScale ~= textScale and type(mine.SetTextScale) == "function" then
        mine._textScale = textScale
        pcall(mine.SetTextScale, mine, textScale)
    end
    if height and mine._textH ~= height and type(mine.SetTextHeight) == "function" then
        mine._textH, mine._lineH = height, nil
        pcall(mine.SetTextHeight, mine, height)
    end
end

local function copyFontString(mine, theirs, shown, wholeLine, blizzPlateHeight, hostFrame, now)
    local secretShown = isSecret(shown)
    if not secretShown and not shown then
        if mine._shown ~= false then
            mine._shown = false
            mine:Hide()
        end
        return
    end
    if not secretShown and type(theirs.GetEffectiveAlpha) == "function" then
        local okEA, ea = pcall(theirs.GetEffectiveAlpha, theirs)
        if okEA and not isSecret(ea) and type(ea) == "number" and ea < 0.01 then
            if mine._shown ~= false then
                mine._shown = false
                mine:Hide()
            end
            return
        end
    end
    local fullStyle = not mine._styleAt or (now - mine._styleAt) >= STYLE_INTERVAL or mine._anchor ~= theirs
    if fullStyle then
        mine._styleAt = now
        copyFont(mine, theirs, blizzPlateHeight)
        if blizzPlateHeight and wholeLine and mine._textH and not mine._lineH and type(mine.GetLineHeight) == "function" and type(mine.SetFontHeight) == "function" then
            local okH, lh = pcall(mine.GetLineHeight, mine)
            if okH and type(lh) == "number" and not isSecret(lh) and lh > 0 then
                mine._lineH = lh
                pcall(mine.SetFontHeight, mine, lh)
            end
        end
        local gotTextColor = false
        if type(theirs.GetTextColor) == "function" then
            local okC, r, g, b, a = pcall(theirs.GetTextColor, theirs)
            if okC then
                gotTextColor = true
                if isSecret(r) or isSecret(g) or isSecret(b) or isSecret(a) then
                    mine._tcR = nil
                    pcall(mine.SetTextColor, mine, r, g, b, a)
                elseif mine._tcR ~= r or mine._tcG ~= g or mine._tcB ~= b or mine._tcA ~= a then
                    mine._tcR, mine._tcG, mine._tcB, mine._tcA = r, g, b, a
                    pcall(mine.SetTextColor, mine, r, g, b, a)
                end
            end
        end
        if not gotTextColor and type(theirs.GetVertexColor) == "function" then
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
        local okJV, jv = false, nil
        if type(theirs.GetJustifyV) == "function" then
            okJV, jv = pcall(theirs.GetJustifyV, theirs)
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
        if type(theirs.GetSpacing) == "function" and type(mine.SetSpacing) == "function" then
            local okSp, sp = pcall(theirs.GetSpacing, theirs)
            if okSp and not isSecret(sp) and type(sp) == "number" and mine._spacing ~= sp then
                mine._spacing = sp
                pcall(mine.SetSpacing, mine, sp)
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

        mine._blizzPlate = blizzPlateHeight
        local cloneW = not (blizzPlateHeight and wholeLine) and explicitBox(theirs) or nil
        local isTrunc
        if type(theirs.IsTruncated) == "function" then
            local okTr, tr = pcall(theirs.IsTruncated, theirs)
            if okTr and not isSecret(tr) and type(tr) == "boolean" then isTrunc = tr end
        end
        if type(theirs.CanNonSpaceWrap) == "function" and type(mine.SetNonSpaceWrap) == "function" then
            local okNSW, nsw = pcall(theirs.CanNonSpaceWrap, theirs)
            if okNSW and not isSecret(nsw) and type(nsw) == "boolean" and mine._nsw ~= nsw then
                mine._nsw = nsw
                pcall(mine.SetNonSpaceWrap, mine, nsw)
            end
        end

        if wholeLine and not cloneW then
            if mine._wrap ~= false then
                mine._wrap = false
                pcall(mine.SetWordWrap, mine, false)
            end
            local wantMax = (blizzPlateHeight or isTrunc == true) and 1 or 0
            if mine._maxLines ~= wantMax and type(mine.SetMaxLines) == "function" then
                mine._maxLines = wantMax
                pcall(mine.SetMaxLines, mine, wantMax)
            end
        else
            if type(theirs.CanWordWrap) == "function" then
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
            if type(theirs.GetMaxLines) == "function" and type(mine.SetMaxLines) == "function" then
                local okM, ml = pcall(theirs.GetMaxLines, theirs)
                if okM and not isSecret(ml) and type(ml) == "number" and mine._maxLines ~= ml then
                    mine._maxLines = ml
                    pcall(mine.SetMaxLines, mine, ml)
                end
            end
        end

        local pt
        if blizzPlateHeight and wholeLine then
            pt = "ENDS"
        elseif not cloneW and isTrunc ~= false and (wholeLine or isBoundedFontString(theirs)) then
            pt = "BOX"
        else
            local vPart = (okJV and not isSecret(jv) and (jv == "TOP" or jv == "BOTTOM")) and jv or ""
            local hPart = (okJH and not isSecret(jh) and (jh == "LEFT" or jh == "RIGHT")) and jh or ""
            pt = (vPart .. hPart)
            if pt == "" then pt = "CENTER" end
        end
        if mine._anchor ~= theirs or mine._pt ~= pt or mine._cloneW ~= cloneW then
            mine._anchor, mine._pt, mine._cloneW = theirs, pt, cloneW
            mine:ClearAllPoints()
            if pt == "ENDS" then
                pcall(mine.SetPoint, mine, "LEFT", theirs, "LEFT")
                pcall(mine.SetPoint, mine, "RIGHT", theirs, "RIGHT")
            elseif pt == "BOX" then
                if type(mine.SetWidth) == "function" then pcall(mine.SetWidth, mine, 0) end
                pcall(mine.SetPoint, mine, "TOPLEFT", theirs, "TOPLEFT")
                pcall(mine.SetPoint, mine, "BOTTOMRIGHT", theirs, "BOTTOMRIGHT")
            else
                if type(mine.SetWidth) == "function" then pcall(mine.SetWidth, mine, cloneW or 0) end
                pcall(mine.SetPoint, mine, pt, theirs, pt)
            end
        end
    end

    syncSourceText(mine, theirs)
    -- Blizzard's own texts (_textH) are left out: they are scaled by SetTextHeight, which the measured sizes may not show.
    if fullStyle then mine._mismatch = not mine._textH and not copyMatches(mine, theirs) end
    if mine._mismatch then -- the source stays readable under the overlay; a second text beside it would not be
        if mine._shown ~= false then
            mine._shown = false
            mine:Hide()
        end
        return
    end

    local okA, alpha = pcall(theirs.GetAlpha, theirs)
    if not okA or (not isSecret(alpha) and type(alpha) ~= "number") then alpha = 1 end
    if secretShown then
        mine._alpha = nil
        local okF = type(mine.SetAlphaFromBoolean) == "function"
            and (pcall(mine.SetAlphaFromBoolean, mine, shown, alpha, 0)
                or pcall(mine.SetAlphaFromBoolean, mine, shown, 1, 0))
        if not okF then
            mine._shown = false
            mine:Hide()
            return
        end
    elseif isSecret(alpha) then
        mine._alpha = nil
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
    local tmpl = type(GameFontHighlightSmall) == "table" and "GameFontHighlightSmall" or nil
    local fs = frame:CreateFontString(nil, "OVERLAY", tmpl)
    if type(fs.SetDrawLayer) == "function" then pcall(fs.SetDrawLayer, fs, "OVERLAY", 7) end
    if not tmpl then pcall(fs.SetFont, fs, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 10, "") end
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
    if flattenedRoot(target) ~= nil then return false end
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
    local flatRoot = flattenedRoot(bar)
    entry._flatRoot = flatRoot
    -- Prefer parenting directly to healthBar so EffectiveScale, pixel grid, and visibility match 1:1
    -- (skipping bars inside flattened render layers like Platynator, where parenting traps us beneath overlays).
    if entry.parent ~= bar and canParentTo(bar) then
        if pcall(frame.SetParent, frame, bar) then
            entry.parent = bar
            pcall(frame.SetAllPoints, frame, bar)
            if entry.frameScale ~= 1 then
                entry.frameScale = 1
                pcall(frame.SetScale, frame, 1)
            end
            if entry.frameAlpha ~= 1 then
                entry.frameAlpha = 1
                pcall(frame.SetAlpha, frame, 1)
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
        if entry.frameAlpha ~= 1 then
            entry.frameAlpha = 1
            pcall(frame.SetAlpha, frame, 1)
        end
    else
        -- On flattened displays (Platynator), bar.statusBar may carry a small nine-slice scaleModifier while
        -- sibling text widgets inherit the display's scale; matching flatRoot keeps mirrored text scale 1:1.
        local scaleRef = flatRoot or bar
        local bs = effectiveScaleOf(scaleRef)
        local ps = effectiveScaleOf(entry.parent)
        if bs > 0 and ps > 0 then
            local ratio = bs / ps
            if not entry.frameScale or math.abs(ratio - entry.frameScale) > 0.001 then
                entry.frameScale = ratio
                pcall(frame.SetScale, frame, ratio)
            end
        end
        if flatRoot and type(flatRoot.GetAlpha) == "function" then
            local okA, a = pcall(flatRoot.GetAlpha, flatRoot)
            if okA then
                if isSecret(a) then
                    entry.frameAlpha = nil
                    pcall(frame.SetAlpha, frame, a)
                elseif type(a) == "number" and entry.frameAlpha ~= a then
                    entry.frameAlpha = a
                    pcall(frame.SetAlpha, frame, a)
                end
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

local function mirrorOne(entry, frame, blizzPlateHeight, theirs, wholeLine, now, checkLayout)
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
    copyFontString(mine, theirs, shown, wholeLine, blizzPlateHeight, frame, now)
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
    elseif entry.parent ~= bar then
        local prevScale = entry.frameScale
        if syncFrameParentAndScale(entry) and applyTopHold then
            applyTopHold(entry)
        end
        if entry.frameScale ~= prevScale then checkLayout = true end
    end
    if not entry.shown then
        entry.shown = true
        entry.frame:Show()
    end

    for k in pairs(seenScratch) do seenScratch[k] = nil end
    local frame = entry.frame
    local plate = entry.plate
    local isPlate = plate ~= nil
    if checkLayout or entry._platyDisplay == nil then
        entry._platyDisplay = isPlate and (platynatorDisplayFor(bar) or false) or false
    end
    if checkLayout or entry._isBlizzPlate == nil then
        entry._isBlizzPlate = isPlate and isBlizzPlateBar(plate, bar) or false
    end
    local platyDisplay = entry._platyDisplay or nil
    local isBlizzPlate = entry._isBlizzPlate == true
    local blizzPlateHeight = isBlizzPlate

    -- 1. Named Blizzard texts on the bar itself AND its container (Blizzard modern HealthBarsContainer).
    -- Third-party nameplates (Plater, ElvUI, HydraUI, ...) flow through step 3's overlap filter instead,
    -- so a named FontString like Health.Text positioned outside the bar is never mirrored.
    if not isPlate or isBlizzPlate then
        for i = 1, #NAMED_KEYS do
            local key = NAMED_KEYS[i]
            mirrorOne(entry, frame, blizzPlateHeight, bar[key], false, now, checkLayout)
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
                mirrorOne(entry, frame, blizzPlateHeight, parent[NAMED_KEYS[i]], false, now, checkLayout)
            end
        end
    end

    -- 2. Blizzard native nameplate mob name when drawn inside the health bar (Modern & Block styles).
    -- Strictly gated to Blizzard's own plate healthBar so third-party addons (Plater, ElvUI, Kui, ...)
    -- never have Blizzard's hidden/alpha-0 UnitFrame.name resurrected on top of their bars.
    if isBlizzPlate then
        local uf = type(plate) == "table" and not isSecret(plate) and plate.UnitFrame or nil
        local nameFS = type(uf) == "table" and not isSecret(uf) and uf.name or nil
        if type(nameFS) == "table" and type(nameFS.GetText) == "function" then
            local inside = nameInsideBar()
            if inside == nil then inside = regionInsideBar(nameFS, bar) end
            if inside then
                mirrorOne(entry, frame, blizzPlateHeight, nameFS, true, now, checkLayout)
            else
                if mirroredEntry[nameFS] == entry then mirroredEntry[nameFS] = nil end
                if entry.copies[nameFS] and entry.copies[nameFS]._shown ~= false then
                    entry.copies[nameFS]._shown = false
                    entry.copies[nameFS]:Hide()
                end
            end
        end
    end

    -- 2b. Platynator sibling text widgets overlapping the health bar (e.g. creatureName, health %, absorb).
    -- Platynator draws text widgets inside its flattened display.widgets rather than on statusBar itself.
    if platyDisplay then
        local widgets = safeField(platyDisplay, "widgets")
        if type(widgets) == "table" then
            local widgetsChanged = entry._platyWidgets ~= widgets
            if widgetsChanged then
                entry._platyWidgets = widgets
                checkLayout = true
            end
            local insideCache = entry._platyInside
            if not insideCache then
                insideCache = setmetatable({}, { __mode = "k" })
                entry._platyInside = insideCache
            end
            for i = 1, #widgets do
                local w = widgets[i]
                if type(w) == "table" and not isSecret(w) and w.kind == "texts" then
                    local fs = w.text
                    if type(fs) == "table" and not isSecret(fs) and type(fs.GetText) == "function" then
                        local wHidden = false
                        if type(w.IsShown) == "function" then
                            local okSh, sh = pcall(w.IsShown, w)
                            if okSh and not isSecret(sh) and sh == false then wHidden = true end
                        end
                        if not wHidden then
                            local inside = insideCache[fs]
                            if checkLayout or inside == nil then
                                local ov = regionOverlapsBar(fs, bar)
                                if ov ~= nil then
                                    inside = ov
                                elseif inside == nil then
                                    inside = platyAnchorInsideBar(w, bar)
                                end
                                insideCache[fs] = inside
                            end
                            if inside then
                                local det = type(w.details) == "table" and not isSecret(w.details) and w.details or nil
                                local trunc = det ~= nil and det.truncate == true
                                    and type(det.maxWidth) == "number" and not isSecret(det.maxWidth) and det.maxWidth > 0
                                mirrorOne(entry, frame, false, fs, trunc, now, checkLayout)
                            end
                        end
                    end
                end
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
        local insideCache
        if isPlate then
            insideCache = entry._extraInside
            if not insideCache then
                insideCache = setmetatable({}, { __mode = "k" })
                entry._extraInside = insideCache
            end
        end
        for i = 1, #extras do
            local r = extras[i]
            local mirror = true
            if isPlate then
                local inside = insideCache[r]
                if checkLayout or inside == nil then
                    local ov = regionOverlapsBar(r, bar)
                    if ov ~= nil then
                        inside = ov
                    else
                        inside = not anchorOutsideBar(r, bar)
                    end
                    insideCache[r] = inside
                end
                mirror = inside == true
            end
            if mirror then
                -- Not one of Blizzard's own texts (those went through steps 1 and 2): an addon such as Forever Nameplates
                -- Plus put it here with a font of its own, so Blizzard's nameplate text height must not be forced on it.
                mirrorOne(entry, frame, false, r, false, now, checkLayout)
            end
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
            if type(wh) == "table" and not isSecret(wh) and flattenedRoot(wh) == nil then
                parent = wh
            else
                parent = UIParent
            end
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
        entry = { bar = healthBar, plate = plate, parent = parent, frame = frame, frameScale = 1, holds = {}, copies = setmetatable({}, { __mode = "k" }), _aboveCache = setmetatable({}, { __mode = "k" }), shown = false, active = false }
        entries[healthBar] = entry
        syncFrameParentAndScale(entry)
    elseif plate and entry.plate ~= plate then
        entry.plate = plate
        entry._platyDisplay = nil
        entry._isBlizzPlate = nil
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
