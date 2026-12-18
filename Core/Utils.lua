local _, ns = ...
local Utils = {}
ns.Utils = Utils

local cachedRealmOffset = nil

-- Safe C_Item / global item API wrappers for 1.60.1 compatibility
function Utils.GetItemInfo(item)
  if C_Item and C_Item.GetItemInfo then
    return C_Item.GetItemInfo(item)
  elseif GetItemInfo then
    return GetItemInfo(item)
  end
  return nil
end

function Utils.GetItemInfoInstant(item)
  if C_Item and C_Item.GetItemInfoInstant then
    return C_Item.GetItemInfoInstant(item)
  elseif GetItemInfoInstant then
    return GetItemInfoInstant(item)
  end
  return nil
end

-- Extract numeric itemID from an Auctionator dbKey or itemLink
function Utils.GetItemIDFromKey(dbKey)
  if not dbKey then return nil end
  if type(dbKey) == "number" then return dbKey end

  -- Auctionator keys can be "12345", "g:12345", "p:12345", or "12345:..."
  local direct = tonumber(dbKey)
  if direct then return direct end

  local num = dbKey:match("^[gp]:(%d+)") or dbKey:match("^(%d+):") or dbKey:match("item:(%d+)")
  if num then
    return tonumber(num)
  end
  return nil
end

-- Convert an itemLink or itemID into a canonical Auctionator-compatible dbKey
function Utils.NormalizeDBKey(itemLinkOrID)
  if not itemLinkOrID then return nil end
  if type(itemLinkOrID) == "number" then
    return tostring(itemLinkOrID)
  end
  if Auctionator and Auctionator.Utilities and Auctionator.Utilities.BasicDBKeyFromLink then
    local key = Auctionator.Utilities.BasicDBKeyFromLink(itemLinkOrID)
    if key then return key end
  end
  local itemID = Utils.GetItemIDFromKey(itemLinkOrID)
  if itemID then
    return tostring(itemID)
  end
  return nil
end

-- Determine current Auction House dataset key:
-- Separates Realm + Faction from Realm + Neutral (Goblin) AH.
function Utils.IsNeutralAH()
  if GetAuctionHouseDepositRate then
    local rate = GetAuctionHouseDepositRate()
    if rate and rate >= 25 then
      return true
    end
  end
  return false
end

function Utils.GetDatasetKey(forceNeutral)
  local realm = GetRealmName() or "UnknownRealm"
  local faction = UnitFactionGroup("player") or "Neutral"
  local isNeutral = forceNeutral
  if isNeutral == nil then
    isNeutral = Utils.IsNeutralAH()
  end
  if isNeutral then
    return realm .. " - Neutral"
  end
  return realm .. " - " .. faction
end

function Utils.GetDefaultFactionDatasetKey()
  local realm = GetRealmName() or "UnknownRealm"
  local faction = UnitFactionGroup("player") or "Neutral"
  return realm .. " - " .. faction
end

-- Compute offset in seconds between Realm Time (GetGameTime) and local time()
function Utils.UpdateRealmOffset()
  local serverHour, serverMin = GetGameTime()
  if not serverHour or not serverMin then
    cachedRealmOffset = 0
    return 0
  end
  local localT = date("*t")
  local serverTotalMin = serverHour * 60 + serverMin
  local localTotalMin = localT.hour * 60 + localT.min

  local diffMin = serverTotalMin - localTotalMin
  -- Wrap to [-720, +720] minutes (nearest half-day)
  if diffMin > 720 then
    diffMin = diffMin - 1440
  elseif diffMin < -720 then
    diffMin = diffMin + 1440
  end

  -- Round to nearest 15 minutes so seconds jitter never shifts hours
  diffMin = math.floor((diffMin + 7.5) / 15) * 15
  cachedRealmOffset = diffMin * 60
  return cachedRealmOffset
end

function Utils.GetRealmOffsetSeconds()
  if cachedRealmOffset == nil then
    return Utils.UpdateRealmOffset()
  end
  return cachedRealmOffset
end

-- Returns adjusted timestamp & label ("Realm Time" or "Time") based on user settings
function Utils.GetDisplayTimeParts(unixTs)
  local cfg = AUCTRENDS_CONFIG or ns.DefaultConfig
  local offsetSec = Utils.GetRealmOffsetSeconds()
  if cfg.useLocalTime then
    offsetSec = offsetSec + ((tonumber(cfg.localTimeOffsetHours) or 0) * 3600)
  end
  local adjusted = unixTs + offsetSec
  return date("*t", adjusted), adjusted
end

function Utils.GetTimeModeLabel()
  local cfg = AUCTRENDS_CONFIG or ns.DefaultConfig
  if cfg.useLocalTime then
    return "Time"
  end
  return "Realm Time"
end

-- Format copper into Monokai-colored text with coin icons
local GOLD_ICON   = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:1:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:1:0|t"

function Utils.FormatMoney(copper)
  if not copper or copper <= 0 then
    return "|cff75715E--|r"
  end
  copper = math.floor(copper + 0.5)
  local gold = math.floor(copper / 10000)
  local silver = math.floor((copper % 10000) / 100)
  local cop = copper % 100

  local parts = {}
  if gold > 0 then
    table.insert(parts, string.format("|cffE6DB74%s|r%s", BreakUpLargeNumbers and BreakUpLargeNumbers(gold) or tostring(gold), GOLD_ICON))
  end
  if silver > 0 or gold > 0 then
    table.insert(parts, string.format("|cffF8F8F2%d|r%s", silver, SILVER_ICON))
  end
  table.insert(parts, string.format("|cffFD971F%d|r%s", cop, COPPER_ICON))
  return table.concat(parts, " ")
end

-- Compact money format for Y-axis & stat labels with coin icons
function Utils.FormatMoneyShort(copper)
  if not copper or copper <= 0 then return "0" .. COPPER_ICON end
  copper = math.floor(copper + 0.5)
  if copper >= 10000 then
    local g = copper / 10000
    if g >= 100 then
      return string.format("%d%s", math.floor(g + 0.5), GOLD_ICON)
    end
    return string.format("%.1f%s", g, GOLD_ICON)
  elseif copper >= 100 then
    return string.format("%d%s", math.floor(copper / 100 + 0.5), SILVER_ICON)
  else
    return string.format("%d%s", copper, COPPER_ICON)
  end
end

local requestedItems = {}
local displayCache = {}

function Utils.InvalidateItemCache(itemID)
  if itemID then
    displayCache[tostring(itemID)] = nil
    requestedItems[itemID] = nil
  end
end

function Utils.RequestItemLoad(dbKey)
  local itemID = Utils.GetItemIDFromKey(dbKey)
  if itemID and C_Item and C_Item.RequestLoadItemDataByID and not requestedItems[itemID] then
    requestedItems[itemID] = true
    C_Item.RequestLoadItemDataByID(itemID)
  end
end

function Utils.WasItemRequested(itemID)
  return itemID and requestedItems[itemID] == true
end

function Utils.GetItemDisplayInfo(dbKey)
  local cached = displayCache[dbKey]
  if cached then
    return cached[1], cached[2], cached[3], cached[4], cached[5], cached[6], cached[7], cached[8]
  end

  local itemID = Utils.GetItemIDFromKey(dbKey)
  if not itemID then
    return dbKey, nil, 1
  end
  local name, link, quality, _, _, itemType, itemSubType, _, _, texture = Utils.GetItemInfo(itemID)
  local _, instType, instSubType, _, instIcon, classID, subclassID = Utils.GetItemInfoInstant(itemID)

  if name then
    if AUCTRENDS_DB and AUCTRENDS_DB.itemNames then
      AUCTRENDS_DB.itemNames[itemID] = name
    end
    local entry = { name, texture or instIcon, quality or 1, link, itemType or instType, itemSubType or instSubType, classID, subclassID }
    displayCache[dbKey] = entry
    return entry[1], entry[2], entry[3], entry[4], entry[5], entry[6], entry[7], entry[8]
  end

  local cachedName = AUCTRENDS_DB and AUCTRENDS_DB.itemNames and AUCTRENDS_DB.itemNames[itemID]
  return cachedName or ("Item #" .. tostring(itemID)), instIcon, 1, link, instType, instSubType, classID, subclassID
end

-- Standard WoW Auction House category order & names
local AH_CLASS_ORDER = {
  [2]  = 1, -- Weapon
  [4]  = 2, -- Armor
  [1]  = 3, -- Container
  [0]  = 4, -- Consumable
  [7]  = 5, -- Trade Goods
  [6]  = 6, -- Projectile / Ammo
  [9]  = 7, -- Recipe
  [12] = 8, -- Quest
  [15] = 9, -- Miscellaneous
}

function Utils.GetCategoryInfo(classID, itemType, itemSubType)
  local catName = itemType
  if (not catName or catName == "") and classID then
    if C_Item and C_Item.GetItemClassInfo then
      catName = C_Item.GetItemClassInfo(classID)
    elseif GetItemClassInfo then
      catName = GetItemClassInfo(classID)
    end
  end
  catName = (catName and catName ~= "") and catName or "Miscellaneous"
  local subName = (itemSubType and itemSubType ~= "") and itemSubType or "Other"
  local order = (classID and AH_CLASS_ORDER[classID]) or 99
  return catName, subName, order
end

-- Collect unique tradeable (unbound) item dbKeys currently in the player's bags
local scanTooltip = nil
local function IsBagSlotBound(bag, slot, itemInfo)
  if itemInfo and itemInfo.isBound ~= nil then
    return itemInfo.isBound
  end
  if C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if loc and C_Item.DoesItemExist and C_Item.DoesItemExist(loc) then
      return C_Item.IsBound(loc)
    end
  end
  if not scanTooltip then
    scanTooltip = CreateFrame("GameTooltip", "AucTrendsScanTooltip", nil, "GameTooltipTemplate")
    scanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
  end
  scanTooltip:ClearLines()
  scanTooltip:SetBagItem(bag, slot)
  for i = 1, scanTooltip:NumLines() do
    local line = _G["AucTrendsScanTooltipTextLeft" .. i]
    local text = line and line:GetText()
    if text and (text == ITEM_SOULBOUND or text == ITEM_BIND_QUEST or text == ITEM_CONJURED) then
      return true
    end
  end
  return false
end

function Utils.GetTradeableBagItemKeys()
  local seen = {}
  local keys = {}
  local maxBag = NUM_BAG_SLOTS or 4

  for bag = 0, maxBag do
    local numSlots = (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag))
      or (GetContainerNumSlots and GetContainerNumSlots(bag))
      or 0
    for slot = 1, numSlots do
      local info = C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
      local link = (info and info.hyperlink) or (GetContainerItemLink and GetContainerItemLink(bag, slot))
      if link then
        local bound = IsBagSlotBound(bag, slot, info)
        if not bound then
          local dbKey = Utils.NormalizeDBKey(link)
          if dbKey and not seen[dbKey] then
            seen[dbKey] = true
            table.insert(keys, dbKey)
          end
        end
      end
    end
  end

  return keys
end
