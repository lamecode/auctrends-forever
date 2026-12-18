local _, ns = ...
local MinimapButton = {}
ns.MinimapButton = MinimapButton

local RADIUS = 80

local function UpdatePosition(btn)
  local angle = math.rad(AUCTRENDS_CONFIG.minimapAngle or 225)
  local x = math.cos(angle) * RADIUS
  local y = math.sin(angle) * RADIUS
  btn:ClearAllPoints()
  btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function MinimapButton:Create()
  if self.button then return self.button end

  local btn = CreateFrame("Button", "AucTrendsMinimapButton", Minimap)
  btn:SetSize(32, 32)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel(8)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local overlay = btn:CreateTexture(nil, "OVERLAY")
  overlay:SetSize(53, 53)
  overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  overlay:SetPoint("TOPLEFT")

  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetPoint("CENTER")

  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetTexture("Interface\\AddOns\\AucTrends\\trend.png")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  icon:SetPoint("CENTER")

  btn:SetScript("OnClick", function()
    ns.MainFrame:Toggle()
  end)

  btn:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      cx, cy = cx / scale, cy / scale
      local angle = math.deg(math.atan2(cy - my, cx - mx))
      AUCTRENDS_CONFIG.minimapAngle = angle
      UpdatePosition(self)
    end)
  end)

  btn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
  end)

  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("|cffF92672Auc|r|cff66D9EFTrends|r")
    GameTooltip:AddLine("Click to open Auction Trends", 0.97, 0.97, 0.95)
    GameTooltip:AddLine("Drag to move | /trends", 0.46, 0.44, 0.37)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  self.button = btn
  UpdatePosition(btn)
  self:UpdateVisibility()
  return btn
end

function MinimapButton:UpdateVisibility()
  if not self.button then return end
  if AUCTRENDS_CONFIG.minimapHidden then
    self.button:Hide()
  else
    self.button:Show()
  end
end
