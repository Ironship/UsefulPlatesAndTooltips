-- UsefulPlatesAndTooltips: Supported Frames & Picker page (Core/Frames.lua + SABCompat).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
if not BIT or not BIT.Frames then return end

local Frames = BIT.Frames
local Reg = BIT.SettingsRegistry

local ROWS = {
  { key = "target", label = "Target health bar", kind = "bar",
    keywords = { "target", "health bar", "elvui", "shadowed", "unit frame", "pick", "custom frame" },
    tooltip = "For unit frame addons that replace Blizzard's target frame (ElvUI, Shadowed Unit Frames, ...). Target something, click Pick, then click its health bar; or type the frame's name (/fstack shows it), like ElvUF_Target.Health. For a bar that drains the other way, see Fill direction on the Marker tab. Empty: Blizzard's, or EllesmereUI's or X-Perl's when it shows its own. Shared with ShieldsInfo and HealPrediction. Plater replaces nameplates, not the screen target frame; its nameplate marker is handled separately." },
  { key = "icon", label = "Kill icon spot", kind = "anchor",
    keywords = { "kill icon", "skull", "portrait", "anchor", "spot", "pick" },
    tooltip = "Where the kill icon is centered (e.g. the custom frame's portrait). Empty: Blizzard's portrait, or EllesmereUI's; with a custom health bar and no spot the icon sits on that bar. Fine-tune with the offsets on the Kill icon tab." },
  { key = "focus", label = "Focus health bar", kind = "bar",
    keywords = { "focus", "health bar", "unit frame", "pick" },
    tooltip = "The same for the focus frame. Empty: Blizzard's, or EllesmereUI's when it shows its own." },
  { key = "player", label = "Player health bar", kind = "bar",
    keywords = { "player", "health bar", "unit frame", "pick", "shields", "heals" },
    tooltip = "The same for the player frame (used by ShieldsInfo and HealPrediction). Empty: Blizzard's, or EllesmereUI's when it shows its own." },
  { key = "plate", label = "Nameplate health bar", kind = "bar", noPick = true,
    keywords = { "nameplate", "plater", "platynator", "ellesmere", "health bar", "custom plate" },
    tooltip = "Most nameplate addons' bars are found automatically (Plater, EllesmereUI, Platynator, ...). If the marker does not show on yours, type the keys from Blizzard's nameplate to its bar, like unitFrame.healthBar. /dotinfo plates logs what each plate uses. Empty: automatic." },
}

local function tell(text) if BIT.Say then BIT.Say(text) end end

if BIT.RegisterTab then
  BIT.RegisterTab("Frames", {
    title = "Frames",
    summary = "Where another unit frame addon's health bars are, for every marker the addon draws.",
    plain = true,
  })
end

if Reg then
  Reg.RegisterPage({
    id = "system.frames",
    groupId = "system",
    title = "Supported Frames & Picker",
    subtitle = "Bind another unit frame or nameplate addon's health bars (ElvUI, DaylightUI, HydraUI, Plater, Platynator, EllesmereUI).",
    order = 1,
    plain = true,
    legacyTabName = "Frames",
    tabWords = { "frames" },
    resetLabel = "Reset frames",
    resetConfirm = "Clear all custom frame paths and return to automatic unit frame and nameplate detection?",
    onReset = function()
      local cleared = Frames.Reset()
      tell(cleared > 0
        and string.format(BIT.L("Frames reset: %d paths cleared, the addon finds the frames by itself again."), cleared)
        or BIT.L("Frames: no path was set, the addon already finds the frames by itself."))
    end,
  })

  Reg.RegisterSection({
    id = "custom_frames",
    pageId = "system.frames",
    title = "Custom Unit Frame & Nameplate Paths",
    order = 1,
    note = "Only for another unit frame addon (ElvUI, Shadowed Unit Frames, ...) or custom nameplates: tell the addon where its health bars are. Empty rows are automatic. The markers of DoTs, Cast, Shields and Heals use these.",
    keywords = { "frames", "picker", "elvui", "daylightui", "hydraui", "plater", "platynator", "ellesmere", "xperl" },
  })

  local opts = {}
  for i, spec in ipairs(ROWS) do
    local inlineBtn
    if not spec.noPick then
      inlineBtn = {
        text = "Pick",
        onClick = function(box, done)
          tell(spec.kind == "bar"
            and BIT.L("Click the health bar (you may need to move this window). Right-click cancels.")
            or BIT.L("Click where the kill icon should go (you may need to move this window). Right-click cancels."))
          Frames.StartPick(spec.kind, function(path)
            Frames.Set(spec.key, path)
            if box and box.SetText then box:SetText(path) end
            tell(string.format(BIT.L("Picked %s."), path))
            if done then done() end
          end)
        end,
      }
    end
    opts[#opts + 1] = {
      id = "frames." .. spec.key,
      pageId = "system.frames",
      sectionId = "custom_frames",
      order = i,
      type = "editbox",
      label = spec.label,
      tooltip = spec.tooltip,
      keywords = spec.keywords,
      inlineButton = inlineBtn,
      get = function() return Frames.Get(spec.key) end,
      set = function(val) Frames.Set(spec.key, val) end,
    }
  end
  Reg.RegisterOptions(opts)

  Reg.RegisterSection({
    id = "sab_compat",
    pageId = "system.frames",
    title = "Smooth Animated Bars",
    order = 2,
    hidden = function() return not (BIT.SABCompat and BIT.SABCompat.Loaded()) end,
    keywords = { "smooth animated bars", "sab", "integration", "compat" },
  })

  Reg.RegisterOptions({
    {
      id = "frames.sabPrefer",
      pageId = "system.frames",
      sectionId = "sab_compat",
      order = 1,
      type = "checkbox",
      label = "Let Smooth Animated Bars draw them",
      tooltip = "On: where Smooth Animated Bars already draws DoTs, heals, shields or mana cost, this addon hides its own copy of them there (kill icons, numbers and the rest stay). Off: this addon draws its own everywhere.",
      keywords = { "smooth animated bars", "sab", "overlap", "hide", "compat" },
      get = function() return BIT.SABCompat and BIT.SABCompat.Prefer() == "sab" or false end,
      set = function(on)
        if BIT.SABCompat then BIT.SABCompat.SetPrefer(on and "sab" or "ours") end
      end,
    },
    {
      id = "frames.sabStatus",
      pageId = "system.frames",
      sectionId = "sab_compat",
      order = 2,
      type = "note",
      getLabel = function()
        local SAB = BIT.SABCompat
        if not SAB then return "" end
        if SAB.Refresh then pcall(SAB.Refresh) end
        local list = SAB.Summary and SAB.Summary() or ""
        return list ~= "" and string.format(BIT.L("Smooth Animated Bars draws now: %s."), list)
          or BIT.L("Smooth Animated Bars draws none of these now.")
      end,
    },
  })
end
