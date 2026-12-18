local _, ns = ...
local Theme = {}
ns.Theme = Theme

local Colors = ns.Colors

local SOLID_BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8X8",
  edgeFile = "Interface\\Buttons\\WHITE8X8",
  tile = false,
  tileSize = 0,
  edgeSize = 1,
  insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

function Theme.ApplyBackdrop(frame, bgColor, borderColor)
  if not frame.SetBackdrop and Mixin and BackdropTemplateMixin then
    Mixin(frame, BackdropTemplateMixin)
  end
  if frame.SetBackdrop then
    frame:SetBackdrop(SOLID_BACKDROP)
    local bg = bgColor or Colors.bg
    local bd = borderColor or Colors.border
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4] or 1)
  end
end

function Theme.CreateText(parent, size, color, justifyH)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetFont(STANDARD_TEXT_FONT, size or 12, "")
  local c = color or Colors.text
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  if justifyH then
    fs:SetJustifyH(justifyH)
  end
  return fs
end

function Theme.CreateButton(parent, text, width, height, accentColor)
  local btn = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  btn:SetSize(width or 100, height or 26)
  Theme.ApplyBackdrop(btn, Colors.surface, Colors.border)

  local label = Theme.CreateText(btn, 12, Colors.text, "CENTER")
  label:SetPoint("CENTER")
  label:SetText(text or "")
  btn.label = label
  btn.accentColor = accentColor or Colors.cyan
  btn.isSelected = false

  local function UpdateVisual(hovered)
    if btn.isSelected then
      btn:SetBackdropColor(btn.accentColor[1] * 0.28, btn.accentColor[2] * 0.28, btn.accentColor[3] * 0.28, 1)
      btn:SetBackdropBorderColor(btn.accentColor[1], btn.accentColor[2], btn.accentColor[3], 1)
      label:SetTextColor(btn.accentColor[1], btn.accentColor[2], btn.accentColor[3], 1)
    elseif hovered then
      btn:SetBackdropColor(Colors.surfaceHover[1], Colors.surfaceHover[2], Colors.surfaceHover[3], 1)
      btn:SetBackdropBorderColor(btn.accentColor[1], btn.accentColor[2], btn.accentColor[3], 0.8)
      label:SetTextColor(Colors.text[1], Colors.text[2], Colors.text[3], 1)
    else
      btn:SetBackdropColor(Colors.surface[1], Colors.surface[2], Colors.surface[3], 1)
      btn:SetBackdropBorderColor(Colors.border[1], Colors.border[2], Colors.border[3], 1)
      label:SetTextColor(Colors.text[1], Colors.text[2], Colors.text[3], 1)
    end
  end

  btn.SetSelected = function(self, selected)
    self.isSelected = selected and true or false
    UpdateVisual(false)
  end

  btn:SetScript("OnEnter", function() UpdateVisual(true) end)
  btn:SetScript("OnLeave", function() UpdateVisual(false) end)

  return btn
end

function Theme.CreateEditBox(parent, width, height, placeholder)
  local box = CreateFrame("EditBox", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  box:SetSize(width or 180, height or 26)
  box:SetAutoFocus(false)
  box:SetFont(STANDARD_TEXT_FONT, 12, "")
  box:SetTextColor(Colors.text[1], Colors.text[2], Colors.text[3], 1)
  box:SetTextInsets(8, 8, 0, 0)
  Theme.ApplyBackdrop(box, Colors.bgDark, Colors.border)

  local ph = Theme.CreateText(box, 12, Colors.muted, "LEFT")
  ph:SetPoint("LEFT", 8, 0)
  ph:SetText(placeholder or "")
  box.placeholder = ph

  box:SetScript("OnTextChanged", function(self)
    if self:GetText() == "" then
      ph:Show()
    else
      ph:Hide()
    end
  end)
  box:SetScript("OnEditFocusGained", function(self)
    self:SetBackdropBorderColor(Colors.cyan[1], Colors.cyan[2], Colors.cyan[3], 1)
  end)
  box:SetScript("OnEditFocusLost", function(self)
    self:SetBackdropBorderColor(Colors.border[1], Colors.border[2], Colors.border[3], 1)
  end)
  box:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
  end)

  return box
end

function Theme.CreateCheckBox(parent, labelText)
  local cb = CreateFrame("CheckButton", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  cb:SetSize(18, 18)
  Theme.ApplyBackdrop(cb, Colors.bgDark, Colors.border)

  local check = cb:CreateTexture(nil, "OVERLAY")
  check:SetTexture("Interface\\Buttons\\WHITE8X8")
  check:SetVertexColor(Colors.green[1], Colors.green[2], Colors.green[3], 1)
  check:SetPoint("TOPLEFT", 3, -3)
  check:SetPoint("BOTTOMRIGHT", -3, 3)
  check:Hide()
  cb.checkTex = check

  local label = Theme.CreateText(cb, 12, Colors.text, "LEFT")
  label:SetPoint("LEFT", cb, "RIGHT", 8, 0)
  label:SetText(labelText or "")
  cb.label = label

  local oldSetChecked = cb.SetChecked
  cb.SetChecked = function(self, checked)
    oldSetChecked(self, checked)
    if checked then
      check:Show()
      self:SetBackdropBorderColor(Colors.green[1], Colors.green[2], Colors.green[3], 1)
    else
      check:Hide()
      self:SetBackdropBorderColor(Colors.border[1], Colors.border[2], Colors.border[3], 1)
    end
  end

  cb:HookScript("OnClick", function(self)
    self:SetChecked(self:GetChecked())
  end)

  return cb
end
