-- UsefulPlatesAndTooltips module IceHUD: draws DoesItDiePlus predictions on IceHUD health bars.
--
-- Segment/skull layout and masking approach adapted from timebomb0's IceHUD-DoesItDiePlus-Bridge
-- (https://github.com/timebomb0/IceHUD-DoesItDiePlus-Bridge), MIT License:
--   Copyright (c) 2026 timebomb0
--   Permission is hereby granted, free of charge, to any person obtaining a copy of this software
--   and associated documentation files (the "Software"), to deal in the Software without restriction,
--   including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense,
--   and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so,
--   subject to the following conditions: The above copyright notice and this permission notice shall be
--   included in all copies or substantial portions of the Software.
--   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT
--   NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
-- Adapted into DoesItDiePlus's module, settings and API systems. GPL-3.0-or-later for the adaptations.
--
-- Why IceHUD needs its own layout instead of only Plate.RegisterUnitFrameSource: IceHUD's bars on Forever
-- are VERTICAL StatusBars (bottom-to-top fill; rotateBar rotates them), whereas DoTInfo's own unit-frame
-- damage markers run horizontally. Here heal segments grow UP from the health fill's top edge and damage
-- segments (DoT, cast) grow DOWN over the fill, each clipped by masks to its own StatusBar value and to the
-- bar's bounds, so IceHUD's own bar texture is tinted where it sits and secrets only ever reach widgets.

local _, BIT = ...
local M = BIT.Module("IceHUD")

local WHITE = "Interface\\Buttons\\WHITE8X8"
local SKULL_TEXTURE = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local isSecret = BIT.IsSecret or function() return false end
local ask = BIT.SafeCall or function(fn, ...) if type(fn) == "function" then local ok, v = pcall(fn, ...); if ok then return v end end end

local function skullTexture()
    if BIT.Art and type(BIT.Art.Get) == "function" and type(BIT.Art.Texture) == "function" then
        if BIT.Art.Get() ~= "classic" then
            local tex = BIT.Art.Texture("deadZoneSkull")
            if type(tex) == "string" and tex ~= "" then return tex end
        end
    end
    return SKULL_TEXTURE
end
M.SkullTexture = skullTexture

local BARS = {
    { key = "player", unit = "player", module = "PlayerHealth", label = "Player",
        fx = { "hot", "incoming" },
        defaults = { enabled = true, hot = true, incoming = false } },
    { key = "target", unit = "target", module = "TargetHealth", label = "Target",
        fx = { "hot", "incoming", "dot", "cast", "skull" },
        defaults = { enabled = true, hot = true, incoming = true, dot = true, cast = true, skull = true, skullX = 0, skullY = 12 } },
    { key = "focus", unit = "focus", module = "FocusHealth", label = "Focus",
        fx = { "hot", "incoming", "dot", "cast", "skull" },
        defaults = { enabled = true, hot = true, incoming = true, dot = true, cast = true, skull = true, skullX = 0, skullY = 12 } },
    { key = "targettarget", unit = "targettarget", module = "TargetTargetHealth", label = "Target of target",
        fx = { "hot", "incoming", "cast", "skull" },
        defaults = { enabled = false, hot = true, incoming = true, cast = true, skull = true, skullX = 0, skullY = 12 } },
}

-- Flat settings keys so BIT.Settings, Profiles and the standard Reset flow merge/validate them all.
-- Note: `enabled` intentionally lives outside DEFAULTS (BIT.IsSwitchedOn treats missing as true),
-- so Reset this tab / Reset module never re-enables a switched-off module.
local DEFAULTS = {
    skullSize = 22, skullDot = true, skullCast = true,
    incomingColor = "cyan", incomingOpacity = 55,
    hotColor = "green", hotOpacity = 65,
    dotColor = "purple", dotOpacity = 75,
    castColor = "orange", castOpacity = 75,
}
for _, b in ipairs(BARS) do
    for k, v in pairs(b.defaults) do DEFAULTS[b.key .. "_" .. k] = v end
end

-- "up" segments grow from the health edge away from the fill, "down" segments grow back over it.
-- "incoming" may be a secret zero, so nothing is anchored to its width: keep it the last "up" entry.
local SEGS = {
    { key = "hot", dir = "up" },
    { key = "incoming", dir = "up" },
    { key = "dot", dir = "down" },
    { key = "cast", dir = "down" },
}
local PREVIEW = { incoming = 0.08, hot = 0.12, dot = 0.15, cast = 0.20 }

M.DEFAULTS = DEFAULTS
M.BARS = BARS
local states = {}
for _, b in ipairs(BARS) do states[b.key] = { cfg = b, seg = {} } end

local function barConfig(barKey)
    for _, b in ipairs(BARS) do
        if b.key == barKey then return b end
    end
    return BARS[2]
end

local function barHasFx(cfg, fxKey)
    for _, k in ipairs(cfg.fx) do
        if k == fxKey then return true end
    end
    return false
end

local running, gen, previewOn, previewGen = false, 1, false, 0
local dotAPI, healAPI, castAPI = nil, nil, nil

local function ensureSettings()
    if M.settings and M._prepared then return M.settings end
    M.settings = BIT.Settings("IceHUD", DEFAULTS)
    if BIT.Clamp then
        local bounds = {
            incomingOpacity = { 0, 100 }, hotOpacity = { 0, 100 }, dotOpacity = { 0, 100 }, castOpacity = { 0, 100 },
            skullSize = { 12, 48 },
            target_skullX = { -200, 200 }, target_skullY = { -200, 200 },
            focus_skullX = { -200, 200 }, focus_skullY = { -200, 200 },
            targettarget_skullX = { -200, 200 }, targettarget_skullY = { -200, 200 },
        }
        for k, b in pairs(bounds) do
            local n = tonumber(M.settings[k])
            M.settings[k] = (n and n == n and n > -math.huge and n < math.huge) and BIT.Clamp(n, b[1], b[2]) or DEFAULTS[k]
        end
    end
    M._prepared = true
    return M.settings
end
M._settings = function() return M.settings or ensureSettings() end
M._defaults = function() return DEFAULTS end

local function barFlag(b, key, s)
    local v = s[b.key .. "_" .. key]
    if v == nil then v = b.defaults[key] end
    return v
end

local function readable(v)
    if isSecret(v) then return false end
    if type(canaccessvalue) == "function" then
        local ok, a = pcall(canaccessvalue, v)
        if ok and a == false then return false end
    end
    return true
end
-- DoT, HoT and cast amounts are documented as plain numbers; a secret would read as 0
local function num(v) return (type(v) == "number" and readable(v)) and v or 0 end
-- a secret number counts as active: it can only be handed to a widget
local function activeValue(v)
    if type(v) ~= "number" then return false end
    return not readable(v) or v > 0
end
local function isDead(unit)
    local v = UnitIsDeadOrGhost and ask(UnitIsDeadOrGhost, unit)
    if v == nil or not readable(v) then return false end
    return v and true or false
end

local function isAddOnLoadedSafe(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(fn) ~= "function" then return false end
    return ask(fn, name) == true
end

local function standaloneBridgeLoaded()
    return isAddOnLoadedSafe("IceHUD_DIDP_Bridge")
end

local function iceHUDPresent()
    return type(IceHUD) == "table" or isAddOnLoadedSafe("IceHUD")
end

local function drawingAllowed()
    if not running or not iceHUDPresent() then return false end
    local s = M.settings
    if s and s.enabled == false then return false end
    if BIT.IsSwitchedOn and not BIT.IsSwitchedOn("IceHUD") then return false end
    -- The standalone bridge draws on the same bars; never paint on top of it.
    if standaloneBridgeLoaded() then return false end
    return true
end

local FALLBACK_COLOR = { incoming = "cyan", hot = "green", dot = "purple", cast = "orange" }

local function clampSize(v)
    local n = tonumber(v) or DEFAULTS.skullSize
    if n < 12 then n = 12 elseif n > 48 then n = 48 end
    return math.floor(n + 0.5)
end

local function colorOf(s, key, fallbackId)
    if BIT.Looks and BIT.Looks.Rgba then return BIT.Looks.Rgba(s[key .. "Color"], s[key .. "Opacity"], fallbackId) end
    return 0.5, 0.8, 1, 0.65
end
M.ColorOf = colorOf
M.ClampSize = clampSize
M.BarFlag = barFlag

-- ---------------------------------------------------------------- overlay widgets
local function markOwn(frame)
    if BIT.OwnOverlays then BIT.OwnOverlays[frame] = true end
end

local function newMask(parent)
    local m = parent:CreateMaskTexture()
    m:SetTexture(WHITE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "NEAREST")
    if m.SetSnapToPixelGrid then pcall(m.SetSnapToPixelGrid, m, false) end
    if m.SetTexelSnappingBias then pcall(m.SetTexelSnappingBias, m, 0) end
    return m
end

local function newSegment(parent, key, dir)
    local f = CreateFrame("Frame", nil, parent)
    markOwn(f)
    local d = CreateFrame("StatusBar", nil, f)
    d:SetStatusBarTexture(WHITE)
    d:GetStatusBarTexture():SetAlpha(0)
    d:SetOrientation("VERTICAL")
    d:SetReverseFill(dir == "down")
    d:SetMinMaxValues(0, 1)
    d:SetValue(0)

    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(f)
    local fillMask, limit = newMask(f), newMask(f)
    tex:AddMaskTexture(fillMask)
    tex:AddMaskTexture(limit)
    fillMask:SetAllPoints(d:GetStatusBarTexture())

    return { key = key, dir = dir, frame = f, driver = d, fill = d:GetStatusBarTexture(), tex = tex, limit = limit }
end

local function levelOf(bar, add)
    local lvl = ask(bar.GetFrameLevel, bar)
    return (type(lvl) == "number" and not isSecret(lvl)) and (lvl + add) or (200 + add)
end

local function strataOf(bar)
    local st = ask(bar.GetFrameStrata, bar)
    return (type(st) == "string" and not isSecret(st)) and st or nil
end

local function layout(seg, mod, anchor, refL, refR, h, path, s)
    local bounds, bar = mod.frame, mod.barFrame
    local f, d = seg.frame, seg.driver
    if f:GetParent() ~= bounds then f:SetParent(bounds) end
    f:ClearAllPoints()
    f:SetAllPoints(bounds)
    local st = strataOf(bar)
    if st then f:SetFrameStrata(st) end
    f:SetFrameLevel(levelOf(bar, 1))

    d:ClearAllPoints()
    if seg.dir == "up" then
        d:SetPoint("BOTTOMLEFT", anchor, refL)
        d:SetPoint("BOTTOMRIGHT", anchor, refR)
    else
        d:SetPoint("TOPLEFT", anchor, refL)
        d:SetPoint("TOPRIGHT", anchor, refR)
    end
    d:SetHeight(h)

    seg.limit:ClearAllPoints()
    seg.limit:SetAllPoints(bounds)

    seg.tex:SetTexture(path or WHITE)
    local r, g, b, a = colorOf(s, seg.key, FALLBACK_COLOR[seg.key] or "green")
    seg.tex:SetVertexColor(r, g, b, a)

    seg.bounds, seg.bar, seg.anchor, seg.refL, seg.h, seg.path, seg.gen = bounds, bar, anchor, refL, h, path, gen
end

-- kill icon: a long invisible bar inside a clipping window; the fill's end (and the icon) only
-- slides into view when damage >= health, so no secret-value comparison is needed
local function newSkull(parent)
    local win = CreateFrame("Frame", nil, parent)
    markOwn(win)
    win:SetClipsChildren(true)
    local bar = CreateFrame("StatusBar", nil, win)
    bar:SetStatusBarTexture(WHITE)
    bar:SetStatusBarColor(0, 0, 0, 0)
    bar:SetOrientation("HORIZONTAL")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local icon = bar:CreateTexture(nil, "OVERLAY")
    icon:SetTexture(skullTexture())
    icon:SetPoint("RIGHT", bar:GetStatusBarTexture(), "RIGHT")
    return { win = win, bar = bar, icon = icon }
end

local function skullLayout(sk, bounds, bar, s)
    local size = clampSize(s.skullSize)
    if sk.win:GetParent() ~= bounds then sk.win:SetParent(bounds) end
    local st = strataOf(bar)
    if st then sk.win:SetFrameStrata(st) end
    sk.win:SetFrameLevel(levelOf(bar, 10))
    sk.win:SetSize(size, size)
    sk.win:ClearAllPoints()
    sk.win:SetPoint("CENTER", bounds, "TOP", sk.sx or 0, sk.sy or 0)
    sk.bar:ClearAllPoints()
    sk.bar:SetSize(10000, size)
    sk.bar:SetPoint("RIGHT", sk.win, "RIGHT")
    sk.icon:SetTexture(skullTexture())
    sk.icon:SetSize(size, size)
    sk.bounds = bounds
end

local function skullValue(st)
    local sk = st.skull
    if not (sk and sk.win:IsShown()) then return end
    if previewOn then
        sk.bar:SetMinMaxValues(0, 1)
        sk.bar:SetValue(1)
    else
        if type(UnitHealth) == "function" then
            local ok = pcall(sk.bar.SetMinMaxValues, sk.bar, 0, UnitHealth(st.cfg.unit)) -- may be secret: widget only
            if not ok then return end
        else
            sk.bar:SetMinMaxValues(0, 1)
        end
        sk.bar:SetValue(st.skullDmg or 0)
    end
end

local function hideAll(st)
    for _, seg in pairs(st.seg) do seg.frame:Hide() end
    if st.skull then st.skull.win:Hide() end
end

local function unsupported(mod, bar)
    local s = mod.moduleSettings
    if s.rotateBar or bar.rotated then return "rotated bar" end
    if bar.fillMasked then return "masked fill" end
    if type(mod.BarFillInverse) ~= "function" or type(mod.BarFillExpand) ~= "function"
        or type(mod.BarFillReverse) ~= "function" then
        return "unknown bar type"
    end
    if mod:BarFillInverse() or mod:BarFillExpand() or mod:BarFillReverse() then
        return "inverse/expand/reverse fill"
    end
end

-- ---------------------------------------------------------------- refresh
local reportedErrors = {}
local function reportOnce(err)
    local msg = tostring(err)
    if reportedErrors[msg] then return end
    reportedErrors[msg] = true
    pcall(BIT.Say, "IceHUD overlay error: " .. msg)
end

local refresh
local function refreshBar(st)
    local s = M.settings
    local cfg = st.cfg
    local mod = IceHUD and IceHUD[cfg.module]
    if type(mod) ~= "table" then return hideAll(st) end

    if st.hookedMod ~= mod and type(mod.Redraw) == "function" and type(hooksecurefunc) == "function" then
        local ok, herr = pcall(hooksecurefunc, mod, "Redraw", function() gen = gen + 1; refresh(st) end)
        if ok then st.hookedMod = mod else reportOnce("Redraw hook: " .. tostring(herr)) end
    end

    local unit = cfg.unit
    local fxOn = {}
    for _, k in ipairs({ "enabled", "hot", "incoming", "dot", "cast", "skull" }) do
        fxOn[k] = barFlag(cfg, k, s or DEFAULTS)
    end
    st.dead = isDead(unit)

    local bounds, bar = mod.frame, mod.barFrame
    if not (s and drawingAllowed() and fxOn.enabled and bounds and bar and mod.moduleSettings
            and mod.moduleSettings.enabled and s.enabled ~= false) then
        st.reason = nil
        return hideAll(st)
    end
    local okU, reason = pcall(unsupported, mod, bar)
    if okU then st.reason = reason else st.reason = "unreadable bar settings" end

    local unitExists = ask(UnitExists, unit) == true
    if st.reason or st.dead or not unitExists then return hideAll(st) end

    local hp, vals, skullDmg = 1, {}, 0
    if previewOn then
        for k, frac in pairs(PREVIEW) do
            if fxOn[k] then vals[k] = frac end
        end
        if fxOn.skull then skullDmg = 1 end
    else
        -- UnitHealthMax is a secret number on Forever/Retail: pass it raw into StatusBar setters.
        -- Never BIT.SafeCall (it drops secrets) and never compare a secret against nil.
        if type(UnitHealthMax) ~= "function" then return hideAll(st) end
        local okH, rawHP = pcall(UnitHealthMax, unit)
        if not okH or type(rawHP) ~= "number" then return hideAll(st) end
        if readable(rawHP) and rawHP <= 0 then return hideAll(st) end
        hp = rawHP

        if healAPI then
            if fxOn.hot and healAPI.GetHotAmount then vals.hot = num(healAPI.GetHotAmount(unit)) end
            if fxOn.incoming and healAPI.GetIncoming then
                vals.incoming = (healAPI.GetIncoming(unit)) -- may be secret: never compare or do math
            end
        end
        local dotAmt, castAmt = 0, 0
        if dotAPI and (fxOn.dot or (fxOn.skull and s.skullDot)) then
            dotAmt = num((dotAPI.GetRemainingDamage(unit)))
        end
        if castAPI and (fxOn.cast or (fxOn.skull and s.skullCast)) then
            castAmt = num((castAPI.GetPredictedDamage(unit)))
        end
        if fxOn.dot then vals.dot = dotAmt end
        if fxOn.cast then vals.cast = castAmt end
        if fxOn.skull then
            skullDmg = (s.skullDot and dotAmt or 0) + (s.skullCast and castAmt or 0)
        end
    end

    local any = skullDmg > 0
    if not any then
        for _, def in ipairs(SEGS) do
            if activeValue(vals[def.key]) then any = true break end
        end
    end
    if not any then return hideAll(st) end

    local edge = bar.isStatusBar and bar:GetStatusBarTexture() or bar
    if not edge or isSecret(edge) then return hideAll(st) end
    local h = ask(bounds.GetHeight, bounds)
    if type(h) ~= "number" or isSecret(h) or h <= 0 then return hideAll(st) end
    local path
    if type(mod.GetBarTexturePath) == "function" then
        local okP, p = pcall(mod.GetBarTexturePath, mod)
        if okP and type(p) == "string" and not isSecret(p) then path = p end
    end

    local prev = {}
    for _, def in ipairs(SEGS) do
        local key, seg, v = def.key, st.seg[def.key], vals[def.key]
        if activeValue(v) then
            if not seg then
                seg = newSegment(bounds, key, def.dir)
                st.seg[key] = seg
            end
            local anchor = prev[def.dir] or edge
            local chained = def.dir == "down" and prev.down
            local refL = chained and "BOTTOMLEFT" or "TOPLEFT"
            local refR = chained and "BOTTOMRIGHT" or "TOPRIGHT"
            if seg.gen ~= gen or seg.bounds ~= bounds or seg.bar ~= bar or seg.anchor ~= anchor
                or seg.refL ~= refL or seg.h ~= h or seg.path ~= path then
                layout(seg, mod, anchor, refL, refR, h, path, s)
            end
            seg.driver:SetMinMaxValues(0, hp)
            seg.driver:SetValue(v)
            seg.frame:Show()
            prev[def.dir] = seg.fill
        elseif seg then
            seg.frame:Hide()
        end
    end

    local sk = st.skull
    if skullDmg > 0 then
        if not sk then
            sk = newSkull(bounds)
            st.skull = sk
        end
        local sx, sy = barFlag(cfg, "skullX", s) or 0, barFlag(cfg, "skullY", s) or 0
        local size = clampSize(s.skullSize)
        if sk.gen ~= gen or sk.bounds ~= bounds or sk.size ~= size or sk.sx ~= sx or sk.sy ~= sy then
            sk.sx, sk.sy = sx, sy
            skullLayout(sk, bounds, bar, s)
            sk.size, sk.gen = size, gen
        end
        st.skullDmg = skullDmg
        sk.win:Show()
        skullValue(st)
    elseif sk then
        sk.win:Hide()
    end
end

refresh = function(st)
    local ok, err = pcall(refreshBar, st)
    if not ok then
        pcall(hideAll, st)
        reportOnce(err)
    end
end

-- Shared live-preview painter for the vertical IceHUD mock bar in Options.lua.
-- mock: { bar, healthFill, segs = { hot, incoming, dot, cast }, skull, width, height }
-- state: { health, hot, incoming, dot, cast } in percent (0..100).
function M.PaintSample(mock, barKey, state, s)
    s = s or M.settings or DEFAULTS
    local cfg = barConfig(barKey)
    local barH = mock.height or 112
    local hpPct = math.max(0, math.min(100, tonumber(state.health) or 0))
    local hpH = barH * hpPct / 100
    if mock.healthFill then
        if hpH > 0 then
            mock.healthFill:ClearAllPoints()
            mock.healthFill:SetPoint("BOTTOMLEFT", mock.bar, "BOTTOMLEFT", 0, 0)
            mock.healthFill:SetPoint("BOTTOMRIGHT", mock.bar, "BOTTOMRIGHT", 0, 0)
            mock.healthFill:SetHeight(hpH)
            mock.healthFill:Show()
        else
            mock.healthFill:Hide()
        end
    end

    local enabled = barFlag(cfg, "enabled", s) == true
    local shown = {}
    local upY, downY = hpH, hpH
    local dotAmt, castAmt = 0, 0

    for _, def in ipairs(SEGS) do
        local key = def.key
        local tex = mock.segs and mock.segs[key]
        local amt = math.max(0, tonumber(state[key]) or 0)
        local active = enabled and barHasFx(cfg, key) and barFlag(cfg, key, s) == true and amt > 0
        if key == "dot" then dotAmt = active and amt or 0
        elseif key == "cast" then castAmt = active and amt or 0 end
        if tex then
            if active then
                local r, g, b, a = colorOf(s, key, FALLBACK_COLOR[key] or "green")
                tex:SetColorTexture(r, g, b, a)
                if def.dir == "up" then
                    local avail = math.max(0, barH - upY)
                    local segH = math.min(avail, barH * amt / 100)
                    if segH > 0.25 then
                        tex:ClearAllPoints()
                        tex:SetPoint("BOTTOMLEFT", mock.bar, "BOTTOMLEFT", 0, upY)
                        tex:SetPoint("BOTTOMRIGHT", mock.bar, "BOTTOMRIGHT", 0, upY)
                        tex:SetHeight(segH)
                        tex:Show()
                        upY = math.min(barH, upY + segH)
                        shown[#shown + 1] = key
                    else
                        tex:Hide()
                    end
                else
                    local segH = math.min(downY, barH * amt / 100)
                    if segH > 0.25 then
                        tex:ClearAllPoints()
                        tex:SetPoint("TOPLEFT", mock.bar, "TOPLEFT", 0, -(barH - downY))
                        tex:SetPoint("TOPRIGHT", mock.bar, "TOPRIGHT", 0, -(barH - downY))
                        tex:SetHeight(segH)
                        tex:Show()
                        downY = math.max(0, downY - segH)
                        shown[#shown + 1] = key
                    else
                        tex:Hide()
                    end
                end
            else
                tex:Hide()
            end
        end
    end

    local skullDmg = (s.skullDot and dotAmt or 0) + (s.skullCast and castAmt or 0)
    local lethal = enabled and barHasFx(cfg, "skull") and barFlag(cfg, "skull", s) == true
        and hpPct > 0 and skullDmg >= hpPct
    if mock.skull then
        mock.skull:SetTexture(skullTexture())
        if lethal then
            local size = clampSize(s.skullSize)
            local sx = tonumber(barFlag(cfg, "skullX", s)) or 0
            local sy = tonumber(barFlag(cfg, "skullY", s)) or 0
            -- Keep the mock skull inside the preview scene bounds even for extreme offsets.
            sx = math.max(-96, math.min(96, sx))
            local half = size * 0.5
            local maxSy = math.max(0, 26 - half)
            sy = math.max(-barH + half, math.min(maxSy, sy))
            mock.skull:SetSize(size, size)
            mock.skull:ClearAllPoints()
            mock.skull:SetPoint("CENTER", mock.bar, "TOP", sx, sy)
            mock.skull:Show()
        else
            mock.skull:Hide()
        end
    end
    return { barEnabled = enabled, shown = shown, lethal = lethal, skullDmg = skullDmg }
end

local totTicker
local function syncTargetTargetTicker()
    local want = running and M.settings and drawingAllowed() and barFlag(BARS[4], "enabled", M.settings) == true
    if want and not totTicker then
        if type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
            totTicker = C_Timer.NewTicker(0.1, function()
                local s = M.settings
                if s and barFlag(BARS[4], "enabled", s) and drawingAllowed() then
                    refresh(states.targettarget)
                elseif totTicker then
                    totTicker:Cancel()
                    totTicker = nil
                end
            end)
        end
    elseif not want and totTicker then
        totTicker:Cancel()
        totTicker = nil
    end
end

local function refreshAll()
    if not M.settings then return end
    syncTargetTargetTicker()
    for _, b in ipairs(BARS) do refresh(states[b.key]) end
end
local function refreshUnit(unit)
    if not unit then return refreshAll() end
    for _, b in ipairs(BARS) do
        if b.unit == unit and barFlag(b, "enabled", M.settings or DEFAULTS) then refresh(states[b.key]) end
    end
end
local function refreshCast()
    if not M.settings then return end
    for _, b in ipairs(BARS) do
        if barFlag(b, "cast", M.settings) or barFlag(b, "skull", M.settings) then refresh(states[b.key]) end
    end
end

M.RefreshAll = refreshAll
M.Changed = function()
    gen = gen + 1
    refreshAll()
end

-- ---------------------------------------------------------------- wiring and lifecycle
local connectedEvents = {}
local function connectAPI()
    local api = _G.UsefulPlatesAndTooltips_API
    if type(api) ~= "table" or type(api.Get) ~= "function" then return end
    dotAPI = dotAPI or api.Get("DoT")
    healAPI = healAPI or api.Get("HealPrediction")
    castAPI = castAPI or api.Get("CastPrediction")
    if type(api.RegisterCallback) ~= "function" then return end
    local function sub(event, fn)
        if connectedEvents[event] then return end
        -- Root.RegisterCallback(owner, event, func) is a plain function (dot call), not a method.
        local ok, err = pcall(api.RegisterCallback, M, event, fn)
        if ok then connectedEvents[event] = true else reportOnce("RegisterCallback " .. event .. ": " .. tostring(err)) end
    end
    sub("DOTS_CHANGED", function(_, u) refreshUnit(u) end)
    sub("HEAL_PREDICTION_CHANGED", function(_, u) refreshUnit(u) end)
    sub("CAST_PREDICTION_CHANGED", function() refreshCast() end)
end

local function startPreview(seconds)
    previewOn = true
    previewGen = previewGen + 1
    local mine = previewGen
    refreshAll()
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(seconds or 10, function()
            if previewGen == mine then previewOn = false; refreshAll() end
        end)
    end
end
M.StartPreview = startPreview

local unitFrames = {}
local driver

local function start()
    if running or not iceHUDPresent() then return end
    running = true
    ensureSettings()
    connectAPI()

    driver = CreateFrame("Frame")
    driver:SetScript("OnEvent", function(_, event, arg1)
        if event == "ADDON_LOADED" then
            if arg1 == "IceHUD" or arg1 == "IceHUD_DIDP_Bridge" then refreshAll() end
            return
        end
        if event == "PLAYER_TARGET_CHANGED" then
            refresh(states.target)
            refresh(states.targettarget)
        elseif event == "UNIT_TARGET" then
            refresh(states.targettarget)
        elseif event == "PLAYER_FOCUS_CHANGED" then
            refresh(states.focus)
        elseif event == "PLAYER_LOGIN" then
            connectAPI()
            refreshAll()
            if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                C_Timer.After(1, function() connectAPI(); refreshAll() end)
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            connectAPI()
            refreshAll()
        else
            refreshAll()
        end
    end)
    for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED",
        "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "ADDON_LOADED" }) do
        pcall(driver.RegisterEvent, driver, ev)
    end
    pcall(driver.RegisterUnitEvent, driver, "UNIT_TARGET", "target")

    for _, b in ipairs(BARS) do
        local st = states[b.key]
        local uf = CreateFrame("Frame")
        pcall(uf.RegisterUnitEvent, uf, "UNIT_MAXHEALTH", b.unit)
        pcall(uf.RegisterUnitEvent, uf, "UNIT_HEALTH", b.unit)
        uf:SetScript("OnEvent", function(_, ev)
            local s = M.settings
            if not s or not barFlag(b, "enabled", s) or not drawingAllowed() then
                if not drawingAllowed() then hideAll(st) end
                return
            end
            if ev == "UNIT_MAXHEALTH" then return refresh(st) end
            if isDead(b.unit) ~= st.dead then refresh(st) else skullValue(st) end
        end)
        unitFrames[#unitFrames + 1] = uf
    end

    refreshAll()
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(1, function() connectAPI(); refreshAll() end)
    end
end

-- Listen to ADDON_LOADED and PLAYER_LOGIN so Ace3's IceHUD:OnEnable() and late-loaded IceHUD both
-- start cleanly without /reload; users without IceHUD get no unit frames, no ticker and no SV table.
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" then
        if name ~= BIT.name and name ~= "IceHUD" then return end
        if name == BIT.name and not BIT.ShouldRun("IceHUD") then
            self:UnregisterAllEvents()
            return
        end
    elseif event == "PLAYER_LOGIN" then
        if not BIT.IsRunning("IceHUD") then return end
    end
    if BIT.IsRunning("IceHUD") and iceHUDPresent() then start() end
end)

if BIT.RegisterWaker then BIT.RegisterWaker("IceHUD", function() ensureSettings() end) end
if BIT.Art and type(BIT.Art.Subscribe) == "function" then
    BIT.Art.Subscribe(function()
        if running then M.Changed() end
    end)
end

local function statusSummary()
    local lines = {}
    lines[#lines + 1] = string.format("IceHUD loaded: %s | module running: %s | standalone bridge loaded: %s",
        isAddOnLoadedSafe("IceHUD") and "yes" or "NO", running and "yes" or "NO",
        standaloneBridgeLoaded() and "YES (our overlays stand down)" or "no")
    lines[#lines + 1] = string.format("APIs: DoT=%s, HealPrediction=%s, CastPrediction=%s",
        dotAPI and "yes" or "NO", healAPI and "yes" or "NO", castAPI and "yes" or "NO")
    for _, b in ipairs(BARS) do
        local st = states[b.key]
        local mod = IceHUD and IceHUD[b.module]
        local shown = {}
        for k, seg in pairs(st.seg) do
            if (seg.frame.IsVisible and seg.frame:IsVisible()) or (not seg.frame.IsVisible and seg.frame:IsShown()) then shown[#shown + 1] = k end
        end
        if st.skull and ((st.skull.win.IsVisible and st.skull.win:IsVisible()) or (not st.skull.win.IsVisible and st.skull.win:IsShown())) then shown[#shown + 1] = "skull" end
        lines[#lines + 1] = string.format("%s (%s): module=%s, bar=%s, unsupported=%s, shown=%s",
            b.label, b.module, type(mod) == "table" and "yes" or "NO",
            type(mod) == "table" and mod.barFrame and (mod.barFrame.isStatusBar and "StatusBar" or "Frame") or "NO",
            st.reason or "no", #shown > 0 and table.concat(shown, ", ") or "none")
    end
    return lines
end

M.StatusLines = statusSummary
M.IsIceHUDLoaded = iceHUDPresent
M.IsRunning = function() return running end
M.IsStandaloneBridgeLoaded = standaloneBridgeLoaded
M.EnsureSettings = ensureSettings

if BIT.RegisterCommand then
    BIT.RegisterCommand("icehud", function(rest)
        local cmd = (type(rest) == "string" and rest or ""):lower():match("^%s*(%S+)") or ""
        if cmd == "test" then
            if running then
                startPreview(10)
                BIT.Say(BIT.L("IceHUD preview for 10 seconds (sample overlays)."))
            else
                BIT.Say(BIT.L("IceHUD is not running right now."))
            end
        elseif cmd == "status" then
            for _, line in ipairs(statusSummary()) do BIT.Say(line) end
        else
            if BIT.OpenSettings then BIT.OpenSettings("IceHUD") end
        end
    end)
end
