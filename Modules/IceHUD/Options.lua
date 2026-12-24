-- UsefulPlatesAndTooltips module IceHUD: settings tab (/upt icehud).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local M = BIT.Module("IceHUD")

local WINDOW_WIDTH, WINDOW_HEIGHT = 840, 560
local ROW_HEIGHT = 26
local LAYOUT = BIT.Looks.LAYOUT
local Rows = BIT.Looks.Rows
local DEFAULTS = M.DEFAULTS

local controls = {}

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
end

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
            M.EnsureSettings()
            BIT.UI.TabSummary(parent, BIT.L("Draws predictions on IceHUD's vertical health bars, masked to each bar. "
                .. "Uses DoTInfo, HealPrediction and CastPrediction as data sources, so a source module that is switched "
                .. "off stops feeding its overlay here. Overlays on Blizzard's unit frames keep each module's own settings."))

            local area = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            area:SetPoint("TOPLEFT", 10, -(BIT.UI.TAB_TOP or 44))
            area:SetPoint("BOTTOMRIGHT", -10, 10)
            BIT.UI.Backdrop(area, 0.09)

            local tabs = {}
            local function rowOpts(opts)
                opts = opts or {}
                return { tooltip = opts.tooltip, enabledIf = opts.enabledIf, suffix = opts.suffix, display = opts.display,
                    layout = LAYOUT, settings = settings,
                    register = function(row) controls[#controls + 1] = row end }
            end
            -- rows apply immediately to the bars on screen
            local function apply(key, v)
                settings()[key] = v
                changed()
            end

            local statusRow, statusText, statusTab
            local function updateStatusRow()
                if not statusRow or not statusText then return end
                local text = table.concat(M.StatusLines(), "\n")
                statusText:SetText(text)
                local h = statusText:GetStringHeight()
                if type(h) ~= "number" or h < 30 then h = 60 end
                h = math.ceil(h)
                local oldBlock = statusRow._blockH or 22
                local newBlock = h + 8
                statusRow:SetHeight(h)
                statusRow._blockH = newBlock
                if statusTab then
                    statusTab.y = statusTab.y + (newBlock - oldBlock)
                    statusTab:Finish()
                end
            end

            local subTabs = BIT.UI.SubTabs(area, {
                list = tabs,
                perRow = 3,
                topInset = 40,
                onSelect = function(tab)
                    if statusTab and tab == statusTab then updateStatusRow() end
                end,
            })
            local function addTab(name)
                local tab = subTabs:Add(name)
                tab.button.text = nil -- caption only, like StatsInfo (settings search reads .text)
                function tab:place(row, height)
                    controls[#controls + 1] = row
                    self.y = BIT.UI.PlaceRow(row, self.y, row.standard and row:GetHeight() or height or ROW_HEIGHT)
                    return row
                end
                function tab:header(text)
                    if self.y > 0 then self.y = self.y + 8 end
                    return self:place(BIT.UI.Header(self.content, text), 26)
                end
                function tab:check(key, label, tooltip, enabledIf)
                    self.keys[#self.keys + 1] = key
                    return self:place(Rows.Check(self.content, label,
                        function() return value(key) end,
                        function(v) apply(key, v) end,
                        rowOpts({ tooltip = tooltip, enabledIf = enabledIf })))
                end
                function tab:slider(key, label, min, max, step, tooltip, enabledIf)
                    self.keys[#self.keys + 1] = key
                    return self:place(Rows.Slider(self.content, label, min, max, step,
                        function() return tonumber(value(key)) or DEFAULTS[key] end,
                        function(v) apply(key, v) end,
                        rowOpts({ tooltip = tooltip, enabledIf = enabledIf, suffix = key:match("Opacity$") and "%" or nil,
                            display = key == "skullSize" and function(v) return math.floor(v + 0.5) .. " px" end or nil })), 40)
                end
                function tab:choice(key, label, list, tooltip, enabledIf)
                    self.keys[#self.keys + 1] = key
                    return self:place(Rows.Choice(self.content, label, list,
                        function() return value(key) end,
                        function(v) apply(key, v) end,
                        rowOpts({ tooltip = tooltip, enabledIf = enabledIf })))
                end
                function tab:button(label, buttonText, onClick, tooltip)
                    return self:place(Rows.Button(self.content, label, buttonText, function()
                        onClick()
                        refreshControls()
                    end, rowOpts({ tooltip = tooltip })))
                end
                function tab:note(text, muted)
                    local row = CreateFrame("Frame", nil, self.content)
                    row.text = row:CreateFontString(nil, "OVERLAY", muted and "GameFontDisableSmall" or "GameFontHighlightSmall")
                    row.text:SetPoint("TOPLEFT", 0, 0)
                    row.text:SetWidth(LAYOUT.label + LAYOUT.control + 30)
                    row.text:SetJustifyH("LEFT")
                    row.text:SetWordWrap(true)
                    row.text:SetText(BIT.L(text))
                    local h = row.text:GetStringHeight()
                    h = math.max(14, type(h) == "number" and math.ceil(h) or 14)
                    row:SetHeight(h)
                    self.y = self.y + 4
                    local nextY = BIT.UI.PlaceRow(row, self.y, h + 8)
                    self.y = nextY
                    return row, row.text
                end
                return tab
            end

            local barsTab = addTab("Bars")
            barsTab:header("PLAYER BAR")
            barsTab:note("On the player bar, IceHUD can already draw direct incoming heals itself, so Incoming heals starts off there and HoT prediction starts on.", true)
            barsTab:check("player_enabled", "Show on IceHUD player bar", "Draws overlays on IceHUD's PlayerHealth bar.")
            barsTab:check("player_hot", "Player: HoT prediction", "Your heals over time still to come (plus food) above the health fill.",
                function() return value("player_enabled") end)
            barsTab:check("player_incoming", "Player: incoming heals", "Direct incoming heals above the health fill (IceHUD can draw these natively too).",
                function() return value("player_enabled") end)

            barsTab:header("TARGET BAR")
            barsTab:check("target_enabled", "Show on IceHUD target bar", "Draws overlays on IceHUD's TargetHealth bar.")
            barsTab:check("target_hot", "Target: HoT prediction", "Your heals over time on the target.",
                function() return value("target_enabled") end)
            barsTab:check("target_incoming", "Target: incoming heals", "Direct incoming heals above the health fill.",
                function() return value("target_enabled") end)
            barsTab:check("target_dot", "Target: DoT damage", "Damage your tracked DoTs still have to deal, drawn over the health bar (counted downwards from the current health edge).",
                function() return value("target_enabled") end)
            barsTab:check("target_cast", "Target: cast damage", "Damage of the spell you are casting or channeling at the target, drawn after the DoT damage.",
                function() return value("target_enabled") end)
            barsTab:check("target_skull", "Target: kill icon", "Shows a skull when the counted DoT and cast damage would kill the target.",
                function() return value("target_enabled") end)

            barsTab:header("FOCUS BAR")
            barsTab:check("focus_enabled", "Show on IceHUD focus bar", "Draws overlays on IceHUD's FocusHealth bar.")
            barsTab:check("focus_hot", "Focus: HoT prediction", "Your heals over time on the focus.",
                function() return value("focus_enabled") end)
            barsTab:check("focus_incoming", "Focus: incoming heals", "Direct incoming heals on the focus.",
                function() return value("focus_enabled") end)
            barsTab:check("focus_dot", "Focus: DoT damage", "Damage your tracked DoTs still have to deal to your focus.",
                function() return value("focus_enabled") end)
            barsTab:check("focus_cast", "Focus: cast damage", "Damage of your cast aimed at the focus.",
                function() return value("focus_enabled") end)
            barsTab:check("focus_skull", "Focus: kill icon", "Kill icon for the focus.",
                function() return value("focus_enabled") end)

            barsTab:header("TARGET OF TARGET (EXPERIMENTAL)")
            barsTab:note("DoT damage is not offered here because DoT tracking only follows target, focus and nameplates. This bar refreshes on a light timer.", true)
            barsTab:check("targettarget_enabled", "Show on IceHUD target-of-target bar", "Off by default; draws on IceHUD's TargetTargetHealth bar.")
            barsTab:check("targettarget_hot", "Target of target: HoT prediction", "Your heals over time on target of target.",
                function() return value("targettarget_enabled") end)
            barsTab:check("targettarget_incoming", "Target of target: incoming heals", "Incoming heals on target of target.",
                function() return value("targettarget_enabled") end)
            barsTab:check("targettarget_cast", "Target of target: cast damage", "Damage of a cast aimed at target of target.",
                function() return value("targettarget_enabled") end)
            barsTab:check("targettarget_skull", "Target of target: kill icon", "Kill icon on target of target.",
                function() return value("targettarget_enabled") end)
            barsTab:Finish()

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
            lookTab:button("Test overlays", "Preview for 10 s", function()
                if M.IsIceHUDLoaded() and M.IsRunning() then
                    M.StartPreview(10)
                else
                    BIT.Say(BIT.L("IceHUD is not running right now."))
                end
            end, "Shows sample overlays on IceHUD bars that have a unit for 10 seconds. Does not save anything.")
            lookTab:Finish()

            statusTab = addTab("Status")
            statusTab:note("Supported IceHUD bar settings: normal (not rotated) vertical bars with standard bottom-to-top fill. Bars with Rotate bar, inverse/expand/reverse fill or masked fill are skipped on purpose so predictions never draw on the wrong edge.", true)
            statusTab:note("If the separate addon IceHUD_DIDP_Bridge is enabled, this built-in integration stands down automatically so two overlays never draw on the same bar.", true)
            statusTab:note("Commands: /upt icehud opens this page, /upt icehud test shows sample overlays for 10 seconds, /upt icehud status prints the bar states in chat.", true)
            statusRow, statusText = statusTab:note("", false)
            statusTab:Finish()

            local reset = BIT.Looks.ResetButton(area, function()
                for k, v in pairs(DEFAULTS) do settings()[k] = BIT.DeepCopy(v) end
                changed()
            end)
            reset:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -10, 10)
            subTabs:Select(1)
            refreshControls()
            if type(M.Changed) == "function" then M.Changed() end
        end,
    })
end
