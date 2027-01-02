-- UsefulPlatesAndTooltips module IceHUD: settings tab (/upt icehud) with live vertical bar preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local M = BIT.Module("IceHUD")

local WINDOW_WIDTH, WINDOW_HEIGHT = 840, 560
local PREVIEW_WIDTH = 290
local SIDE = 12
local ROW_HEIGHT = 26
local LAYOUT = BIT.Looks.LAYOUT
local PREVIEW_LAYOUT = { label = 108, control = 148 }
local Rows = BIT.Looks.Rows
local DEFAULTS = M.DEFAULTS

local controls = {}
local previewRefresh

local function settings() return M._settings() end
local function value(key)
    local s = settings()
    local v = s[key]
    if v == nil then v = DEFAULTS[key] end
    return v
end

local function refreshControls()
    for _, row in ipairs(controls) do
        if row.Refresh then row:Refresh() end
    end
end

local function changed()
    if type(M.Changed) == "function" then M.Changed() end
    refreshControls()
    if previewRefresh then previewRefresh() end
end

local function measureNoteHeight(fs, width)
    local h = type(fs.GetStringHeight) == "function" and fs:GetStringHeight() or 0
    if type(h) == "number" and h >= 12 then return math.ceil(h) end
    local txt = type(fs.GetText) == "function" and fs:GetText() or ""
    local w = (type(width) == "number" and width > 60) and width or 460
    local charsPerLine = math.max(24, math.floor(w / 6.2))
    local lines = 0
    for line in (tostring(txt) .. "\n"):gmatch("([^\n]*)\n") do
        if line == "" then lines = lines + 1
        else lines = lines + math.max(1, math.ceil(#line / charsPerLine)) end
    end
    return math.max(14, lines * 14)
end

local function hexOf(s, key, fallbackId)
    local r, g, b = 0.5, 0.8, 1
    if M.ColorOf then r, g, b = M.ColorOf(s, key, fallbackId) end
    return string.format("|cff%02x%02x%02x",
        math.max(0, math.min(255, math.floor((r or 1) * 255 + 0.5))),
        math.max(0, math.min(255, math.floor((g or 1) * 255 + 0.5))),
        math.max(0, math.min(255, math.floor((b or 1) * 255 + 0.5))))
end

---------------------------------------------------------------------------------------------
-- Left column: live vertical IceHUD mock preview
---------------------------------------------------------------------------------------------

local BAR_CHOICES = {
    { id = "player", label = "Player" },
    { id = "target", label = "Target" },
    { id = "focus", label = "Focus" },
    { id = "targettarget", label = "Target of target" },
}

local function buildPreview(pane)
    BIT.UI.Backdrop(pane, 0.09)
    BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

    local scene = BIT.UI.Preview.Scene(pane, PREVIEW_WIDTH - 2 * SIDE, 136)
    scene:SetPoint("TOP", pane, "TOP", 0, -42)

    local BAR_W, BAR_H = 24, 88
    local activeBar = CreateFrame("Frame", nil, scene)
    activeBar:SetSize(BAR_W, BAR_H)
    activeBar:SetPoint("CENTER", scene, "CENTER", 32, -4)
    activeBar:SetClipsChildren(true)

    local track = activeBar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints(activeBar)
    track:SetColorTexture(0.06, 0.06, 0.08, 0.88)

    local border = CreateFrame("Frame", nil, scene, BackdropTemplateMixin and "BackdropTemplate" or nil)
    border:SetPoint("TOPLEFT", activeBar, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", activeBar, "BOTTOMRIGHT", 1, -1)
    if type(border.SetBackdrop) == "function" then
        border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        border:SetBackdropBorderColor(0.28, 0.28, 0.32, 0.9)
    end

    local healthFill = activeBar:CreateTexture(nil, "ARTWORK", nil, 0)
    healthFill:SetColorTexture(0.16, 0.78, 0.22, 0.95)

    local segs = {}
    for _, key in ipairs({ "hot", "incoming", "dot", "cast" }) do
        local tex = activeBar:CreateTexture(nil, "ARTWORK", nil, (key == "dot" or key == "cast") and 3 or 2)
        tex:Hide()
        segs[key] = tex
    end

    local skull = scene:CreateTexture(nil, "OVERLAY")
    skull:SetTexture(M.SkullTexture and M.SkullTexture() or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    skull:Hide()

    -- Muted companion bar on the opposite side so the scene clearly reads as IceHUD's paired bars.
    local twinBar = CreateFrame("Frame", nil, scene)
    twinBar:SetSize(BAR_W - 6, BAR_H - 10)
    twinBar:SetPoint("CENTER", scene, "CENTER", -34, -4)
    local twinBg = twinBar:CreateTexture(nil, "BACKGROUND")
    twinBg:SetAllPoints(twinBar)
    twinBg:SetColorTexture(0.06, 0.06, 0.08, 0.55)
    local twinFill = twinBar:CreateTexture(nil, "ARTWORK")
    twinFill:SetPoint("BOTTOMLEFT", twinBar, "BOTTOMLEFT")
    twinFill:SetPoint("BOTTOMRIGHT", twinBar, "BOTTOMRIGHT")
    twinFill:SetHeight((BAR_H - 10) * 0.72)
    twinFill:SetColorTexture(0.18, 0.42, 0.85, 0.35)

    local barLabel = scene:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    barLabel:SetPoint("TOP", activeBar, "BOTTOM", 0, -3)
    barLabel:SetText(BIT.L("Target"))

    local hpLabel = scene:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hpLabel:SetPoint("RIGHT", activeBar, "LEFT", -6, 0)
    hpLabel:SetText("72%")

    local mock = {
        bar = activeBar, healthFill = healthFill, segs = segs,
        skull = skull, width = BAR_W, height = BAR_H,
    }

    local statusBar = CreateFrame("Frame", nil, pane, BackdropTemplateMixin and "BackdropTemplate" or nil)
    statusBar:SetPoint("TOPLEFT", scene, "BOTTOMLEFT", 0, -6)
    statusBar:SetPoint("TOPRIGHT", scene, "BOTTOMRIGHT", 0, -6)
    statusBar:SetHeight(22)
    BIT.UI.Backdrop(statusBar, 0.06)
    local statusText = statusBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("LEFT", statusBar, "LEFT", 6, 0)
    statusText:SetPoint("RIGHT", statusBar, "RIGHT", -6, 0)
    statusText:SetJustifyH("CENTER")

    local state = { barKey = "target", health = 72, dot = 15, cast = 20, heal = 20 }
    local simPhase

    local function paint()
        local isPlayer = state.barKey == "player"
        activeBar:ClearAllPoints()
        activeBar:SetPoint("CENTER", scene, "CENTER", isPlayer and -32 or 32, -4)
        twinBar:ClearAllPoints()
        twinBar:SetPoint("CENTER", scene, "CENTER", isPlayer and 34 or -34, -4)
        hpLabel:ClearAllPoints()
        if isPlayer then
            hpLabel:SetPoint("LEFT", activeBar, "RIGHT", 6, 0)
            healthFill:SetColorTexture(0.16, 0.78, 0.22, 0.95)
        else
            hpLabel:SetPoint("RIGHT", activeBar, "LEFT", -6, 0)
            healthFill:SetColorTexture(0.82, 0.16, 0.16, 0.95)
        end
        barLabel:SetText(BIT.L(isPlayer and "Player"
            or state.barKey == "focus" and "Focus"
            or state.barKey == "targettarget" and "Target of target"
            or "Target"))
        hpLabel:SetText(string.format("%d%%", math.floor(state.health + 0.5)))

        local healHalf = state.heal * 0.5
        local sample = {
            health = state.health,
            dot = state.dot,
            cast = state.cast,
            hot = state.heal > 0 and math.max(1, healHalf * 1.2) or 0,
            incoming = state.heal > 0 and math.max(1, healHalf * 0.8) or 0,
        }
        local res = M.PaintSample(mock, state.barKey, sample, settings())

        if simPhase then
            statusText:SetText("|cffffd24d" .. simPhase .. "|r")
        elseif not res.barEnabled then
            statusText:SetText("|cff888888" .. BIT.L("Hidden (disabled for this bar)") .. "|r")
        elseif #res.shown == 0 and not res.lethal then
            statusText:SetText("|cff888888" .. BIT.L("No active overlays") .. "|r")
        else
            local parts = {}
            local s = settings()
            local tags = {
                { key = "hot", label = "HoT", fallback = "green" },
                { key = "incoming", label = "Heal", fallback = "cyan" },
                { key = "dot", label = "DoT", fallback = "purple" },
                { key = "cast", label = "Cast", fallback = "orange" },
            }
            for _, t in ipairs(tags) do
                for _, k in ipairs(res.shown) do
                    if k == t.key then
                        parts[#parts + 1] = hexOf(s, k, t.fallback) .. BIT.L(t.label) .. "|r"
                        break
                    end
                end
            end
            if res.lethal then parts[#parts + 1] = "|cffff4444" .. BIT.L("Skull") .. "|r" end
            statusText:SetText(table.concat(parts, " |cff666666/|r "))
        end
    end
    previewRefresh = paint

    local tryIt = BIT.Looks.TryItHeader(pane, statusBar, 0, -8, "TRY IT")
    local pOpts = function(tip)
        return { layout = PREVIEW_LAYOUT, tooltip = tip, settings = settings,
            register = function(row) controls[#controls + 1] = row end }
    end
    local function placePreview(row, anchor, gap)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 2))
        row:SetPoint("RIGHT", pane, "RIGHT", -8, 0)
        return row
    end

    local sim
    local barChoice = placePreview(Rows.Choice(pane, "Bar", BAR_CHOICES,
        function() return state.barKey end,
        function(v)
            if sim and sim.Stop then sim:Stop() end
            state.barKey = v
            paint()
        end,
        pOpts("Choose which IceHUD vertical bar this sample represents.")), tryIt, 6)
    local healthRow = placePreview(Rows.Slider(pane, "Health", 10, 100, 1,
        function() return state.health end,
        function(v)
            if sim and sim.Stop then sim:Stop() end
            state.health = v
            paint()
        end,
        { layout = PREVIEW_LAYOUT, suffix = "%", settings = settings, register = function(r) controls[#controls + 1] = r end }), barChoice)
    local dotRow = placePreview(Rows.Slider(pane, "DoT", 0, 60, 1,
        function() return state.dot end,
        function(v)
            if sim and sim.Stop then sim:Stop() end
            state.dot = v
            paint()
        end,
        { layout = PREVIEW_LAYOUT, suffix = "%", settings = settings, register = function(r) controls[#controls + 1] = r end }), healthRow)
    local castRow = placePreview(Rows.Slider(pane, "Cast", 0, 60, 1,
        function() return state.cast end,
        function(v)
            if sim and sim.Stop then sim:Stop() end
            state.cast = v
            paint()
        end,
        { layout = PREVIEW_LAYOUT, suffix = "%", settings = settings, register = function(r) controls[#controls + 1] = r end }), dotRow)
    local healRow = placePreview(Rows.Slider(pane, "Heal / HoT", 0, 40, 1,
        function() return state.heal end,
        function(v)
            if sim and sim.Stop then sim:Stop() end
            state.heal = v
            paint()
        end,
        { layout = PREVIEW_LAYOUT, suffix = "%", settings = settings, register = function(r) controls[#controls + 1] = r end }), castRow)

    local saved
    sim = BIT.Looks.Simulate(pane, healRow, {
        x = 0, y = -8, length = 6,
        text = "Plays a short IceHUD bar sequence: DoT and cast damage grow down until the skull triggers, then heals rise above health.",
        start = function()
            saved = { barKey = state.barKey, health = state.health, dot = state.dot, cast = state.cast, heal = state.heal }
        end,
        frame = function(t)
            if t < 2 then
                simPhase = BIT.L("DoT + cast building")
                state.health, state.dot, state.cast, state.heal = math.floor(78 - t * 8 + 0.5), math.floor(12 + t * 8 + 0.5), 22, 0
            elseif t < 4 then
                simPhase = BIT.L("Lethal damage (skull)")
                state.health, state.dot, state.cast, state.heal = 42, 24, 24, 0
            else
                simPhase = BIT.L("Incoming heal + HoT")
                state.health, state.dot, state.cast, state.heal = 52, 8, 0, 32
            end
            refreshControls()
            paint()
        end,
        finish = function()
            simPhase = nil
            if saved then
                state.barKey, state.health, state.dot, state.cast, state.heal =
                    saved.barKey, saved.health, saved.dot, saved.cast, saved.heal
                saved = nil
            end
            refreshControls()
            paint()
        end,
    })

    BIT.UI.PreviewHint(pane, "Sample vertical IceHUD bar using your current colors, skull size and offsets.", SIDE)
    paint()
end

---------------------------------------------------------------------------------------------
-- Right column: tabbed settings
---------------------------------------------------------------------------------------------

local BAR_SECTIONS = {
    { key = "player", header = "PLAYER BAR",
        note = "On the player bar, IceHUD can already draw direct incoming heals itself, so Incoming heals starts off there and HoT prediction starts on.",
        rows = {
            { "enabled", "Show on IceHUD player bar", "Draws overlays on IceHUD's PlayerHealth bar." },
            { "hot", "Player: HoT prediction", "Your heals over time still to come (plus food) above the health fill." },
            { "incoming", "Player: incoming heals", "Direct incoming heals above the health fill (IceHUD can draw these natively too)." },
        } },
    { key = "target", header = "TARGET BAR",
        rows = {
            { "enabled", "Show on IceHUD target bar", "Draws overlays on IceHUD's TargetHealth bar." },
            { "hot", "Target: HoT prediction", "Your heals over time on the target." },
            { "incoming", "Target: incoming heals", "Direct incoming heals above the health fill." },
            { "dot", "Target: DoT damage", "Damage your tracked DoTs still have to deal, drawn over the health bar (counted downwards from the current health edge)." },
            { "cast", "Target: cast damage", "Damage of the spell you are casting or channeling at the target, drawn after the DoT damage." },
            { "skull", "Target: kill icon", "Shows a skull when the counted DoT and cast damage would kill the target." },
        } },
    { key = "focus", header = "FOCUS BAR",
        rows = {
            { "enabled", "Show on IceHUD focus bar", "Draws overlays on IceHUD's FocusHealth bar." },
            { "hot", "Focus: HoT prediction", "Your heals over time on the focus." },
            { "incoming", "Focus: incoming heals", "Direct incoming heals on the focus." },
            { "dot", "Focus: DoT damage", "Damage your tracked DoTs still have to deal to your focus." },
            { "cast", "Focus: cast damage", "Damage of your cast aimed at the focus." },
            { "skull", "Focus: kill icon", "Kill icon for the focus." },
        } },
    { key = "targettarget", header = "TARGET OF TARGET (EXPERIMENTAL)",
        note = "DoT damage is not offered here because DoT tracking only follows target, focus and nameplates. This bar refreshes on a light timer.",
        rows = {
            { "enabled", "Show on IceHUD target-of-target bar", "Off by default; draws on IceHUD's TargetTargetHealth bar." },
            { "hot", "Target of target: HoT prediction", "Your heals over time on target of target." },
            { "incoming", "Target of target: incoming heals", "Incoming heals on target of target." },
            { "cast", "Target of target: cast damage", "Damage of a cast aimed at target of target." },
            { "skull", "Target of target: kill icon", "Kill icon on target of target." },
        } },
}

local PRESETS = {
    { id = "minimal", label = "Minimal", values = {
        incomingOpacity = 40, hotOpacity = 45, dotOpacity = 50, castOpacity = 50, skullSize = 20,
    } },
    { id = "classic", label = "Classic", values = {
        incomingOpacity = 55, hotOpacity = 65, dotOpacity = 75, castOpacity = 75, skullSize = 22,
    } },
    { id = "juicy", label = "Juicy", values = {
        incomingOpacity = 65, hotOpacity = 75, dotOpacity = 85, castOpacity = 85, skullSize = 26,
    } },
}

if BIT.RegisterTab then
    BIT.RegisterTab("IceHUD", {
        title = "IceHUD",
        summary = "Shows DoesItDiePlus DoT damage, pending cast damage, kill icons and healing predictions on IceHUD's health bars.",
        width = WINDOW_WIDTH, height = WINDOW_HEIGHT,
        defaults = DEFAULTS,
        build = function(parent)
            if parent._icehudBuilt then return end
            parent._icehudBuilt = true
            controls = {}
            previewRefresh = nil
            M.EnsureSettings()

            local anchor = CreateFrame("Frame", nil, parent)
            anchor:SetSize(1, 22)
            anchor:SetPoint("TOPRIGHT", -10, -8)
            local presetButton = BIT.Looks.PresetButton(parent, PRESETS, function(preset)
                local vals = (BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
                    and BIT.Presets.ModuleValues(preset.id, "IceHUD")) or preset.values
                for k, v in pairs(vals) do settings()[k] = v end
                changed()
            end)
            presetButton:SetPoint("RIGHT", anchor, "LEFT", -8, 0)
            local presetLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            presetLabel:SetPoint("RIGHT", presetButton, "LEFT", -8, 0)
            presetLabel:SetText(BIT.L("IceHUD"))
            BIT.UI.TabSummary(parent, BIT.L("Overlays on IceHUD's vertical health bars (uses DoTInfo, HealPrediction and CastPrediction as sources)."), presetLabel)

            local previewPane = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
            previewPane:SetPoint("TOPLEFT", 10, -(BIT.UI.TAB_TOP or 44))
            previewPane:SetPoint("BOTTOMLEFT", 10, 10)
            previewPane:SetWidth(PREVIEW_WIDTH)
            buildPreview(previewPane)

            local area = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
            area:SetPoint("TOPLEFT", previewPane, "TOPRIGHT", 10, 0)
            area:SetPoint("BOTTOMRIGHT", -10, 10)
            BIT.UI.Backdrop(area, 0.09)
            local divider = area:CreateTexture(nil, "ARTWORK")
            local dc = BIT.UI.COLOR.divider
            divider:SetColorTexture(dc[1], dc[2], dc[3], dc[4])
            divider:SetHeight(1)
            divider:SetPoint("TOPLEFT", 8, -34)
            divider:SetPoint("TOPRIGHT", -8, -34)

            local tabs, activeTab, resetBtn = {}, nil, nil
            local statusText, statusTab
            local function rowOpts(opts)
                opts = opts or {}
                return { tooltip = opts.tooltip, enabledIf = opts.enabledIf, suffix = opts.suffix, display = opts.display,
                    layout = LAYOUT, settings = settings,
                    register = function(row) controls[#controls + 1] = row end }
            end
            local function apply(key, v)
                settings()[key] = v
                changed()
            end

            local function updateStatusRow()
                if not statusText or not statusTab then return end
                statusText:SetText(table.concat(M.StatusLines(), "\n"))
                statusTab:Relayout()
            end

            local subTabs = BIT.UI.SubTabs(area, {
                list = tabs,
                perRow = 3,
                topInset = 40,
                bottomInset = 40,
                getResetButton = function() return resetBtn end,
                onSelect = function(tab)
                    if BIT.Looks and BIT.Looks.ClosePickList then BIT.Looks.ClosePickList() end
                    activeTab = tab
                    if statusTab and tab == statusTab then updateStatusRow()
                    elseif tab.Relayout then tab:Relayout() end
                end,
            })

            local function addTab(name)
                local tab = subTabs:Add(name)
                tab.button.text = nil -- caption only, like StatsInfo (settings search reads .text)
                tab.items = {}
                function tab:place(row, kind, gapBefore, fixedH)
                    self.items[#self.items + 1] = { row = row, kind = kind, gap = gapBefore or 0, h = fixedH }
                    return row
                end
                function tab:header(text)
                    return self:place(BIT.UI.Header(self.content, text), "header", 8, 26)
                end
                function tab:check(key, label, tooltip, enabledIf)
                    self.keys[#self.keys + 1] = key
                    return self:place(Rows.Check(self.content, label,
                        function() return value(key) end,
                        function(v) apply(key, v) end,
                        rowOpts({ tooltip = tooltip, enabledIf = enabledIf })), "row")
                end
                function tab:slider(key, label, min, max, step, tooltip, enabledIf)
                    self.keys[#self.keys + 1] = key
                    return self:place(Rows.Slider(self.content, label, min, max, step,
                        function() return tonumber(value(key)) or DEFAULTS[key] end,
                        function(v) apply(key, v) end,
                        rowOpts({ tooltip = tooltip, enabledIf = enabledIf,
                            suffix = key:match("Opacity$") and "%" or nil,
                            display = key == "skullSize" and function(v) return math.floor(v + 0.5) .. " px" end or nil })), "row")
                end
                function tab:choice(key, label, list, tooltip, enabledIf)
                    self.keys[#self.keys + 1] = key
                    return self:place(Rows.Choice(self.content, label, list,
                        function() return value(key) end,
                        function(v) apply(key, v) end,
                        rowOpts({ tooltip = tooltip, enabledIf = enabledIf })), "row")
                end
                function tab:action(label, buttonText, onClick, tooltip)
                    return self:place(Rows.Button(self.content, label, buttonText, function()
                        onClick()
                        refreshControls()
                    end, rowOpts({ tooltip = tooltip })), "row")
                end
                function tab:note(text, muted)
                    local row = CreateFrame("Frame", nil, self.content)
                    row.text = row:CreateFontString(nil, "OVERLAY", muted and "GameFontDisableSmall" or "GameFontHighlightSmall")
                    row.text:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
                    row.text:SetWidth(476)
                    row.text:SetJustifyH("LEFT")
                    row.text:SetWordWrap(true)
                    row.text:SetText(BIT.L(text))
                    return self:place(row, "note", 4), row.text
                end
                function tab:Relayout()
                    local y = 0
                    local contentW = type(self.content.GetWidth) == "function" and self.content:GetWidth() or 0
                    local noteW = (type(contentW) == "number" and contentW > 120) and (contentW - 16) or 476
                    for i, item in ipairs(self.items) do
                        local row = item.row
                        if i > 1 then y = y + item.gap end
                        local h
                        if item.kind == "note" then
                            if row.text and row.text.SetWidth then row.text:SetWidth(noteW) end
                            h = measureNoteHeight(row.text, noteW)
                            row:SetHeight(h)
                            BIT.UI.PlaceRow(row, y, h + 8)
                            y = y + h + 8
                        elseif item.kind == "header" then
                            if i == 1 then y = 0 end
                            h = item.h or 26
                            BIT.UI.PlaceRow(row, y, h)
                            y = y + h
                        else
                            h = (row.standard and type(row.GetHeight) == "function" and row:GetHeight()) or item.h or ROW_HEIGHT
                            if type(h) ~= "number" or h < ROW_HEIGHT then h = ROW_HEIGHT end
                            BIT.UI.PlaceRow(row, y, h)
                            y = y + h
                        end
                    end
                    self.y = y
                    self:Finish()
                end
                return tab
            end

            local barsTab = addTab("Bars")
            for _, sec in ipairs(BAR_SECTIONS) do
                barsTab:header(sec.header)
                if sec.note then barsTab:note(sec.note, true) end
                local barKey = sec.key
                for _, def in ipairs(sec.rows) do
                    local enabledIf = def[1] ~= "enabled" and function() return value(barKey .. "_enabled") end or nil
                    barsTab:check(barKey .. "_" .. def[1], def[2], def[3], enabledIf)
                end
            end
            barsTab:Relayout()

            local lookTab = addTab("Colors & skull")
            lookTab:header("SEGMENT COLORS")
            lookTab:note("Segments use IceHUD's own bar texture, tinted with these colors and opacities.", true)
            lookTab:choice("incomingColor", "Incoming heals color", BIT.Looks.ColorList(), "Color of the direct incoming-heal segment.")
            lookTab:slider("incomingOpacity", "Incoming heals opacity", 0, 100, 5, "How opaque the incoming-heal segment is.")
            lookTab:choice("hotColor", "HoT color", BIT.Looks.ColorList(), "Color of the heal-over-time segment.")
            lookTab:slider("hotOpacity", "HoT opacity", 0, 100, 5, "How opaque the heal-over-time segment is.")
            lookTab:choice("dotColor", "DoT color", BIT.Looks.ColorList(), "Color of the remaining DoT damage segment.")
            lookTab:slider("dotOpacity", "DoT opacity", 0, 100, 5, "How opaque the remaining DoT damage segment is.")
            lookTab:choice("castColor", "Cast color", BIT.Looks.ColorList(), "Color of the pending cast damage segment.")
            lookTab:slider("castOpacity", "Cast opacity", 0, 100, 5, "How opaque the pending cast damage segment is.")
            lookTab:header("KILL ICON")
            lookTab:slider("skullSize", "Skull size", 12, 48, 1, "Size of the kill icon in pixels (default 22).")
            lookTab:check("skullDot", "Count DoT damage for the kill icon", "The kill icon appears when DoT damage (and optionally cast damage) reaches current health.")
            lookTab:check("skullCast", "Count cast damage for the kill icon", "Include pending cast damage in the kill-icon check.")
            lookTab:header("SKULL POSITION")
            lookTab:note("Offsets of the kill icon from the top center of each bar, in pixels. Negative Y moves it down over the bar.", true)
            for _, spec in ipairs({ { key = "target", label = "Target" }, { key = "focus", label = "Focus" }, { key = "targettarget", label = "Target of target" } }) do
                lookTab:slider(spec.key .. "_skullX", spec.label .. " X offset", -200, 200, 1, "Horizontal offset of the kill icon.", function() return value(spec.key .. "_enabled") end)
                lookTab:slider(spec.key .. "_skullY", spec.label .. " Y offset", -200, 200, 1, "Vertical offset of the kill icon.", function() return value(spec.key .. "_enabled") end)
            end
            lookTab:action("Test overlays", "Preview for 10 s", function()
                if M.IsIceHUDLoaded() and M.IsRunning() then
                    M.StartPreview(10)
                else
                    BIT.Say(BIT.L("IceHUD is not running right now."))
                end
            end, "Shows sample overlays on IceHUD bars that have a unit for 10 seconds. Does not save anything.")
            lookTab:Relayout()

            statusTab = addTab("Status")
            statusTab.hasOwnReset = true
            statusTab:note("Supported IceHUD bar settings: normal (not rotated) vertical bars with standard bottom-to-top fill. Bars with Rotate bar, inverse/expand/reverse fill or masked fill are skipped on purpose so predictions never draw on the wrong edge.", true)
            statusTab:note("If the separate addon IceHUD_DIDP_Bridge is enabled, this built-in integration stands down automatically so two overlays never draw on the same bar.", true)
            statusTab:note("Commands: /upt icehud opens this page, /upt icehud test shows sample overlays for 10 seconds, /upt icehud status prints the bar states in chat.", true)
            _, statusText = statusTab:note("", false)
            statusTab:Relayout()

            resetBtn = BIT.Looks.ResetButton(area, function()
                local tab = activeTab
                if not tab or not tab.keys then return end
                for _, key in ipairs(tab.keys) do
                    settings()[key] = BIT.DeepCopy(DEFAULTS[key])
                end
                changed()
            end)
            resetBtn:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -10, 10)
            subTabs:Select(1)
            refreshControls()
            if previewRefresh then previewRefresh() end
            parent:HookScript("OnShow", function()
                refreshControls()
                if activeTab == statusTab then updateStatusRow()
                elseif activeTab and activeTab.Relayout then activeTab:Relayout() end
                if previewRefresh then previewRefresh() end
            end)
            if BIT.Art and type(BIT.Art.Subscribe) == "function" then
                BIT.Art.Subscribe(function()
                    refreshControls()
                    if previewRefresh then previewRefresh() end
                end)
            end
            if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
                BIT.Presets.Subscribe(function()
                    refreshControls()
                    if previewRefresh then previewRefresh() end
                end)
            end
        end,
    })
end
