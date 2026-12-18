local ADDON_NAME, ns = ...

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")

local itemRefreshPending = false
eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
    ns.DB.Initialize()
    ns.AuctionTab:Register()
  elseif event == "PLAYER_LOGIN" then
    ns.DB.Initialize()
    ns.Utils.UpdateRealmOffset()
    ns.DB.CompactAllDatasets()
    ns.DB.HookAuctionator()
    ns.AuctionTab:Register()
    ns.MinimapButton:Create()
  elseif event == "AUCTION_HOUSE_SHOW" then
    ns.Utils.UpdateRealmOffset()
    ns.AuctionTab:OnAuctionHouseShow()
  elseif event == "GET_ITEM_INFO_RECEIVED" and arg1 and arg2 then
    if ns.Utils.WasItemRequested(arg1) then
      ns.Utils.InvalidateItemCache(arg1)
      if ns.MainFrame and ns.MainFrame.frame and ns.MainFrame.frame:IsShown() and not itemRefreshPending then
        itemRefreshPending = true
        C_Timer.After(0.5, function()
          itemRefreshPending = false
          if ns.MainFrame and ns.MainFrame.frame and ns.MainFrame.frame:IsShown() then
            ns.MainFrame:RenderItemRows()
          end
        end)
      end
    end
  elseif event == "BAG_UPDATE_DELAYED" then
    if ns.MainFrame and ns.MainFrame.frame and ns.MainFrame.frame:IsShown() and ns.MainFrame.activeListTab == "bags" then
      ns.MainFrame:RebuildItemList()
    end
  end
end)

SLASH_AUCTRENDS1 = "/trends"
SLASH_AUCTRENDS2 = "/auctrends"
SlashCmdList["AUCTRENDS"] = function(msg)
  local cmd = strtrim((msg or ""):lower())
  if cmd == "sim" or cmd == "simulate" then
    local dsKey, dbKey = ns.DB.SimulateTenderWolfMeat(AUCTRENDS_CONFIG.selectedDataset)
    print(string.format("|cffF92672Auc|r|cff66D9EFTrends|r: Simulated 3 months of data for |cffE6DB74Tender Wolf Meat|r in [%s].", dsKey))
    ns.MainFrame:Open()
    ns.MainFrame.selectedItemKey = dbKey
    ns.MainFrame:Refresh()
    return
  end
  ns.MainFrame:Toggle()
end
