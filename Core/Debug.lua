-- UsefulPlatesAndTooltips: Diagnostics & Debug page (Trace stack viewer + diagnostic command buttons).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
if not BIT then return end

local Reg = BIT.SettingsRegistry

local SECTIONS = {
  { id = "sdi", title = "SPELL NUMBERS (SPELLDAMAGEINFO)", rows = {
    { "/sdi status", "Print the current settings." },
    { "/sdi buttons", "Print what the number on each action button was made from." },
    { "/sdi where", "Read the frame under the mouse 4 seconds after the click." },
    { "/sdi misses", "List the spells on your bars that give no number." },
    { "/sdi misses clear", "Empty that list." },
    { "/sdi dump", "Save your spellbook's descriptions and how they were read." },
    { "/sdi dump all", "The same for every rank of every class. Takes up to a minute." },
    { "/sdi dump items", "Save the use texts of the items in your bags and on your bars." },
  } },
  { id = "dots", title = "DOTS (DOTINFO)", rows = {
    { "/dotinfo debug", "Switch the event trace in the chat window on or off." },
    { "/dotinfo check", "Check how your spells' descriptions are read." },
    { "/dotinfo ticks", "Open the tick viewer." },
    { "/dotinfo plates", "Print what can be read from the nameplates on screen." },
    { "/dotinfo skull", "Show the kill icon on the target portrait for 5 seconds." },
    { "/dotinfo exec", "Show what execute/finisher is watched and test its icon for 5 seconds." },
  } },
  { id = "cast", title = "CAST PREDICTION", rows = {
    { "/upt castprobe", "Print what the prediction can read right now." },
    { "/upt castpred census", "Print the talents the prediction knows about." },
  } },
  { id = "heal", title = "HEAL PREDICTION", rows = {
    { "/upt healprobe", "Print what the incoming-heal reading returns right now." },
    { "/upt healdebug target", "Print the heal-over-time reading for your target." },
  } },
  { id = "stats", title = "STATS AND BAG ARROWS (STATSINFO)", rows = {
    { "/upt probe", "Record what StatsInfo can read about your character." },
    { "/upt bagprobe", "Print whether the bag arrows are wired up." },
  } },
  { id = "ding", title = "POINTS AND SOUNDS (RESOURCEDING)", rows = {
    { "/rding probe", "Print what the full-bar decision rests on right now." },
    { "/rding test", "Play the selected sound." },
  } },
  { id = "range", title = "RANGE", rows = {
    { "/upt rangecheck", "Print the range reading for your target." },
    { "/upt hunterprobe", "Print the hunter range ladder's readings." },
  } },
  { id = "perf", title = "PERFORMANCE", rows = {
    { "/upt perf", "Print which parts of the addon used the most CPU time this session." },
    { "/upt perf slow", "Print the slowest single calls, with the memory each allocated." },
    { "/upt perf reset", "Start the counters over." },
  } },
  { id = "api", title = "FRAMES AND API", rows = {
    { "/upt frame", "Print which unit frames the markers are drawn on." },
    { "/upt api", "Print the addon API version and its parts." },
  } },
}

local SLASH_KEYS = { ["/sdi"] = "SPELLDAMAGEINFO", ["/dotinfo"] = "BITDOTINFO", ["/rding"] = "RESOURCEDING" }

local function handler(command)
  local slash, rest = command:match("^(%S+)%s*(.-)$")
  if slash == "/upt" then
    local word, args = rest:match("^(%S+)%s*(.-)$")
    local fn = word and BIT.commands and BIT.commands[word]
    if type(fn) == "function" then return fn, args end
    return nil
  end
  local key = SLASH_KEYS[slash]
  local fn = key and type(SlashCmdList) == "table" and SlashCmdList[key]
  if type(fn) == "function" then
    if slash == "/dotinfo" and rest == "ticks"
      and BIT.modules and BIT.modules.DoTInfo and BIT.modules.DoTInfo.Retail then return nil end
    return fn, rest
  end
  return nil
end

local function run(command)
  local fn, args = handler(command)
  if not fn then return end
  BIT.Say(command)
  local ok, err = pcall(fn, args)
  if not ok then BIT.Say(command .. ": " .. tostring(err)) end
end

if BIT.RegisterTab then
  BIT.RegisterTab("Debug", {
    title = "Debug",
    summary = "The diagnostic commands of every part, as buttons.",
    plain = true,
  })
end

if Reg then
  Reg.RegisterPage({
    id = "system.debug",
    groupId = "system",
    title = "Diagnostics & Debug",
    subtitle = "Inspect caught Lua errors / blocked actions and run diagnostic slash commands with one click.",
    order = 3,
    plain = true,
    legacyTabName = "Debug",
    tabWords = { "debug", "diagnostics" },
    testAction = {
      label = "Reload UI",
      tooltip = "Type /reload in chat to reload the interface and save dumps to disk.",
      run = function()
        if BIT.UI and type(BIT.UI.RequestReload) == "function" then
          BIT.UI.RequestReload(BIT.L("Type /reload in chat to reload the interface and save dumps to disk."))
        end
      end,
    },
  })

  Reg.RegisterSection({
    id = "traces",
    pageId = "system.debug",
    title = "Errors & Blocked Actions",
    order = 1,
    note = "Each button below runs the command written on it; the answer comes in the chat window. What the dump commands save is written to disk at logout or when you type /reload.",
    keywords = { "error", "trace", "stack", "taint", "blocked", "debug", "log" },
  })

  Reg.RegisterOption({
    id = "debug.traceViewer",
    pageId = "system.debug",
    sectionId = "traces",
    order = 1,
    type = "custom",
    label = "Addon error & blocked-action log",
    tooltip = "Copyable stack trace log of Lua errors and blocked actions mentioning this addon since the last reload.",
    keywords = { "error", "trace", "stack", "blocked action", "taint", "copy", "clear" },
    buildCustom = function(holder, width)
      local Trace = BIT.Trace
      if type(Trace) ~= "table" then return 20 end
      local UI = BIT.UI
      local TRACE_H = 160

      local bar = CreateFrame("Frame", nil, holder)
      bar:SetPoint("TOPLEFT", 0, 0)
      bar:SetPoint("TOPRIGHT", 0, 0)
      bar:SetHeight(24)

      local countText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      countText:SetPoint("LEFT", 2, 0)
      countText:SetTextColor(UI.COLOR.heading[1], UI.COLOR.heading[2], UI.COLOR.heading[3])

      local clearBtn = UI.Button(bar, BIT.L("Clear"), 74, function() Trace.Clear() end)
      clearBtn:SetHeight(20)
      clearBtn:SetPoint("RIGHT", 0, 0)
      local testBtn = UI.Button(bar, BIT.L("Test"), 74, function()
        error("trace test: this error was raised on purpose by the Debug tab")
      end)
      testBtn:SetHeight(20)
      testBtn:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)

      local box = UI.Card(holder, 0.96)
      box:SetPoint("TOPLEFT", 0, -28)
      box:SetPoint("TOPRIGHT", 0, -28)
      box:SetHeight(TRACE_H)
      local col = UI.ScrollColumn(box)
      col:SetPoint("TOPLEFT", 6, -6)
      col:SetPoint("BOTTOMRIGHT", -6, 6)
      local edit = CreateFrame("EditBox", nil, col.content)
      edit:SetPoint("TOPLEFT", 0, 0)
      edit:SetMultiLine(true)
      edit:SetAutoFocus(false)
      edit:SetFontObject("GameFontHighlightSmall")
      edit:SetWidth(math.max(120, width - 32))
      if type(edit.EnableMouseWheel) == "function" then edit:EnableMouseWheel(false) end

      local shown = ""
      local function fitEdit()
        local h = edit:GetHeight()
        col:Fit(math.max(TRACE_H - 12, type(h) == "number" and h + 8 or TRACE_H - 12))
      end
      local function refresh()
        local n = #Trace.entries
        countText:SetText(string.format(BIT.L("Errors and blocked actions of this addon (%d)"), n))
        shown = n > 0 and Trace.Text()
          or BIT.L("Nothing caught since the last reload. Lua errors and \"blocked action\" reports that name this addon appear here with their stack.")
        edit:SetText(shown)
        edit:SetCursorPosition(0)
        col.scroll:SetVerticalScroll(0)
        fitEdit()
      end
      edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput then self:SetText(shown) end
        fitEdit()
      end)
      edit:SetScript("OnSizeChanged", fitEdit)
      edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
      box:EnableMouse(true)
      box:SetScript("OnMouseDown", function() edit:SetFocus() end)
      Trace.OnChange(refresh)
      refresh()

      return TRACE_H + 34, function(w)
        edit:SetWidth(math.max(120, (w or width) - 32))
        refresh()
        return TRACE_H + 34
      end
    end,
  })

  for sIdx, section in ipairs(SECTIONS) do
    Reg.RegisterSection({
      id = "cmd_" .. section.id,
      pageId = "system.debug",
      title = section.title,
      order = 10 + sIdx,
      collapsible = true,
      collapsedByDefault = false,
      keywords = { "debug", "command", "slash", "probe", "dump", section.id },
      dynamicOptions = function()
        local out = {}
        for rIdx, row in ipairs(section.rows) do
          local cmd, desc = row[1], row[2]
          if handler(cmd) then
            out[#out + 1] = {
              id = "debug.cmd." .. section.id .. "." .. rIdx,
              pageId = "system.debug",
              sectionId = "cmd_" .. section.id,
              order = rIdx,
              type = "button",
              label = desc,
              buttonText = cmd,
              literalButton = true,
              tooltip = desc,
              keywords = { cmd, desc, "debug", "slash", section.id },
              onClick = function() run(cmd) end,
            }
          end
        end
        return out
      end,
    })
  end
end
