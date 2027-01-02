-- UsefulPlatesAndTooltips: Profiles page (/upt profile).
-- Strictly Default / Character / Named profile management (copy, delete, reset).
-- Art Style, Visual Preset and the Module Matrix live on Overview & Quick Style.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
if not BIT or not BIT.Profiles then return end

local Profiles = BIT.Profiles
local Reg = BIT.SettingsRegistry

local function tell(text)
  if BIT.Say then BIT.Say(text) end
end

local function reloadNow(fallbackMessage)
  if BIT.UI and type(BIT.UI.RequestReload) == "function" then
    return BIT.UI.RequestReload(fallbackMessage)
  end
  if fallbackMessage then tell(fallbackMessage) end
  return false
end

local function labelForProfile(name)
  if name == Profiles.DEFAULT then return BIT.L("Default (shared)") end
  return name
end

local function confirmPopup(text, buttonText, onAccept)
  if BIT.UI and type(BIT.UI.Confirm) == "function" then
    BIT.UI.Confirm(BIT.L("Profiles"), text, buttonText, onAccept)
    return
  end
  onAccept()
end

local function fitButton(btn, minW)
  local fs = btn and type(btn.GetFontString) == "function" and btn:GetFontString() or nil
  local w = fs and type(fs.GetStringWidth) == "function" and fs:GetStringWidth() or 0
  btn:SetWidth(math.max(minW or 72, math.ceil(w) + 22))
  return btn
end

local copySource, deleteTarget

local function refreshChrome()
  if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
end

local function switchToProfile(chosen)
  if chosen == Profiles.Selected() then return end
  if chosen == Profiles.Active() then
    local ok = Profiles.Use(chosen)
    if ok and not Profiles.PendingReload() then
      refreshChrome()
      return
    end
  end
  local isNew = not Profiles.Exists(chosen)
  local prompt = isNew
    and string.format(BIT.L("Create a separate profile for %s (copying current settings)? Type /reload afterwards to apply."), chosen)
    or string.format(BIT.L("Switch this character to profile \"%s\"? Type /reload afterwards to apply."), labelForProfile(chosen))
  confirmPopup(prompt, BIT.L("Switch"), function()
    local ok, info = Profiles.Use(chosen, { create = true, copyFromCurrent = true })
    if not ok then
      tell(string.format(BIT.L("Could not switch profile (%s)."), tostring(info)))
      return
    end
    refreshChrome()
    reloadNow(string.format(BIT.L("Selected profile \"%s\". Use /reload to apply."), labelForProfile(chosen)))
  end)
end

if BIT.RegisterTab then
  BIT.RegisterTab("Profiles", {
    title = "Profiles",
    summary = "Separate settings and enabled modules per character, or shared across characters.",
    plain = true,
  })
end

if Reg then
  Reg.RegisterPage({
    id = "system.profiles",
    groupId = "system",
    title = "Profiles",
    subtitle = "Separate settings and enabled modules per character, or share the Default profile across characters.",
    order = 2,
    plain = true,
    legacyTabName = "Profiles",
    tabWords = { "profiles" },
    resetLabel = "Reset profile",
    resetConfirm = "Reset all settings in the selected profile to defaults? Type /reload afterwards to apply. Learned combat data is kept.",
    onReset = function()
      local target = Profiles.Selected()
      Profiles.Reset(target)
      -- Profiles.Reset replaces the profile table for non-Default profiles; notify art listeners
      -- instead of calling Art.Set onto the discarded old table.
      if target == Profiles.Active() and BIT.Art and type(BIT.Art.Get) == "function"
          and type(BIT.Art.Set) == "function" then
        pcall(BIT.Art.Set, BIT.Art.Get())
      end
      refreshChrome()
      reloadNow(string.format(BIT.L("Profile \"%s\" reset to defaults. Type /reload to apply."), labelForProfile(target)))
    end,
  })

  Reg.RegisterSection({
    id = "this_character",
    pageId = "system.profiles",
    title = "This Character",
    order = 1,
    note = "Profiles save which modules are enabled and all module settings (appearance, frames and options). Learned combat data and language are kept across profiles. Type /reload after switching profiles to apply.",
    keywords = { "profile", "character", "default", "shared", "switch" },
  })

  Reg.RegisterOptions({
    {
      id = "profiles.status",
      pageId = "system.profiles",
      sectionId = "this_character",
      order = 1,
      type = "note",
      getLabel = function()
        local charKey = Profiles.CharacterKey() or BIT.L("Unknown")
        local active, selected = Profiles.Active(), Profiles.Selected()
        local line1 = string.format(BIT.L("Character: %s"), charKey)
        local line2 = active ~= selected
          and string.format(BIT.L("Active: %s  ->  After reload: %s"), labelForProfile(active), labelForProfile(selected))
          or string.format(BIT.L("Active profile: %s"), labelForProfile(active))
        return line1 .. "   |   " .. line2
      end,
    },
    {
      id = "profiles.active",
      pageId = "system.profiles",
      sectionId = "this_character",
      order = 2,
      type = "dropdown",
      label = "Active profile",
      tooltip = "Which profile this character uses. Default is shared across characters; choose this character's name or create a named profile for separate settings and enabled modules.",
      keywords = { "active profile", "switch profile", "default", "character" },
      options = function()
        local charKey = Profiles.CharacterKey()
        local list, seenChar = {}, false
        for _, name in ipairs(Profiles.List()) do
          if name == charKey then seenChar = true end
          list[#list + 1] = { id = name, label = labelForProfile(name), literal = true }
        end
        if charKey and not seenChar then
          table.insert(list, 2, {
            id = charKey,
            label = string.format(BIT.L("%s (new character profile)"), charKey),
            literal = true,
          })
        end
        return list
      end,
      get = function() return Profiles.Selected() end,
      set = switchToProfile,
    },
    {
      id = "profiles.quickToggle",
      pageId = "system.profiles",
      sectionId = "this_character",
      order = 3,
      type = "button",
      label = "Character shortcut",
      literalButton = true,
      buttonText = function()
        local charKey = Profiles.CharacterKey()
        if not charKey then return BIT.L("Use separate profile for this character") end
        if Profiles.Selected() == charKey then
          return BIT.L("Switch back to Default (shared)")
        elseif Profiles.Exists(charKey) then
          return string.format(BIT.L("Use %s's profile"), charKey)
        end
        return BIT.L("Use separate profile for this character")
      end,
      hidden = function() return Profiles.CharacterKey() == nil end,
      tooltip = "One-click switch between the shared Default profile and this character's own profile.",
      keywords = { "separate profile", "character profile", "default", "switch" },
      onClick = function()
        local charKey = Profiles.CharacterKey()
        if not charKey then return end
        if Profiles.Selected() == charKey then
          switchToProfile(Profiles.DEFAULT)
        else
          switchToProfile(charKey)
        end
      end,
    },
    {
      id = "profiles.reload",
      pageId = "system.profiles",
      sectionId = "this_character",
      order = 4,
      type = "button",
      label = "Pending profile change",
      buttonText = "Reload UI",
      hidden = function() return not Profiles.PendingReload() end,
      tooltip = "Type /reload in chat to apply the selected profile.",
      keywords = { "reload", "pending", "profile" },
      onClick = function() reloadNow() end,
    },
  })

  Reg.RegisterSection({
    id = "manage_profiles",
    pageId = "system.profiles",
    title = "Manage Profiles",
    order = 2,
    keywords = { "new profile", "create", "copy", "delete", "manage", "blank" },
  })

  Reg.RegisterOptions({
    {
      id = "profiles.create",
      pageId = "system.profiles",
      sectionId = "manage_profiles",
      order = 1,
      type = "custom",
      label = "New profile",
      tooltip = "Create a named profile (e.g. Healer, Tank, Alt) copying current settings or starting blank, and switch this character to it.",
      keywords = { "new profile", "create profile", "copy current", "blank profile", "named" },
      buildCustom = function(holder, width)
        local UI = BIT.UI
        local labelW = math.min(245, math.max(170, math.floor(width * 0.46)))
        local lbl = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        lbl:SetPoint("LEFT", 4, 0)
        lbl:SetWidth(labelW - 10)
        lbl:SetJustifyH("LEFT")
        lbl:SetText(BIT.L("New profile"))

        local box = UI.EditBox(holder, 148, 22)
        box:SetPoint("LEFT", holder, "LEFT", labelW, 0)
        box:SetMaxLetters(48)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

        local function createAndSwitch(copyCurrent)
          local raw = Profiles.SanitizeName(box:GetText())
          if not raw then tell(BIT.L("Enter a profile name first.")) return end
          if Profiles.Exists(raw) then
            tell(string.format(BIT.L("A profile named \"%s\" already exists."), raw))
            return
          end
          local prompt = copyCurrent
            and string.format(BIT.L("Create profile \"%s\" (copying current settings) and switch this character to it? Type /reload afterwards to apply."), raw)
            or string.format(BIT.L("Create blank profile \"%s\" (defaults) and switch this character to it? Type /reload afterwards to apply."), raw)
          confirmPopup(prompt, BIT.L("Create"), function()
            local ok, err = Profiles.Use(raw, { create = true, copyFromCurrent = copyCurrent })
            if not ok then
              tell(string.format(BIT.L("Could not create profile (%s)."), tostring(err)))
              return
            end
            box:SetText("")
            refreshChrome()
            reloadNow(string.format(BIT.L("Selected profile \"%s\". Use /reload to apply."), raw))
          end)
        end

        local copyBtn = fitButton(UI.Button(holder, BIT.L("Copy current"), 96, function() createAndSwitch(true) end), 96)
        copyBtn:SetPoint("LEFT", box, "RIGHT", 6, 0)
        local blankBtn = fitButton(UI.Button(holder, BIT.L("Blank"), 62, function() createAndSwitch(false) end), 62)
        blankBtn:SetPoint("LEFT", copyBtn, "RIGHT", 6, 0)

        return 30, function(w)
          local lw = math.min(245, math.max(170, math.floor((w or width) * 0.46)))
          lbl:SetWidth(lw - 10)
          box:ClearAllPoints()
          box:SetPoint("LEFT", holder, "LEFT", lw, 0)
          local avail = math.max(80, (w or width) - lw - copyBtn:GetWidth() - blankBtn:GetWidth() - 18)
          box:SetWidth(math.min(180, avail))
          return 30
        end
      end,
    },
    {
      id = "profiles.copySource",
      pageId = "system.profiles",
      sectionId = "manage_profiles",
      order = 2,
      type = "dropdown",
      label = "Copy settings from",
      tooltip = "Choose a source profile to copy settings from into the selected profile (keeps learned combat data).",
      keywords = { "copy", "copy profile", "import", "duplicate" },
      options = function()
        local selected = Profiles.Selected()
        local list = {}
        for _, name in ipairs(Profiles.List()) do
          if name ~= selected then list[#list + 1] = { id = name, label = labelForProfile(name), literal = true } end
        end
        if #list == 0 then
          list[1] = { id = "", label = BIT.L("(no other profiles)"), literal = true }
        end
        return list
      end,
      disabled = function()
        local selected = Profiles.Selected()
        for _, name in ipairs(Profiles.List()) do if name ~= selected then return false end end
        return true
      end,
      get = function()
        local selected = Profiles.Selected()
        if copySource and copySource ~= selected and Profiles.Exists(copySource) then return copySource end
        for _, name in ipairs(Profiles.List()) do
          if name ~= selected then copySource = name; return name end
        end
        copySource = nil
        return ""
      end,
      set = function(chosen)
        if chosen ~= "" then copySource = chosen end
      end,
    },
    {
      id = "profiles.copyApply",
      pageId = "system.profiles",
      sectionId = "manage_profiles",
      order = 3,
      type = "button",
      indent = 1,
      label = "Apply copy",
      buttonText = "Copy",
      tooltip = "Overwrite this profile's settings with a copy from the chosen profile (keeps learned combat data).",
      keywords = { "copy", "overwrite", "profile" },
      disabled = function()
        return not copySource or not Profiles.Exists(copySource) or copySource == Profiles.Selected()
      end,
      onClick = function()
        if not copySource or not Profiles.Exists(copySource) or copySource == Profiles.Selected() then return end
        local src = copySource
        confirmPopup(
          string.format(BIT.L("Copy all settings from \"%s\" into \"%s\"? Type /reload afterwards to apply. Learned combat data is kept."),
            labelForProfile(src), labelForProfile(Profiles.Selected())),
          BIT.L("Copy"), function()
            local ok, err = Profiles.CopyFrom(src)
            if not ok then
              tell(string.format(BIT.L("Could not copy profile (%s)."), tostring(err)))
              return
            end
            refreshChrome()
            reloadNow(string.format(BIT.L("Copied settings from \"%s\" into \"%s\". Use /reload to apply."),
              labelForProfile(src), labelForProfile(Profiles.Selected())))
          end)
      end,
    },
    {
      id = "profiles.deleteTarget",
      pageId = "system.profiles",
      sectionId = "manage_profiles",
      order = 4,
      type = "dropdown",
      label = "Delete profile",
      tooltip = "Choose an unused profile to remove. Default and the active profile cannot be deleted.",
      keywords = { "delete", "remove", "profile" },
      options = function()
        local active, selected = Profiles.Active(), Profiles.Selected()
        local list = {}
        for _, name in ipairs(Profiles.List()) do
          if name ~= Profiles.DEFAULT and name ~= active and name ~= selected then
            list[#list + 1] = { id = name, label = name, literal = true }
          end
        end
        if #list == 0 then
          list[1] = { id = "", label = BIT.L("(none to delete)"), literal = true }
        end
        return list
      end,
      disabled = function()
        local active, selected = Profiles.Active(), Profiles.Selected()
        for _, name in ipairs(Profiles.List()) do
          if name ~= Profiles.DEFAULT and name ~= active and name ~= selected then return false end
        end
        return true
      end,
      get = function()
        local active, selected = Profiles.Active(), Profiles.Selected()
        if deleteTarget and deleteTarget ~= Profiles.DEFAULT and deleteTarget ~= active
            and deleteTarget ~= selected and Profiles.Exists(deleteTarget) then
          return deleteTarget
        end
        for _, name in ipairs(Profiles.List()) do
          if name ~= Profiles.DEFAULT and name ~= active and name ~= selected then
            deleteTarget = name
            return name
          end
        end
        deleteTarget = nil
        return ""
      end,
      set = function(chosen)
        if chosen ~= "" then deleteTarget = chosen end
      end,
    },
    {
      id = "profiles.deleteApply",
      pageId = "system.profiles",
      sectionId = "manage_profiles",
      order = 5,
      type = "button",
      indent = 1,
      label = "Remove selected profile",
      buttonText = "Delete",
      tooltip = "Permanently remove the selected unused profile. Characters using it fall back to Default.",
      keywords = { "delete", "remove", "profile" },
      disabled = function()
        local active, selected = Profiles.Active(), Profiles.Selected()
        return not deleteTarget or deleteTarget == Profiles.DEFAULT or deleteTarget == active
          or deleteTarget == selected or not Profiles.Exists(deleteTarget)
      end,
      onClick = function()
        if not deleteTarget or not Profiles.Exists(deleteTarget) then return end
        local victim = deleteTarget
        confirmPopup(
          string.format(BIT.L("Delete profile \"%s\"? Any character using it will fall back to Default."), victim),
          BIT.L("Delete"), function()
            local ok, err = Profiles.Delete(victim)
            if ok then
              deleteTarget = nil
              tell(string.format(BIT.L("Deleted profile \"%s\"."), victim))
              refreshChrome()
            else
              tell(string.format(BIT.L("Could not delete profile (%s)."), tostring(err)))
            end
          end)
      end,
    },
  })
end

-- /upt profile [list|char|default|use <name>|new <name>|copy <name>|delete <name>]
if BIT.RegisterCommand then
  BIT.RegisterCommand("profile", function(rest)
    local sub, arg = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    sub = (sub or ""):lower()
    if sub == "" then
      if BIT.OpenSettings then BIT.OpenSettings("Profiles") end
      return
    end
    if sub == "list" then
      local active, selected = Profiles.Active(), Profiles.Selected()
      local parts = {}
      for _, name in ipairs(Profiles.List()) do
        local tag = (name == active and " [active]" or "") .. (name ~= active and name == selected and " [after reload]" or "")
        parts[#parts + 1] = name .. tag
      end
      tell(string.format(BIT.L("Profiles: %s"), table.concat(parts, ", ")))
      return
    elseif sub == "char" then
      local charKey = Profiles.CharacterKey()
      if not charKey then tell(BIT.L("Character name is unavailable.")) return end
      local ok, reason = Profiles.Use(charKey, { create = true, copyFromCurrent = true })
      if not ok then
        tell(string.format(BIT.L("Could not switch profile (%s)."), tostring(reason)))
        return
      end
      if not Profiles.PendingReload() then
        tell(string.format(BIT.L("Profile \"%s\" is already active."), charKey))
      elseif reason then
        tell(string.format(BIT.L("Created and selected profile \"%s\" (copied from current). Use /reload to apply."), charKey))
      else
        tell(string.format(BIT.L("Selected profile \"%s\". Use /reload to apply."), charKey))
      end
      refreshChrome()
      return
    elseif sub == "default" then
      local ok, reason = Profiles.Use(Profiles.DEFAULT)
      if not ok then
        tell(string.format(BIT.L("Could not switch profile (%s)."), tostring(reason)))
        return
      end
      if not Profiles.PendingReload() then
        tell(BIT.L("The shared Default profile is already active."))
      else
        tell(BIT.L("Selected the shared Default profile. Use /reload to apply."))
      end
      refreshChrome()
      return
    elseif sub == "use" and arg ~= "" then
      local ok, err = Profiles.Use(arg)
      if ok then
        tell(string.format(BIT.L("Selected profile \"%s\". Use /reload to apply."), Profiles.Selected()))
        refreshChrome()
      else
        tell(string.format(BIT.L("Could not switch profile (%s)."), tostring(err)))
      end
      return
    elseif sub == "new" and arg ~= "" then
      local clean = Profiles.SanitizeName(arg)
      if not clean then tell(BIT.L("Enter a profile name first.")) return end
      if Profiles.Exists(clean) then
        tell(string.format(BIT.L("A profile named \"%s\" already exists."), clean))
        return
      end
      local ok, err = Profiles.Use(clean, { create = true, copyFromCurrent = true })
      if ok then
        tell(string.format(BIT.L("Created and selected profile \"%s\" (copied from current). Use /reload to apply."), Profiles.Selected()))
        refreshChrome()
      else
        tell(string.format(BIT.L("Could not create profile (%s)."), tostring(err)))
      end
      return
    elseif sub == "copy" and arg ~= "" then
      local clean = Profiles.SanitizeName(arg)
      local ok, err = Profiles.CopyFrom(arg)
      if ok then
        tell(string.format(BIT.L("Copied settings from \"%s\" into \"%s\". Use /reload to apply."), clean or arg, Profiles.Selected()))
        refreshChrome()
      else
        tell(string.format(BIT.L("Could not copy profile (%s)."), tostring(err)))
      end
      return
    elseif sub == "delete" and arg ~= "" then
      local ok, err = Profiles.Delete(arg)
      if ok then
        tell(string.format(BIT.L("Deleted profile \"%s\"."), Profiles.SanitizeName(arg) or arg))
        refreshChrome()
      else
        tell(string.format(BIT.L("Could not delete profile (%s)."), tostring(err)))
      end
      return
    end
    tell(BIT.L("/upt profile opens Profiles; /upt profile list|char|default|use <name>|new <name>|copy <name>|delete <name>"))
  end)
end
