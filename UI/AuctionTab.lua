local _, ns = ...
local AuctionTab = {}
ns.AuctionTab = AuctionTab

local registered = false

function AuctionTab:Register()
  if registered then return end
  if Auctionator and Auctionator.Tabs and Auctionator.Tabs.Register then
    Auctionator.Tabs.Register({
      name = "AucTrends",
      textLabel = "Trends",
      tabTemplate = nil,
      tabHeader = "AucTrends",
      tabFrameName = "AucTrendsDummyTabFrame",
      tabOrder = 99,
    })
    registered = true
  end
end

function AuctionTab:HookRegisteredTab()
  local tab = _G["AuctionatorTabs_AucTrends"]
  if tab and not tab.aucTrendsHooked then
    tab.aucTrendsHooked = true
    tab:SetScript("OnClick", function()
      ns.MainFrame:Toggle()
    end)
    tab:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:ClearLines()
      GameTooltip:AddLine("|cffF92672Auc|r|cff66D9EFTrends|r")
      GameTooltip:AddLine("Open price trends & analytics overlay", 0.97, 0.97, 0.95)
      GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function()
      GameTooltip:Hide()
    end)
  end
end

function AuctionTab:OnAuctionHouseShow()
  self:Register()
  -- Wait for AuctionatorAHFrameMixin:OnShow to create AuctionatorTabs_AucTrends
  C_Timer.After(0, function()
    self:HookRegisteredTab()
  end)
  C_Timer.After(0.1, function()
    self:HookRegisteredTab()
  end)
end
