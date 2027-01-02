-- UsefulPlatesAndTooltips: shared UI widgets and column layout helpers (BIT.UI).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Plain frames only (no secure templates, no protected calls), so every settings tab and dialog
-- built from these widgets opens safely in combat and stays taint-free in Gamepad Mode.

local _, BIT = ...
local SCROLL_BAR_WIDTH = 16

---------------------------------------------------------------------------------------------
-- Widgets shared by the modules of the core (StatsInfo, Range)
---------------------------------------------------------------------------------------------

local UI = BIT.UI or {} -- Appearance.lua (loaded before this file) may have added members
BIT.UI = UI

-- Native Blizzard frame/buttons, black inset surfaces, gold headings and white text.
local TEX_DIR = "Interface\\AddOns\\UsefulPlatesAndTooltips\\Core\\Textures\\"
UI.MEDIA = {
  rounded = TEX_DIR .. "Rounded",
  border1 = TEX_DIR .. "RoundedBorder1",
  border2 = TEX_DIR .. "RoundedBorder2",
}
UI.COLOR = {
  edge = { 0.35, 0.35, 0.35, 1 },
  text = { 1, 1, 1, 1 },
  muted = { 0.63, 0.63, 0.63, 1 },
  heading = { 1, 0.82, 0, 1 },
  track = { 0.08, 0.08, 0.08, 1 },
  divider = { 1, 0.82, 0, 0.18 },
}

-- The settings' colours: the game's own black, grey, gold and white.
UI.SURFACE = {
  panelBg     = { 0.00, 0.00, 0.00, 0.45 }, -- sidebar, preview dock
  cardBg      = { 0.10, 0.10, 0.10, 0.50 }, -- section box
  headerBg    = { 0.00, 0.00, 0.00, 0.45 }, -- page header
  border      = { 0.50, 0.50, 0.50, 1.00 }, -- tint of the tooltip border
  borderSoft  = { 1.00, 0.82, 0.00, 0.18 }, -- divider inside a box
  greenOn     = { 0.10, 1.00, 0.10, 1.00 },
  hoverRow    = { 1.00, 1.00, 1.00, 0.05 },
}

-- Sliders are made without the backdrop template.
local function canBackdrop(frame)
  if type(frame.SetBackdrop) == "function" then return true end
  if type(Mixin) ~= "function" or type(BackdropTemplateMixin) ~= "table" then return false end
  Mixin(frame, BackdropTemplateMixin)
  if type(frame.OnBackdropSizeChanged) == "function" then frame:HookScript("OnSizeChanged", frame.OnBackdropSizeChanged) end
  return true
end

-- Black inset panels, matching the game's tooltip/settings furniture.
function UI.Backdrop(frame, shade, alpha, thick)
  if type(frame) ~= "table" then return end
  if type(frame.SetBackdrop) == "function" then
    frame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16,
      edgeSize = thick and 16 or 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    frame:SetBackdropColor(0, 0, 0, alpha or 1)
    frame:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
  end
end

-- The game's dialog box: black marble in the thick silver border.
function UI.DialogBackdrop(frame)
  if type(frame) ~= "table" or type(frame.SetBackdrop) ~= "function" then return end
  frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32,
    edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
  frame:SetBackdropColor(1, 1, 1, 1)
  frame:SetBackdropBorderColor(1, 1, 1, 1)
end

-- A movable window as the old Interface Options had it: the dialog box with its title on a plaque over the top edge.
-- Its border takes 12 px on every side and the plaque the first 28 px of the middle.
function UI.ClassicWindow(name, title)
  local frame = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  UI.DialogBackdrop(frame)

  local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  text:SetPoint("TOP", 0, -2)
  frame.titleText = text
  local plaque = {}
  if type(frame.CreateTexture) == "function" then
    for i, spec in ipairs({ { 0.31, 0.67 }, { 0.21, 0.31 }, { 0.67, 0.77 } }) do
      local tex = frame:CreateTexture(nil, "ARTWORK")
      tex:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
      tex:SetTexCoord(spec[1], spec[2], 0, 0.63)
      tex:SetSize(30, 40)
      plaque[i] = tex
    end
    plaque[1]:SetPoint("TOP", 0, 12)
    plaque[2]:SetPoint("RIGHT", plaque[1], "LEFT")
    plaque[3]:SetPoint("LEFT", plaque[1], "RIGHT")
  end
  function frame:SetTitle(value)
    text:SetText(value or "")
    if not plaque[1] then return end
    local w = text:GetStringWidth()
    plaque[1]:SetWidth(math.max(80, (type(w) == "number" and math.ceil(w) or 120) + 10))
  end
  frame:SetTitle(title)

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  frame.CloseButton = close
  return frame, close
end

-- Keep UIPanelButtonTemplate's native art and its own hover/pressed/disabled states.
function UI.SkinButton(button, opts)
  if type(button) ~= "table" then return button end
  button:SetNormalFontObject("GameFontNormal")
  button:SetHighlightFontObject("GameFontHighlight")
  button:SetDisabledFontObject("GameFontDisable")
  return button
end

-- The game's own slider: the grooved track and the silver handle.
function UI.SkinSlider(slider, thickness, vertical)
  if type(slider) ~= "table" then return slider end
  if not vertical and canBackdrop(slider) then
    slider:SetHeight(17)
    slider:SetBackdrop({ bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
      edgeFile = "Interface\\Buttons\\UI-SliderBar-Border", tile = true, tileSize = 8, edgeSize = 8,
      insets = { left = 3, right = 3, top = 6, bottom = 6 } })
    local thumb = slider:GetThumbTexture()
    if type(thumb) == "table" and thumb.SetSize then thumb:SetSize(32, 32) end
    return slider
  end
  local track = slider.skinTrack
  if type(track) ~= "table" then
    track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetTexture(UI.MEDIA.rounded)
    slider.skinTrack = track
  end
  local size = thickness or 6
  track:ClearAllPoints()
  if vertical then
    track:SetPoint("TOP", 0, 0)
    track:SetPoint("BOTTOM", 0, 0)
    track:SetWidth(size)
  else
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    track:SetHeight(size)
  end
  local c = UI.COLOR.track
  track:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
  local thumb = type(slider.GetThumbTexture) == "function" and slider:GetThumbTexture() or nil
  if type(thumb) == "table" and type(thumb.SetVertexColor) == "function" then
    pcall(thumb.SetVertexColor, thumb, 1, 1, 1, 1)
  end
  return slider
end

-- The same checkbox art as the game's own options.
function UI.SkinCheck(box)
  if type(box) ~= "table" then return box end
  box:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
  box:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
  box:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
  box:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
  return box
end

-- The soft glow the game's drop-down menus and lists put on the row under the mouse.
function UI.RowHighlight(frame)
  if type(frame) ~= "table" then return end
  local tex = frame:CreateTexture(nil, "HIGHLIGHT")
  tex:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
  tex:SetBlendMode("ADD")
  tex:SetAllPoints()
  return tex
end

-- The game's drop-down box on a plain button: the framed field and the round gold arrow at its right end.
function UI.DropdownArt(button)
  local file = "Interface\\Glues\\CharacterCreate\\CharacterCreate-LabelFrame"
  -- The field sits in the middle of 64 px tall art with 16 px of nothing at either end.
  local left = button:CreateTexture(nil, "BACKGROUND")
  left:SetTexture(file)
  left:SetTexCoord(0, 0.1953125, 0, 1)
  left:SetSize(25, 64)
  left:SetPoint("LEFT", -16, -2)
  local right = button:CreateTexture(nil, "BACKGROUND")
  right:SetTexture(file)
  right:SetTexCoord(0.8046875, 1, 0, 1)
  right:SetSize(25, 64)
  right:SetPoint("RIGHT", 16, -2)
  local middle = button:CreateTexture(nil, "BACKGROUND")
  middle:SetTexture(file)
  middle:SetTexCoord(0.1953125, 0.8046875, 0, 1)
  middle:SetHeight(64)
  middle:SetPoint("LEFT", left, "RIGHT")
  middle:SetPoint("RIGHT", right, "LEFT")

  local arrow = button:CreateTexture(nil, "OVERLAY")
  arrow:SetSize(24, 24)
  arrow:SetPoint("RIGHT", 0, 0)
  arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  local glow = button:CreateTexture(nil, "HIGHLIGHT")
  glow:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
  glow:SetBlendMode("ADD")
  glow:SetAllPoints(arrow)
  button:HookScript("OnMouseDown", function() arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down") end)
  button:HookScript("OnMouseUp", function() arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up") end)
  button.arrow = arrow
  return arrow
end

-- The game's text field, in three pieces.
function UI.InputArt(box)
  local file = "Interface\\Common\\Common-Input-Border"
  local function piece(l, r)
    local tex = box:CreateTexture(nil, "BACKGROUND")
    tex:SetTexture(file)
    tex:SetTexCoord(l, r, 0, 0.625)
    return tex
  end
  local left, middle, right = piece(0, 0.0625), piece(0.0625, 0.9375), piece(0.9375, 1)
  left:SetWidth(8)
  left:SetPoint("TOPLEFT")
  left:SetPoint("BOTTOMLEFT")
  right:SetWidth(8)
  right:SetPoint("TOPRIGHT")
  right:SetPoint("BOTTOMRIGHT")
  middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
  middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
end

-- A rounded 1px or 2px outline on an existing frame (palette swatches, gamepad focus).
function UI.RoundBorder(frame, color, layer, thick)
  if type(frame) ~= "table" then return end
  local c = color or UI.COLOR.edge
  local tex = frame:CreateTexture(nil, layer or "OVERLAY")
  tex:SetTexture(thick and UI.MEDIA.border2 or UI.MEDIA.border1)
  if type(tex.SetTextureSliceMargins) == "function" and type(Enum) == "table" and Enum.UITextureSliceMode then
    pcall(tex.SetTextureSliceMargins, tex, 5, 5, 5, 5)
    pcall(tex.SetTextureSliceMode, tex, Enum.UITextureSliceMode.Stretched)
  end
  tex:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
  tex:SetAllPoints()
  return tex
end

-- One single-line text input style across every tab: the game's text field, small highlight font.
function UI.EditBox(parent, width, height)
  local box = CreateFrame("EditBox", nil, parent)
  box:SetSize(width or 160, height or 22)
  UI.InputArt(box)
  box:SetFontObject("GameFontHighlightSmall")
  box:SetTextInsets(6, 6, 0, 0)
  box:SetAutoFocus(false)
  return box
end

-- Standard two-column module tab geometry shared by every module in the /upt hub.
UI.TAB_WIDTH = 840
UI.TAB_HEIGHT = 560
UI.TAB_TOP = 44
UI.PREVIEW_WIDTH = 290

-- Consistent "Live preview" (or "Settings") title and gold divider rule at y = -34.
-- When mounted inside the redesigned Settings preview dock (which already draws its own header strip),
-- returns hidden placeholders so titles are never duplicated.
function UI.PreviewHeader(pane, text, side)
  if type(pane) == "table" and pane._inPreviewDock then
    local stub = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    stub:SetPoint("TOPLEFT", pane, "TOPLEFT", side or 12, -4)
    stub:Hide()
    local rule = pane:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", pane, "TOPLEFT", 8, -4)
    rule:Hide()
    return stub, rule
  end
  local title = pane:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", pane, "TOPLEFT", side or 12, -12)
  title:SetText(BIT.L(text or "Live preview"))
  local rule = pane:CreateTexture(nil, "ARTWORK")
  local d = UI.COLOR.divider
  rule:SetColorTexture(d[1], d[2], d[3], d[4])
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", pane, "TOPLEFT", 8, -34)
  rule:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -8, -34)
  return title, rule
end

-- Consistent bottom preview hint pinned to the card floor with a subtle gold divider rule above it.
function UI.PreviewHint(pane, text, side)
  local pad = side or 12
  local hint = pane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", pad, 12)
  hint:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -pad, 12)
  hint:SetJustifyH("LEFT")
  if text and text ~= "" then hint:SetText(BIT.L(text)) end
  local rule = pane:CreateTexture(nil, "ARTWORK")
  local d = UI.COLOR.divider
  rule:SetColorTexture(d[1], d[2], d[3], d[4])
  rule:SetHeight(1)
  rule:SetPoint("BOTTOMLEFT", hint, "TOPLEFT", 0, 8)
  rule:SetPoint("RIGHT", pane, "RIGHT", -pad, 0)
  return hint, rule
end

-- Consistent top-strip summary text above the two columns of a module tab.
function UI.TabSummary(parent, text, rightAnchor)
  local note = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  note:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -6)
  if rightAnchor then
    note:SetPoint("RIGHT", rightAnchor, "LEFT", -12, 0)
  else
    note:SetPoint("RIGHT", parent, "RIGHT", -12, 0)
  end
  note:SetJustifyH("LEFT")
  if text and text ~= "" then note:SetText(text) end
  return note
end

-- A drop-down button matching BIT.Looks.Rows.Choice.
function UI.DropdownButton(parent, width, onClick)
  local button = CreateFrame("Button", nil, parent)
  button:SetSize(width or 200, 24)
  UI.DropdownArt(button)
  local label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", 8, 0)
  label:SetPoint("RIGHT", -26, 0)
  label:SetJustifyH("LEFT")
  label:SetWordWrap(false)
  button.label = label
  function button:SetLabel(text) label:SetText(text or "") end
  if onClick then button:SetScript("OnClick", onClick) end
  return button
end

-- The selected top tab lifts its native label and upper rim out of the content.
function UI.SkinTabButton(button, label, onClick)
  if type(button) ~= "table" or type(label) ~= "table" then return button end
  button.selectedTextY, button.deselectedTextY = -10, -6
  if not button.uptRaisedTab then
    for _, key in ipairs({ "LeftActive", "MiddleActive", "RightActive" }) do
      local texture = button[key]
      if type(texture) == "table" then texture:SetHeight(texture:GetHeight() + 3) end
    end
    button.uptRaisedTab = true
  end
  if type(onClick) == "function" then button:SetScript("OnClick", onClick) end
  local function paint(selected, hover)
    local C = UI.COLOR
    if selected and type(PanelTemplates_SelectTab) == "function" then PanelTemplates_SelectTab(button)
    elseif not selected and type(PanelTemplates_DeselectTab) == "function" then PanelTemplates_DeselectTab(button) end
    if type(label.SetTextColor) == "function" then
      local color = (selected or hover) and C.text or C.heading
      label:SetTextColor(color[1], color[2], color[3])
    end
  end
  button.tabPaint = paint
  button:HookScript("OnEnter", function() paint(button.tabOn, true) end)
  button:HookScript("OnLeave", function() paint(button.tabOn, false) end)
  paint(false, false)
  return button
end

function UI.TabSelected(button, selected)
  if type(button) ~= "table" or type(button.tabPaint) ~= "function" then return end
  button.tabOn = selected and true or false
  pcall(button.tabPaint, button.tabOn, false)
end

function UI.Button(parent, text, width, onClick)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, 22)
  button:SetText(text)
  button:SetScript("OnClick", onClick)
  return UI.SkinButton(button)
end

-- Auto-sized panel button: widens when a translation exceeds minWidth instead of clipping text.
function UI.FitButton(parent, text, minWidth, onClick)
  local button = UI.Button(parent, text, minWidth or 80, onClick)
  local fs = type(button.GetFontString) == "function" and button:GetFontString() or nil
  local w = fs and type(fs.GetStringWidth) == "function" and fs:GetStringWidth() or 0
  if type(w) == "number" then button:SetWidth(math.max(minWidth or 80, math.ceil(w) + 20)) end
  return button
end

-- True while Blizzard's native Gamepad UI is active (C_InputInterfaceStyle, not C_GamePad).
-- Opening Blizzard-managed frames (StaticPopup, ColorPickerFrame) from addon code in Gamepad Mode
-- taints FrameControlsManager / InputBindingManager and later blocks SetPreferredGamepadInteractTarget.
function UI.IsGamepadMode()
  return type(C_InputInterfaceStyle) == "table" and type(Enum) == "table"
    and type(Enum.InputDeviceInterfaceType) == "table"
    and type(C_InputInterfaceStyle.GetCurrentStyle) == "function"
    and C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad
    or false
end

-- Safe reload notification: C_UI.Reload() (ReloadUI) is a protected function on Forever and Retail 12.x
-- and fires ADDON_ACTION_BLOCKED whenever invoked from insecure addon code. Never call it directly;
-- instead refresh the settings chrome and tell the player to run /reload in chat.
function UI.RequestReload(fallbackMessage)
  if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
  if BIT.Say then
    local msg = (type(fallbackMessage) == "string" and fallbackMessage ~= "") and fallbackMessage
      or BIT.L("Changes saved. Type /reload to apply.")
    BIT.Say(msg)
  end
  return false
end

-- Escape closes an addon frame without inserting into Blizzard's UISpecialFrames (which taints
-- CloseSpecialWindows() for Blizzard panels closed in the same pass). Out of combat only:
-- SetPropagateKeyboardInput is protected in combat, so keyboard capture turns off while fighting.
function UI.CloseOnEscape(frame, onEscape, onKey)
  if type(frame) ~= "table" or type(frame.EnableKeyboard) ~= "function" then return end
  local inCombat = BIT.InCombat
  local function syncKeys()
    if inCombat() then
      pcall(frame.EnableKeyboard, frame, false)
    elseif frame:IsShown() then
      pcall(frame.EnableKeyboard, frame, true)
      if type(frame.SetPropagateKeyboardInput) == "function" then
        pcall(frame.SetPropagateKeyboardInput, frame, true)
      end
    end
  end
  frame:HookScript("OnShow", syncKeys)
  frame:HookScript("OnHide", function()
    if not inCombat() then pcall(frame.EnableKeyboard, frame, false) end
  end)
  frame:HookScript("OnKeyDown", function(self, key)
    if inCombat() then return end
    if type(onKey) == "function" and onKey(self, key) then
      if type(self.SetPropagateKeyboardInput) == "function" then self:SetPropagateKeyboardInput(false) end
      return
    end
    if key == "ESCAPE" then
      if type(GetCurrentKeyBoardFocus) == "function" and GetCurrentKeyBoardFocus() then
        if type(self.SetPropagateKeyboardInput) == "function" then self:SetPropagateKeyboardInput(true) end
        return
      end
      if type(self.SetPropagateKeyboardInput) == "function" then self:SetPropagateKeyboardInput(false) end
      if type(onEscape) == "function" then onEscape(self) else self:Hide() end
    elseif type(self.SetPropagateKeyboardInput) == "function" then
      self:SetPropagateKeyboardInput(true)
    end
  end)
  local watcher = CreateFrame("Frame", nil, frame)
  pcall(watcher.RegisterEvent, watcher, "PLAYER_REGEN_DISABLED")
  pcall(watcher.RegisterEvent, watcher, "PLAYER_REGEN_ENABLED")
  watcher:SetScript("OnEvent", syncKeys)
  syncKeys()
end

-- Taint-free modal confirmation dialog matching /upt's style: avoids Blizzard's StaticPopup_Show,
-- whose GamepadPopupHandler hooks taint FrameControlsManager and InputBindingManager in Gamepad Mode.
local confirmDialog
function UI.Confirm(title, message, acceptLabel, onAccept)
  if not confirmDialog then
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(100)
    local shade = catcher:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints()
    shade:SetColorTexture(0, 0, 0, 0.45)
    catcher:Hide()

    local box = CreateFrame("Frame", "UsefulPlatesAndTooltipsConfirm", catcher, BackdropTemplateMixin and "BackdropTemplate" or nil)
    box:SetSize(380, 140)
    box:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    box:SetFrameStrata("FULLSCREEN_DIALOG")
    box:SetFrameLevel(105)
    box:EnableMouse(true)
    box:SetClampedToScreen(true)
    UI.DialogBackdrop(box)

    local heading = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    heading:SetPoint("TOPLEFT", 18, -18)
    heading:SetPoint("RIGHT", -16, 0)
    heading:SetJustifyH("LEFT")
    heading:SetTextColor(UI.COLOR.heading[1], UI.COLOR.heading[2], UI.COLOR.heading[3])

    local rule = box:CreateTexture(nil, "ARTWORK")
    local d = UI.COLOR.divider
    rule:SetColorTexture(d[1], d[2], d[3], d[4])
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", 14, -37)
    rule:SetPoint("TOPRIGHT", -14, -37)

    local body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", 18, -46)
    body:SetWidth(344)
    body:SetJustifyH("LEFT")
    body:SetWordWrap(true)

    local function dismiss()
      box.pendingAccept = nil
      box:Hide()
      catcher:Hide()
    end
    catcher:SetScript("OnClick", dismiss)

    local cancelBtn = UI.FitButton(box, CANCEL or BIT.L("Cancel"), 92, dismiss)
    cancelBtn:SetPoint("BOTTOMRIGHT", -18, 18)

    local acceptBtn = UI.FitButton(box, OKAY or BIT.L("Confirm"), 100, function()
      local fn = box.pendingAccept
      dismiss()
      if type(fn) == "function" then fn() end
    end)
    acceptBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -8, 0)

    UI.CloseOnEscape(box, dismiss)
    if BIT.GamePadUI then
      BIT.GamePadUI.Attach(box, function(self, key)
        if key == "PAD2" then dismiss(); return true end
        if key == "PADLSHOULDER" or key == "PADRSHOULDER" then return true end
        return BIT.GamePadUI.Navigate(self, key)
      end)
    end

    confirmDialog = {
      catcher = catcher, box = box, heading = heading, body = body,
      acceptBtn = acceptBtn, cancelBtn = cancelBtn, dismiss = dismiss,
    }
  end
  local dlg = confirmDialog
  dlg.heading:SetText(title or "DoesItDiePlus")
  dlg.body:SetText(message or "")
  local acceptText = acceptLabel or OKAY or BIT.L("Confirm")
  dlg.acceptBtn:SetText(acceptText)
  local fs = type(dlg.acceptBtn.GetFontString) == "function" and dlg.acceptBtn:GetFontString() or nil
  local w = fs and type(fs.GetStringWidth) == "function" and fs:GetStringWidth() or 0
  dlg.acceptBtn:SetWidth(math.max(96, (type(w) == "number" and math.ceil(w) or 0) + 22))
  local bodyH = type(dlg.body.GetStringHeight) == "function" and dlg.body:GetStringHeight() or 36
  dlg.box:SetHeight(math.max(132, 46 + (type(bodyH) == "number" and math.ceil(bodyH) or 36) + 56))
  dlg.box.pendingAccept = onAccept
  dlg.catcher:Show()
  dlg.box:Show()
  return dlg.box
end

-- A plain window of the addon. Returns it, true (its title bar needs no room of its own below 32 px) and the close button.
function UI.NativeWindow(name, title, width, height)
  local frame, close = UI.ClassicWindow(name, title)
  frame:Hide()
  frame:SetSize(width, height)
  frame:SetFrameStrata("DIALOG")
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  -- UIPanelCloseButton's template OnClick goes through HideUIPanel, which does nothing in combat.
  close:SetScript("OnClick", function() frame:Hide() end)
  return frame, true, close
end

-- Native list rows participate in SettingsPanel's gamepad focus; canvas controls do not.
function UI.RegisterSettingsLauncher(title, tooltip, onClick)
  if type(Settings) ~= "table" or type(Settings.RegisterVerticalLayoutCategory) ~= "function"
      or type(Settings.RegisterInitializer) ~= "function"
      or type(Settings.RegisterAddOnCategory) ~= "function"
      or type(CreateSettingsButtonInitializer) ~= "function" then return false end
  local category = Settings.RegisterVerticalLayoutCategory(title)
  -- addSearchTags false: with true, the Blizzard function writes the row's searchTags while it runs
  -- under this addon's taint, and the settings search (SettingsPanel:FindInitializersMatchingSearchText)
  -- reads them for every category: the rest of that search ran tainted by us, so the Social tab's
  -- C_Discord.IsUserOAuthed() was refused as a forbidden action (issue #72, the Discord button then
  -- read "sign in"). Blizzard's own launcher buttons pass false for the same reason.
  local initializer = CreateSettingsButtonInitializer(title, BIT.L("Open settings"), onClick, tooltip, false)
  Settings.RegisterInitializer(category, initializer)
  Settings.RegisterAddOnCategory(category)
  return true
end

-- A check box with its label to the right. get() and set(value) read and write the setting. The label and the tooltip are
-- English texts (BIT.L translates them); `translated` says the label is shown as it is (it was composed from a template).
function UI.Check(parent, labelText, get, set, tooltip, translated)
  local box = CreateFrame("CheckButton", nil, parent)
  box:SetSize(24, 24)
  UI.SkinCheck(box)
  local shown = translated and labelText or BIT.L(labelText)
  box.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  box.label:SetPoint("LEFT", box, "RIGHT", 4, 0)
  box.label:SetText(shown)
  if tooltip then
    box:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(shown, 1, 0.82, 0)
      GameTooltip:AddLine(BIT.L(tooltip), 1, 1, 1, true)
      GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  function box:Refresh() self:SetChecked(get() and true or false) end
  box:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
  box:Refresh()
  return box
end

---------------------------------------------------------------------------------------------
-- Column layout helpers shared by the module tabs
---------------------------------------------------------------------------------------------

-- A width for a sub-tab button that keeps the art of its neighbours from overlapping (the
-- art needs about 64 px whatever the label is).
UI.TAB_GAP = 4
function UI.TabWidth(text)
  local w = type(text) == "table" and type(text.GetStringWidth) == "function" and text:GetStringWidth() or 48
  if type(w) ~= "number" then w = 48 end
  return math.max(64, math.ceil(w) + 20)
end

-- Grow a row to fit its wrapped label. The label is centred vertically in the row, so a
-- two-line label no longer runs into the rows above and below it.
function UI.FitRow(row, minHeight)
  local label = type(row) == "table" and row.label or nil
  if type(label) ~= "table" or type(label.GetStringHeight) ~= "function" then return end
  local h = label:GetStringHeight()
  if type(h) ~= "number" then return end
  row:SetHeight(math.max(minHeight or 26, math.ceil(h) + 8))
end

-- A section header: small gold caps and a hairline to the column's right edge. It is a frame,
-- so a column can anchor it on both sides and the rule has a right end.
function UI.Header(parent, text)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(20)
  row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  row.label:SetPoint("LEFT", 0, 0)
  row.label:SetText(BIT.L(text))
  local heading = UI.COLOR.heading
  row.label:SetTextColor(heading[1], heading[2], heading[3])
  local rule = row:CreateTexture(nil, "ARTWORK")
  local c = UI.COLOR.divider
  rule:SetColorTexture(c[1], c[2], c[3], c[4])
  rule:SetHeight(1)
  rule:SetPoint("LEFT", row.label, "RIGHT", 8, 0)
  rule:SetPoint("RIGHT", row, "RIGHT", 0, 0)
  return row
end

-- A wrapped muted paragraph of a fixed width. Its height is measured, so the next row can be
-- placed below it instead of at a guessed offset.
function UI.Note(parent, text, width)
  local row = CreateFrame("Frame", nil, parent)
  row.text = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  row.text:SetPoint("TOPLEFT", 0, 0)
  row.text:SetWidth(width)
  row.text:SetJustifyH("LEFT")
  row.text:SetWordWrap(true)
  row.text:SetText(BIT.L(text))
  local h = row.text:GetStringHeight()
  row:SetSize(width, math.max(14, type(h) == "number" and math.ceil(h) or 14))
  return row
end

-- Place a row in a column of its parent, inset 6 on both sides, and return the next y. A check
-- box keeps its own size (its label runs to its right): stretching it across the column would
-- stretch its art and push the label out of view. Every other row spans the column.
function UI.PlaceRow(row, y, height)
  local parent = row:GetParent()
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -y)
  if not (type(row.IsObjectType) == "function" and row:IsObjectType("CheckButton")) then
    row:SetPoint("RIGHT", parent, "RIGHT", -6, 0)
  end
  return y + (height or 26)
end

-- A vertically scrolling column. The holder is what a tab shows and hides; the rows go in
-- holder.content, and holder:Fit(height) sets how tall they are. The slider and the wheel move
-- the same offset, and the slider hides while everything fits.
-- opts.thin: a narrow scroll bar without arrows for docked side panels.
function UI.ScrollColumn(parent, opts)
  opts = opts or {}
  local thin = opts.thin == true
  local sbWidth = thin and 10 or SCROLL_BAR_WIDTH
  local arrowH = thin and 0 or 16
  local holder = CreateFrame("Frame", nil, parent)
  local scroll = CreateFrame("ScrollFrame", nil, holder)
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", thin and -2 or (-sbWidth - 2), 0)
  scroll:EnableMouseWheel(true)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)

  local bar = CreateFrame("Slider", nil, holder)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(sbWidth)
  bar:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -arrowH)
  bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, arrowH)
  bar:SetMinMaxValues(0, 1)
  bar:SetValue(1)
  local groove = bar:CreateTexture(nil, "BACKGROUND")
  groove:SetAllPoints()
  groove:SetColorTexture(0, 0, 0, 0.4)
  bar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
  local knob = type(bar.GetThumbTexture) == "function" and bar:GetThumbTexture() or nil
  if type(knob) == "table" then
    if knob.SetSize then knob:SetSize(thin and 12 or 18, thin and 18 or 24) end
    if knob.SetTexCoord then knob:SetTexCoord(0.20, 0.80, 0.125, 0.875) end
  end

  local function offset()
    local v = scroll:GetVerticalScroll()
    return type(v) == "number" and v or 0
  end
  local function maxScroll()
    return math.max(0, (content:GetHeight() or 0) - (scroll:GetHeight() or 0))
  end
  local function sync()
    local max = maxScroll()
    bar._sync = true
    bar:SetMinMaxValues(0, math.max(max, 0.001))
    bar:SetShown(max > 0)
    if thin then
      scroll:SetPoint("BOTTOMRIGHT", max > 0 and -11 or 0, 0)
    end
    if offset() > max then scroll:SetVerticalScroll(max) end
    bar:SetValue(max - math.min(offset(), max))
    bar._sync = false
  end
  local function fitWidth()
    local w = type(scroll.GetWidth) == "function" and scroll:GetWidth() or 0
    if type(w) == "number" and w > 0 then content:SetWidth(w) end
  end
  local function move(px)
    scroll:SetVerticalScroll(math.min(math.max(offset() + px, 0), maxScroll()))
    sync()
  end
  scroll:SetScript("OnMouseWheel", function(_, delta) move(-(delta or 0) * 24) end)
  if not thin then
    for _, dir in ipairs({ "Up", "Down" }) do
      local arrow = CreateFrame("Button", nil, bar)
      arrow.gamepadSkip = true
      arrow:SetSize(18, 16)
      if dir == "Up" then arrow:SetPoint("BOTTOM", bar, "TOP") else arrow:SetPoint("TOP", bar, "BOTTOM") end
      local art = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
      arrow:SetNormalTexture(art .. "Up")
      arrow:SetPushedTexture(art .. "Down")
      arrow:SetHighlightTexture(art .. "Highlight", "ADD")
      for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture" }) do
        local tex = type(arrow[get]) == "function" and arrow[get](arrow) or nil
        if type(tex) == "table" and tex.SetTexCoord then tex:SetTexCoord(0.20, 0.80, 0.25, 0.75) end
      end
      arrow:SetScript("OnClick", function() move(dir == "Up" and -60 or 60) end)
    end
  end
  scroll:SetScript("OnSizeChanged", function(_, width)
    if type(width) == "number" and width > 0 then content:SetWidth(width) else fitWidth() end
    sync()
  end)
  holder:SetScript("OnShow", function()
    fitWidth()
    sync()
  end)
  bar:SetScript("OnValueChanged", function(_, value)
    if bar._sync or type(value) ~= "number" then return end
    local max = maxScroll()
    scroll:SetVerticalScroll(math.min(math.max(max - value, 0), max))
  end)
  holder.scroll, holder.content, holder.bar = scroll, content, bar
  scroll.syncScroll = sync
  function holder:Fit(height)
    fitWidth()
    content:SetHeight(math.max(1, height))
    sync()
  end
  return holder
end


-- Place a gold section header with a hairline in a vertical column, returning the next y.
function UI.PlaceSection(parent, y, title)
  if y > 0 then y = y + 8 end
  return UI.PlaceRow(UI.Header(parent, title), y, 28)
end

-- Place a wrapped muted note paragraph in a vertical column, returning the next y.
function UI.PlaceNote(parent, y, text, width)
  local note = UI.Note(parent, text, width or 470)
  return UI.PlaceRow(note, y + 4, note:GetHeight() + 10)
end

-- Standard two-column module settings layout: left preview `pane` + right settings `area`
-- (with tooltip backdrops unless `opts.paneBackdrop == false`) and a gold `divider` under
-- the right-hand sub-tab strip (set `opts.divider = false` to omit).
function UI.SplitPane(parent, previewWidth, opts)
  opts = opts or {}
  local top = opts.top or UI.TAB_TOP or 44
  local tmpl = BackdropTemplateMixin and "BackdropTemplate" or nil
  local pane = CreateFrame("Frame", nil, parent, tmpl)
  pane:SetPoint("TOPLEFT", 10, -top)
  pane:SetPoint("BOTTOMLEFT", 10, 10)
  pane:SetWidth(previewWidth)
  if opts.paneBackdrop ~= false then UI.Backdrop(pane, 0.09) end

  local area = CreateFrame("Frame", nil, parent, tmpl)
  area:SetPoint("TOPLEFT", pane, "TOPRIGHT", 10, 0)
  area:SetPoint("BOTTOMRIGHT", -10, 10)
  UI.Backdrop(area, 0.09)

  local divider
  if opts.divider ~= false then
    local y = opts.dividerY or -34
    divider = area:CreateTexture(nil, "ARTWORK")
    local dc = UI.COLOR.divider
    divider:SetColorTexture(dc[1], dc[2], dc[3], dc[4])
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", 8, y)
    divider:SetPoint("TOPRIGHT", -8, y)
  end
  return pane, area, divider
end

-- Shared sub-tab strip + scroll columns inside a module's right-hand settings area.
-- opts: { topInset, bottomInset, tabHeight, perRow, list, onSelect, getResetButton }
-- Returns a host:
--   host:Add(label, tabOpts) -> tab { name, button, column, scroll, content, inner, keys, y, :Header(text), :Gap(n), :Finish() }
--   host:Select(tabOrIndex)
--   host:Active()
function UI.SubTabs(area, opts)
  opts = opts or {}
  local topInset = opts.topInset or 40
  local bottomInset = opts.bottomInset or 40
  local tabHeight = opts.tabHeight or 26
  local perRow = opts.perRow
  local tabs = opts.list or {}
  local host = { tabs = tabs }

  function host:Select(tab)
    if type(tab) == "number" then tab = tabs[tab] end
    if not tab then return end
    self.active = tab
    for _, other in ipairs(tabs) do
      local selected = other == tab
      other.column:SetShown(selected)
      UI.TabSelected(other.button, selected)
      if other.footer then other.footer:SetShown(selected) end
    end
    local resetBtn = opts.getResetButton and opts.getResetButton() or opts.resetButton
    if resetBtn then resetBtn:SetShown(not tab.hasOwnReset) end
    if opts.onSelect then opts.onSelect(tab) end
  end

  function host:Active()
    return self.active
  end

  function host:Add(label, tabOpts)
    tabOpts = tabOpts or {}
    local tab = { name = label, keys = {}, y = 0 }
    local column = UI.ScrollColumn(area)
    column:SetPoint("TOPLEFT", area, "TOPLEFT", 6, -topInset)
    column:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -6, bottomInset)
    column:Hide()
    tab.column, tab.scroll, tab.content, tab.inner = column, column.scroll, column.content, column.content

    local button = CreateFrame("Button", nil, area, "PanelTopTabButtonTemplate")
    button:SetText(tabOpts.raw and label or BIT.L(label))
    button.text = button:GetFontString()
    button.caption = button.text
    button:SetSize(UI.TabWidth(button.text), tabHeight)
    button.text:SetPoint("CENTER")
    UI.SkinTabButton(button, button.text)
    local previous = tabs[#tabs]
    if previous and (not perRow or (#tabs % perRow ~= 0)) then
      button:SetPoint("LEFT", previous.button, "RIGHT", UI.TAB_GAP, 0)
    else
      local row = perRow and math.floor(#tabs / perRow) or 0
      button:SetPoint("TOPLEFT", area, "TOPLEFT", 8, -8 - row * tabHeight)
    end
    button:SetScript("OnClick", function() host:Select(tab) end)
    tab.button = button

    function tab:Header(text)
      if self.y > 0 then self.y = self.y + 8 end
      local row = UI.Header(self.content, text)
      row:SetPoint("TOPLEFT", self.content, "TOPLEFT", 6, -self.y)
      row:SetPoint("RIGHT", self.content, "RIGHT", -6, 0)
      self.y = self.y + 24
      return row
    end
    function tab:Gap(n) self.y = self.y + (n or 8) end
    function tab:Finish() self.column:Fit(math.max(self.y + 12, 1)) end

    tabs[#tabs + 1] = tab
    return tab
  end

  return host
end

---------------------------------------------------------------------------------------------
-- Declarative settings UI helpers: cards, escape stripping, search input, highlight flash
---------------------------------------------------------------------------------------------

-- Strip WoW color, texture, atlas and link escape codes for plain-text search indexing.
function UI.StripEscapes(text)
  if type(text) ~= "string" then return "" end
  local s = text
  s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|r", "")
  s = s:gsub("|T.-|t", " ")
  s = s:gsub("|A.-|a", " ")
  s = s:gsub("|H.-|h", "")
  s = s:gsub("|h", "")
  s = s:gsub("|n", " ")
  s = s:gsub("%s+", " ")
  return BIT.Trim and BIT.Trim(s) or (s:match("^%s*(.-)%s*$") or "")
end

-- A box of the settings: dark, in the game's thin tooltip border.
function UI.HairlineCard(parent, opts)
  opts = opts or {}
  local bg, edge = opts.bg or UI.SURFACE.cardBg, opts.border or UI.SURFACE.border
  local card = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  if type(card.SetBackdrop) == "function" then
    card:SetBackdrop({ bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    card:SetBackdropColor(bg[1], bg[2], bg[3], opts.alpha or bg[4] or 0.5)
    card:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1)
  end
  return card
end

function UI.Card(parent, alpha, opts)
  local o = opts and BIT.DeepCopy(opts) or {}
  if alpha ~= nil and o.alpha == nil then o.alpha = alpha end
  return UI.HairlineCard(parent, o)
end

-- Crisp circular status dot using Blizzard's built-in indicator textures.
function UI.StatusDot(parent, size)
  local tex = parent:CreateTexture(nil, "ARTWORK")
  tex:SetSize(size or 9, size or 9)
  tex:SetTexture("Interface\\Common\\Indicator-Gray")
  function tex:SetState(state)
    if state == "on" then
      self:SetTexture("Interface\\Common\\Indicator-Green")
      self:SetVertexColor(1, 1, 1, 1)
    elseif state == "pending" or state == "warn" then
      self:SetTexture("Interface\\Common\\Indicator-Yellow")
      self:SetVertexColor(1, 1, 1, 1)
    else
      self:SetTexture("Interface\\Common\\Indicator-Gray")
      self:SetVertexColor(0.85, 0.88, 0.94, 0.85)
    end
  end
  return tex
end

-- The plus and minus of the game's lists.
function UI.Chevron(parent, size)
  local tex = parent:CreateTexture(nil, "OVERLAY")
  tex:SetSize(size or 14, size or 14)
  function tex:SetExpanded(open)
    self:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
  end
  tex:SetExpanded(true)
  return tex
end

-- The settings' button: the game's red one, or with opts.caret its drop-down box. :SetKind("active") keeps it lit.
function UI.FlatButton(parent, text, width, onClick, opts)
  opts = opts or {}
  local caret = opts.caret == true
  local btn = CreateFrame("Button", nil, parent, not caret and "UIPanelButtonTemplate" or nil)
  btn:SetSize(width or 92, opts.height or 22)
  local label
  if caret then
    UI.DropdownArt(btn)
    label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", 8, 0)
    label:SetPoint("RIGHT", -26, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    label:SetText(text or "")
    function btn:SetText(t) label:SetText(t or "") end
    function btn:GetText() return label:GetText() or "" end
    function btn:GetFontString() return label end
  else
    btn:SetNormalFontObject("GameFontNormalSmall")
    btn:SetHighlightFontObject("GameFontHighlightSmall")
    btn:SetDisabledFontObject("GameFontDisableSmall")
    btn:SetText(text or "")
    label = type(btn.GetFontString) == "function" and btn:GetFontString() or nil
  end
  btn.label = label
  function btn:SetLabel(t) self:SetText(t or "") end
  function btn:SetKind(kind)
    if caret then return end
    local on = kind == "active"
    self:SetNormalFontObject(on and "GameFontHighlightSmall" or "GameFontNormalSmall")
    if on and self.LockHighlight then self:LockHighlight()
    elseif not on and self.UnlockHighlight then self:UnlockHighlight() end
  end
  function btn:Fit(minW, maxW)
    local fs = self:GetFontString()
    local tw = fs and (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0
    local w = math.max(minW or 54, (type(tw) == "number" and math.ceil(tw) or 0) + (caret and 38 or 24))
    if maxW and w > maxW then w = maxW end
    self:SetWidth(w)
    return self
  end
  if onClick then btn:SetScript("OnClick", onClick) end
  btn:SetKind(opts.kind)
  return btn
end

-- An on/off switch without a label of its own (page headers, the Overview's module list): the game's check box.
function UI.TogglePill(parent, onClick)
  local box = CreateFrame("CheckButton", nil, parent)
  box:SetSize(24, 24)
  UI.SkinCheck(box)
  box:SetScript("OnClick", function(self)
    if type(onClick) == "function" then onClick(self, self:GetChecked() and true or false) end
  end)
  return box
end

-- Brief gold highlight border on a target row/card after jumping from Search Results.
local flashFrame, flashTarget, flashRemaining, flashDuration
function UI.FlashHighlight(target, duration)
  if type(target) ~= "table" then return end
  if not flashFrame then
    flashFrame = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    flashFrame:EnableMouse(false)
    local hasNineSlice = type(Enum) == "table" and Enum.UITextureSliceMode ~= nil
    if hasNineSlice and UI.RoundBorder then
      UI.RoundBorder(flashFrame, { 1, 0.84, 0.15, 1 }, "OVERLAY", true)
    elseif type(flashFrame.SetBackdrop) == "function" then
      flashFrame:SetBackdrop({ edgeFile = BIT.WHITE or "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
      flashFrame:SetBackdropBorderColor(1, 0.84, 0.15, 1)
    end
    local fill = flashFrame:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(1, 0.82, 0.1, 0.16)
    flashFrame:Hide()
    flashFrame:SetScript("OnUpdate", function(self, elapsed)
      if not flashTarget or (flashTarget.IsVisible and not flashTarget:IsVisible()) then
        self:Hide()
        flashTarget = nil
        return
      end
      flashRemaining = (flashRemaining or 0) - (elapsed or 0)
      if flashRemaining <= 0 then
        self:Hide()
        flashTarget = nil
        return
      end
      local ratio = math.min(1, flashRemaining / math.max(0.1, flashDuration or 1.5))
      local pulse = 0.65 + 0.35 * math.sin(flashRemaining * 10)
      self:SetAlpha(ratio * pulse)
    end)
  end
  flashTarget = target
  flashDuration = tonumber(duration) or 1.5
  flashRemaining = flashDuration
  flashFrame:SetParent(target)
  flashFrame:ClearAllPoints()
  flashFrame:SetPoint("TOPLEFT", target, "TOPLEFT", -2, 2)
  flashFrame:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 2, -2)
  if type(target.GetFrameLevel) == "function" and type(flashFrame.SetFrameLevel) == "function" then
    flashFrame:SetFrameLevel((target:GetFrameLevel() or 1) + 8)
  end
  flashFrame:SetAlpha(1)
  flashFrame:Show()
end

-- Global search input with Blizzard magnifying-glass icon, Ctrl+F hint, clear button & debounce.
function UI.SearchBox(parent, width, opts)
  opts = opts or {}
  local debounce = tonumber(opts.debounce) or 0.12
  local box = CreateFrame("EditBox", nil, parent)
  box:SetSize(width or 320, opts.height or 22)
  UI.InputArt(box)
  box:SetFontObject("GameFontHighlightSmall")
  box:SetTextInsets(24, 52, 0, 0)
  box:SetAutoFocus(false)
  box:SetMaxLetters(80)

  local glyph = box:CreateTexture(nil, "OVERLAY")
  glyph:SetSize(13, 13)
  glyph:SetPoint("LEFT", box, "LEFT", 7, 0)
  glyph:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
  glyph:SetVertexColor(0.6, 0.6, 0.6, 1)

  local placeholder = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  placeholder:SetPoint("LEFT", box, "LEFT", 24, 0)
  placeholder:SetPoint("RIGHT", box, "RIGHT", -52, 0)
  placeholder:SetJustifyH("LEFT")
  placeholder:SetWordWrap(false)
  placeholder:SetText(BIT.L(opts.placeholder or "Search all settings..."))

  local keycap = CreateFrame("Frame", nil, box)
  keycap:SetSize(40, 16)
  keycap:SetPoint("RIGHT", box, "RIGHT", -6, 0)
  keycap.text = keycap:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  keycap.text:SetPoint("CENTER", 0, 0)
  keycap.text:SetText("Ctrl+F")

  local clearBtn = CreateFrame("Button", nil, box)
  clearBtn:SetSize(18, 18)
  clearBtn:SetPoint("RIGHT", box, "RIGHT", -4, 0)
  clearBtn.icon = clearBtn:CreateTexture(nil, "OVERLAY")
  clearBtn.icon:SetSize(14, 14)
  clearBtn.icon:SetPoint("CENTER", 0, 0)
  clearBtn.icon:SetTexture("Interface\\Buttons\\UI-StopButton")
  clearBtn.icon:SetVertexColor(0.8, 0.8, 0.8, 0.9)
  clearBtn:Hide()

  local pending = nil
  local lastEmitted = ""
  local syncing = false

  local function updateChrome()
    local text = box:GetText() or ""
    local empty = text == ""
    local focused = type(box.HasFocus) == "function" and box:HasFocus()
    placeholder:SetShown(empty and not focused)
    clearBtn:SetShown(not empty)
    keycap:SetShown(empty and not focused)
    box:SetTextInsets(24, empty and 52 or 26, 0, 0)
  end

  local function emitNow()
    pending = nil
    box:SetScript("OnUpdate", nil)
    local q = box:GetText() or ""
    if q ~= lastEmitted then
      lastEmitted = q
      if type(opts.onSearch) == "function" then opts.onSearch(q) end
    end
  end

  local function scheduleEmit()
    if debounce <= 0 then emitNow(); return end
    pending = debounce
    box:SetScript("OnUpdate", function(_, elapsed)
      if not pending then box:SetScript("OnUpdate", nil); return end
      pending = pending - (elapsed or 0)
      if pending <= 0 then emitNow() end
    end)
  end

  clearBtn:SetScript("OnClick", function()
    box:ClearQuery()
    if type(opts.onClear) == "function" then opts.onClear() end
  end)

  box:SetScript("OnTextChanged", function(_, userInput)
    updateChrome()
    if syncing then return end
    if userInput == false then return end
    scheduleEmit()
  end)
  box:SetScript("OnEditFocusGained", updateChrome)
  box:SetScript("OnEditFocusLost", updateChrome)
  box:SetScript("OnEnterPressed", function(self)
    emitNow()
    self:ClearFocus()
    if type(opts.onSubmit) == "function" then opts.onSubmit(self:GetText() or "") end
  end)
  box:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    updateChrome()
  end)

  function box:GetQuery()
    return self:GetText() or ""
  end

  function box:SetQuery(text, immediate)
    syncing = true
    self:SetText(text or "")
    syncing = false
    updateChrome()
    if immediate then
      pending = nil
      self:SetScript("OnUpdate", nil)
      lastEmitted = text or ""
      if type(opts.onSearch) == "function" then opts.onSearch(lastEmitted) end
    else
      scheduleEmit()
    end
  end

  function box:ClearQuery()
    self:SetQuery("", true)
    if type(self.HasFocus) == "function" and self:HasFocus() then self:ClearFocus() end
    updateChrome()
  end

  function box:FocusSearch()
    self:SetFocus()
    if type(self.HighlightText) == "function" then self:HighlightText() end
    updateChrome()
  end

  box.clearButton = clearBtn
  box.placeholder = placeholder
  updateChrome()
  return box
end
