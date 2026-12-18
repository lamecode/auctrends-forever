local _, ns = ...
local MainFrame = {}
ns.MainFrame = MainFrame

local Colors = ns.Colors
local Theme = ns.Theme
local Utils = ns.Utils
local DB = ns.DB

local FRAME_NAME = "AucTrendsMainFrame"
local ROW_HEIGHT = 32
local MAX_ROW_POOL = 28
local ROW_ALT_BG = { 0x25/255, 0x26/255, 0x22/255, 1.00 } -- ~5% lighter alternating row shade

local function SaveWindowGeometry(f)
  if not AUCTRENDS_CHAR_CONFIG then AUCTRENDS_CHAR_CONFIG = {} end
  local point, _, relativePoint, x, y = f:GetPoint(1)
  AUCTRENDS_CHAR_CONFIG.width = math.floor(f:GetWidth() + 0.5)
  AUCTRENDS_CHAR_CONFIG.height = math.floor(f:GetHeight() + 0.5)
  AUCTRENDS_CHAR_CONFIG.point = point
  AUCTRENDS_CHAR_CONFIG.relativePoint = relativePoint
  AUCTRENDS_CHAR_CONFIG.x = x
  AUCTRENDS_CHAR_CONFIG.y = y
end

function MainFrame:Create()
  if self.frame then return self.frame end

  local charCfg = AUCTRENDS_CHAR_CONFIG or {}
  local f = CreateFrame("Frame", FRAME_NAME, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(charCfg.width or 880, charCfg.height or 560)
  if charCfg.point and charCfg.x and charCfg.y then
    f:SetPoint(charCfg.point, UIParent, charCfg.relativePoint or charCfg.point, charCfg.x, charCfg.y)
  else
    f:SetPoint("CENTER")
  end
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(740, 440, 1400, 920)
  elseif f.SetMinResize then
    f:SetMinResize(740, 440)
    f:SetMaxResize(1400, 920)
  end
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(selfFrame)
    selfFrame:StopMovingOrSizing()
    SaveWindowGeometry(selfFrame)
  end)
  f:Hide()
  Theme.ApplyBackdrop(f, Colors.bg, Colors.border)

  -- Allow ESC to close without closing AuctionFrame
  table.insert(UISpecialFrames, FRAME_NAME)

  self.frame = f
  self.selectedItemKey = nil
  self.activeGraphTab = "history" -- "history" | "hourly" | "weekly"
  self.activeListTab = "all"      -- "all" | "favorites"
  self.showSettings = false
  self.filteredKeys = {}
  self.expandedCats = {}
  self.expandedSubs = {}
  self.scrollOffset = 0
  self.visibleRows = 12

  -- Top Title Bar
  local titleBar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
  titleBar:SetHeight(38)
  titleBar:SetPoint("TOPLEFT", 0, 0)
  titleBar:SetPoint("TOPRIGHT", 0, 0)
  Theme.ApplyBackdrop(titleBar, Colors.bgDark, Colors.border)

  local accentStrip = titleBar:CreateTexture(nil, "OVERLAY")
  accentStrip:SetTexture("Interface\\Buttons\\WHITE8X8")
  accentStrip:SetVertexColor(Colors.pink[1], Colors.pink[2], Colors.pink[3], 1)
  accentStrip:SetHeight(2)
  accentStrip:SetPoint("TOPLEFT", 1, -1)
  accentStrip:SetPoint("TOPRIGHT", -1, -1)

  local titleText = Theme.CreateText(titleBar, 15, Colors.text, "LEFT")
  titleText:SetPoint("LEFT", 14, 0)
  titleText:SetText("|cffF92672Auc|r|cff66D9EFTrends|r")

  local timeBadge = Theme.CreateText(titleBar, 11, Colors.muted, "LEFT")
  timeBadge:SetPoint("LEFT", titleText, "RIGHT", 12, 0)
  self.timeBadge = timeBadge

  -- Close button (X) in top right
  local closeBtn = Theme.CreateButton(titleBar, "X", 26, 24, Colors.pink)
  closeBtn:SetPoint("RIGHT", -8, 0)
  closeBtn:SetScript("OnClick", function() f:Hide() end)

  -- Settings toggle button
  local settingsBtn = Theme.CreateButton(titleBar, "Settings", 74, 24, Colors.orange)
  settingsBtn:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
  settingsBtn:SetScript("OnClick", function()
    self.showSettings = not self.showSettings
    settingsBtn:SetSelected(self.showSettings)
    self:UpdateViewMode()
  end)
  self.settingsBtn = settingsBtn

  -- Dataset selector button (cycles datasets or shows dropdown menu)
  local datasetBtn = Theme.CreateButton(titleBar, "Dataset", 185, 24, Colors.purple)
  datasetBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -8, 0)
  datasetBtn:SetScript("OnClick", function()
    local datasets = DB.GetAvailableDatasets()
    local current = AUCTRENDS_CONFIG.selectedDataset
    local nextIdx = 1
    for i, k in ipairs(datasets) do
      if k == current then
        nextIdx = (i % #datasets) + 1
        break
      end
    end
    AUCTRENDS_CONFIG.selectedDataset = datasets[nextIdx]
    self:Refresh()
  end)
  datasetBtn:SetScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_BOTTOM")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Active AH Dataset", 0.68, 0.51, 1.0)
    GameTooltip:AddLine("Click to switch between Faction AH and Neutral (Goblin) AH datasets.", 0.97, 0.97, 0.95, true)
    GameTooltip:Show()
  end)
  datasetBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.datasetBtn = datasetBtn

  -- ==================== LEFT SIDEBAR (Search + List) ====================
  local sidebar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
  sidebar:SetWidth(270)
  sidebar:SetPoint("TOPLEFT", 10, -46)
  sidebar:SetPoint("BOTTOMLEFT", 10, 10)
  Theme.ApplyBackdrop(sidebar, Colors.bgDark, Colors.border)
  self.sidebar = sidebar

  local searchBox = Theme.CreateEditBox(sidebar, 250, 26, "Search all items...")
  searchBox:SetPoint("TOPLEFT", 10, -10)
  searchBox:SetScript("OnTextChanged", function(box)
    if box:GetText() == "" then box.placeholder:Show() else box.placeholder:Hide() end
    self.scrollOffset = 0
    self:RebuildItemList()
  end)
  self.searchBox = searchBox

  -- List filter tabs: All / Favorites / Bags
  local tabAll = Theme.CreateButton(sidebar, "All", 80, 24, Colors.cyan)
  tabAll:SetPoint("TOPLEFT", 10, -42)
  tabAll:SetSelected(true)

  local tabFav = Theme.CreateButton(sidebar, "Favorites", 80, 24, Colors.yellow)
  tabFav:SetPoint("LEFT", tabAll, "RIGHT", 5, 0)

  local tabBags = Theme.CreateButton(sidebar, "Bags", 80, 24, Colors.green)
  tabBags:SetPoint("LEFT", tabFav, "RIGHT", 5, 0)
  tabBags:HookScript("OnEnter", function(btn)
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Inventory (Tradeable)", 0.65, 0.89, 0.18)
    GameTooltip:AddLine("Show tradeable items currently in your bags.", 0.97, 0.97, 0.95, true)
    GameTooltip:Show()
  end)
  tabBags:HookScript("OnLeave", function() GameTooltip:Hide() end)

  local function SelectListTab(mode)
    self.activeListTab = mode
    self.scrollOffset = 0
    tabAll:SetSelected(mode == "all")
    tabFav:SetSelected(mode == "favorites")
    tabBags:SetSelected(mode == "bags")
    self:RebuildItemList()
  end

  tabAll:SetScript("OnClick", function() SelectListTab("all") end)
  tabFav:SetScript("OnClick", function() SelectListTab("favorites") end)
  tabBags:SetScript("OnClick", function() SelectListTab("bags") end)

  self.tabAll = tabAll
  self.tabFav = tabFav
  self.tabBags = tabBags

  -- Item rows container
  local listContainer = CreateFrame("Frame", nil, sidebar)
  listContainer:SetPoint("TOPLEFT", 6, -72)
  listContainer:SetPoint("BOTTOMRIGHT", -6, 24)
  listContainer:SetClipsChildren(true)
  listContainer:EnableMouseWheel(true)
  listContainer:SetScript("OnMouseWheel", function(_, delta)
    local maxOffset = math.max(0, #self.filteredKeys - (self.visibleRows or 12))
    self.scrollOffset = math.max(0, math.min(maxOffset, self.scrollOffset - delta * 3))
    self:RenderItemRows()
  end)
  self.listContainer = listContainer

  self.rows = {}
  for i = 1, MAX_ROW_POOL do
    local row = CreateFrame("Button", nil, listContainer, BackdropTemplateMixin and "BackdropTemplate" or nil)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -((i - 1) * ROW_HEIGHT))
    row:SetPoint("TOPRIGHT", 0, -((i - 1) * ROW_HEIGHT))
    Theme.ApplyBackdrop(row, Colors.bgDark, Colors.bgDark)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", 6, 0)
    row.icon = icon

    local starBtn = CreateFrame("Button", nil, row)
    starBtn:SetSize(20, 20)
    starBtn:SetPoint("RIGHT", -4, 0)
    local starTex = starBtn:CreateTexture(nil, "ARTWORK")
    starTex:SetSize(14, 14)
    starTex:SetPoint("CENTER")
    starTex:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    starBtn.tex = starTex
    row.starBtn = starBtn

    local nameText = Theme.CreateText(row, 11, Colors.text, "LEFT")
    nameText:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, 2)
    nameText:SetPoint("RIGHT", starBtn, "LEFT", -4, 0)
    nameText:SetWordWrap(false)
    row.nameText = nameText

    local priceText = Theme.CreateText(row, 10, Colors.muted, "LEFT")
    priceText:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, -2)
    priceText:SetPoint("RIGHT", starBtn, "LEFT", -4, 0)
    row.priceText = priceText

    local catText = Theme.CreateText(row, 11, Colors.orange, "LEFT")
    catText:SetPoint("LEFT", 8, 0)
    catText:SetPoint("RIGHT", -8, 0)
    catText:SetWordWrap(false)
    catText:Hide()
    row.catText = catText

    row:SetScript("OnClick", function()
      local entry = row.entry
      if not entry then return end
      if entry.kind == "category" then
        self.expandedCats[entry.catKey] = not self.expandedCats[entry.catKey]
        self:RebuildItemList()
      elseif entry.kind == "subcategory" then
        self.expandedSubs[entry.subKey] = not self.expandedSubs[entry.subKey]
        self:RebuildItemList()
      elseif entry.kind == "item" and entry.key then
        self.selectedItemKey = entry.key
        self.showSettings = false
        self.settingsBtn:SetSelected(false)
        self:UpdateViewMode()
        self:RenderItemRows()
        self:RenderDetailPanel()
      end
    end)

    row:SetScript("OnEnter", function(r)
      if not r.entry or r.entry.kind ~= "item" or r.entry.key ~= self.selectedItemKey then
        r:SetBackdropColor(Colors.surfaceHover[1], Colors.surfaceHover[2], Colors.surfaceHover[3], 1)
      end
    end)
    row:SetScript("OnLeave", function(r)
      if r.entry and r.entry.kind == "item" and r.entry.key == self.selectedItemKey then
        r:SetBackdropColor(Colors.surface[1], Colors.surface[2], Colors.surface[3], 1)
      elseif r.entry and r.entry.kind == "category" then
        r:SetBackdropColor(Colors.surface[1], Colors.surface[2], Colors.surface[3], 0.55)
      else
        local bg = r.baseBg or Colors.bgDark
        r:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
      end
    end)

    starBtn:SetScript("OnClick", function()
      if row.entry and row.entry.kind == "item" and row.entry.key then
        DB.ToggleFavorite(row.entry.key)
        self:RebuildItemList()
        if row.entry.key == self.selectedItemKey then
          self:RenderDetailPanel()
        end
      end
    end)

    self.rows[i] = row
  end

  local countText = Theme.CreateText(sidebar, 10, Colors.muted, "CENTER")
  countText:SetPoint("BOTTOM", 0, 7)
  self.countText = countText

  -- ==================== RIGHT DETAIL PANEL ====================
  local detail = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
  detail:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 10, 0)
  detail:SetPoint("BOTTOMRIGHT", -10, 10)
  Theme.ApplyBackdrop(detail, Colors.bgDark, Colors.border)
  self.detailPanel = detail

  -- Item Header
  local itemIcon = detail:CreateTexture(nil, "ARTWORK")
  itemIcon:SetSize(36, 36)
  itemIcon:SetPoint("TOPLEFT", 14, -12)
  self.detailIcon = itemIcon

  local itemName = Theme.CreateText(detail, 16, Colors.text, "LEFT")
  itemName:SetPoint("TOPLEFT", itemIcon, "TOPRIGHT", 10, -1)
  itemName:SetPoint("RIGHT", -120, 0)
  self.detailName = itemName

  local itemSub = Theme.CreateText(detail, 11, Colors.muted, "LEFT")
  itemSub:SetPoint("BOTTOMLEFT", itemIcon, "BOTTOMRIGHT", 10, 1)
  self.detailSub = itemSub

  local favDetailBtn = Theme.CreateButton(detail, "Favorite", 92, 26, Colors.yellow)
  favDetailBtn:SetPoint("TOPRIGHT", -14, -14)
  favDetailBtn:SetScript("OnClick", function()
    if self.selectedItemKey then
      DB.ToggleFavorite(self.selectedItemKey)
      self:RebuildItemList()
      self:RenderDetailPanel()
    end
  end)
  self.favDetailBtn = favDetailBtn

  -- Summary Stats Bar
  local statsBar = CreateFrame("Frame", nil, detail, BackdropTemplateMixin and "BackdropTemplate" or nil)
  statsBar:SetHeight(52)
  statsBar:SetPoint("TOPLEFT", 14, -58)
  statsBar:SetPoint("TOPRIGHT", -14, -58)
  Theme.ApplyBackdrop(statsBar, Colors.surface, Colors.border)
  self.statsBar = statsBar

  self.statBoxes = {}
  local statDefs = {
    { key = "current", label = "Current",   color = Colors.cyan },
    { key = "min",     label = "Lowest",    color = Colors.green },
    { key = "avg",     label = "Average",   color = Colors.yellow },
    { key = "max",     label = "Highest",   color = Colors.pink },
    { key = "peakH",   label = "Peak Hour", color = Colors.pink },
    { key = "lowH",    label = "Low Hour",  color = Colors.green },
    { key = "bestD",   label = "Low Day",   color = Colors.green },
  }
  local boxW = 80
  for i, def in ipairs(statDefs) do
    local lbl = Theme.CreateText(statsBar, 10, Colors.muted, "CENTER")
    lbl:SetWidth(boxW)
    lbl:SetPoint("TOPLEFT", 6 + (i - 1) * boxW, -8)
    lbl:SetText(def.label)

    local val = Theme.CreateText(statsBar, 11, def.color, "CENTER")
    val:SetWidth(boxW)
    val:SetPoint("TOPLEFT", 6 + (i - 1) * boxW, -25)
    val:SetText("--")

    self.statBoxes[def.key] = val
  end

  -- Graph Tabs: Price History / Daily Hours / Weekly Trends
  local gTabHistory = Theme.CreateButton(detail, "Price History", 120, 26, Colors.cyan)
  gTabHistory:SetPoint("TOPLEFT", 14, -120)
  gTabHistory:SetSelected(true)

  local gTabHourly = Theme.CreateButton(detail, "Daily Hours", 120, 26, Colors.orange)
  gTabHourly:SetPoint("LEFT", gTabHistory, "RIGHT", 6, 0)

  local gTabWeekly = Theme.CreateButton(detail, "Weekly Trends", 120, 26, Colors.purple)
  gTabWeekly:SetPoint("LEFT", gTabHourly, "RIGHT", 6, 0)

  local legendText = Theme.CreateText(detail, 10, Colors.muted, "RIGHT")
  legendText:SetPoint("RIGHT", -16, 0)
  legendText:SetPoint("TOP", gTabHistory, "TOP", 0, -7)
  self.legendText = legendText

  local function SelectGraphTab(mode)
    self.activeGraphTab = mode
    gTabHistory:SetSelected(mode == "history")
    gTabHourly:SetSelected(mode == "hourly")
    gTabWeekly:SetSelected(mode == "weekly")
    self:RenderGraph()
  end

  gTabHistory:SetScript("OnClick", function() SelectGraphTab("history") end)
  gTabHourly:SetScript("OnClick", function() SelectGraphTab("hourly") end)
  gTabWeekly:SetScript("OnClick", function() SelectGraphTab("weekly") end)

  -- Graph Canvas
  local graph = ns.GraphWidget.Create(detail)
  graph:SetPoint("TOPLEFT", 14, -154)
  graph:SetPoint("BOTTOMRIGHT", -14, 14)
  self.graph = graph

  -- ==================== SETTINGS PANEL (replaces detail when toggled) ====================
  local settings = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
  settings:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 10, 0)
  settings:SetPoint("BOTTOMRIGHT", -10, 10)
  Theme.ApplyBackdrop(settings, Colors.bgDark, Colors.border)
  settings:Hide()
  self.settingsPanel = settings

  local sTitle = Theme.CreateText(settings, 16, Colors.orange, "LEFT")
  sTitle:SetPoint("TOPLEFT", 20, -18)
  sTitle:SetText("AucTrends Settings")

  -- Local Time Toggle
  local cbLocalTime = Theme.CreateCheckBox(settings, "Use Local Time (instead of Realm Time)")
  cbLocalTime:SetPoint("TOPLEFT", 20, -56)
  cbLocalTime:SetScript("OnClick", function(cb)
    AUCTRENDS_CONFIG.useLocalTime = cb:GetChecked() and true or false
    self:Refresh()
  end)
  self.cbLocalTime = cbLocalTime

  local localDesc = Theme.CreateText(settings, 11, Colors.muted, "LEFT")
  localDesc:SetPoint("TOPLEFT", 46, -80)
  localDesc:SetText("When enabled, graphs add your Server Time Offset below and display 'Time' instead of 'Realm Time'.")

  -- Server Time Offset input
  local offsetLbl = Theme.CreateText(settings, 12, Colors.text, "LEFT")
  offsetLbl:SetPoint("TOPLEFT", 46, -110)
  offsetLbl:SetText("Server Time Offset (hours, e.g. +3 or -2):")

  local offsetBox = Theme.CreateEditBox(settings, 70, 26, "0")
  offsetBox:SetPoint("LEFT", offsetLbl, "RIGHT", 12, 0)
  offsetBox:SetScript("OnEnterPressed", function(box)
    local num = tonumber(box:GetText()) or 0
    num = math.max(-12, math.min(14, num))
    AUCTRENDS_CONFIG.localTimeOffsetHours = num
    box:SetText(tostring(num))
    box:ClearFocus()
    self:Refresh()
  end)
  offsetBox:SetScript("OnEditFocusLost", function(box)
    local num = tonumber(box:GetText()) or 0
    num = math.max(-12, math.min(14, num))
    AUCTRENDS_CONFIG.localTimeOffsetHours = num
    box:SetText(tostring(num))
    self:Refresh()
  end)
  self.offsetBox = offsetBox

  -- Outlier Protection Toggle
  local cbOutlier = Theme.CreateCheckBox(settings, "Enable Bait-Listing / Outlier Protection")
  cbOutlier:SetPoint("TOPLEFT", 20, -158)
  cbOutlier:SetScript("OnClick", function(cb)
    AUCTRENDS_CONFIG.outlierProtection = cb:GetChecked() and true or false
  end)
  self.cbOutlier = cbOutlier

  local outlierDesc = Theme.CreateText(settings, 11, Colors.muted, "LEFT")
  outlierDesc:SetPoint("TOPLEFT", 46, -182)
  outlierDesc:SetText("Ignores suspiciously cheap single/low-volume listings (<35% of local market median) to prevent price manipulation.")

  -- Minimap Button Toggle
  local cbMinimap = Theme.CreateCheckBox(settings, "Show Minimap Button")
  cbMinimap:SetPoint("TOPLEFT", 20, -220)
  cbMinimap:SetScript("OnClick", function(cb)
    AUCTRENDS_CONFIG.minimapHidden = not cb:GetChecked()
    if ns.MinimapButton then
      ns.MinimapButton:UpdateVisibility()
    end
  end)
  self.cbMinimap = cbMinimap

  local dataInfo = Theme.CreateText(settings, 11, Colors.muted, "LEFT")
  dataInfo:SetPoint("TOPLEFT", 20, -270)
  dataInfo:SetText("Data Retention: Raw scans kept for 30 days -> merged into Daily averages (30-60d) -> merged into Weekly averages (60d+).")

  -- Reset All Data button with confirmation dialog
  StaticPopupDialogs["AUCTRENDS_CONFIRM_RESET"] = {
    text = "Delete price histories for ALL items across all datasets?\n\nFavorites and settings will be kept. This cannot be undone.",
    button1 = "Reset All Data",
    button2 = CANCEL,
    OnAccept = function()
      DB.ResetAllPriceData()
      self.selectedItemKey = nil
      self:Refresh()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
  }

  local resetBtn = Theme.CreateButton(settings, "Reset All Data", 140, 28, Colors.pink)
  resetBtn:SetPoint("TOPLEFT", 20, -310)
  resetBtn:SetScript("OnClick", function()
    StaticPopup_Show("AUCTRENDS_CONFIRM_RESET")
  end)

  -- Bottom-right Resize Grip
  local resizeBtn = CreateFrame("Button", nil, f)
  resizeBtn:SetSize(16, 16)
  resizeBtn:SetPoint("BOTTOMRIGHT", -3, 3)
  resizeBtn:SetFrameLevel(f:GetFrameLevel() + 10)
  local gripTex = resizeBtn:CreateTexture(nil, "OVERLAY")
  gripTex:SetAllPoints()
  gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  resizeBtn:SetScript("OnEnter", function()
    gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  end)
  resizeBtn:SetScript("OnLeave", function()
    gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  end)
  resizeBtn:SetScript("OnMouseDown", function()
    gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    f:StartSizing("BOTTOMRIGHT")
  end)
  resizeBtn:SetScript("OnMouseUp", function()
    gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    f:StopMovingOrSizing()
    SaveWindowGeometry(f)
    self:OnResized()
  end)

  f:SetScript("OnSizeChanged", function()
    self:OnResized()
  end)

  return f
end

function MainFrame:OnResized()
  if not self.frame or not self.listContainer then return end
  local h = self.listContainer:GetHeight()
  if h and h > 0 then
    self.visibleRows = math.max(1, math.min(MAX_ROW_POOL, math.floor(h / ROW_HEIGHT)))
  end
  self:RenderItemRows()
  if not self.showSettings then
    self:RenderGraph()
  end
end

function MainFrame:UpdateViewMode()
  if self.showSettings then
    self.detailPanel:Hide()
    self.settingsPanel:Show()
    self.cbLocalTime:SetChecked(AUCTRENDS_CONFIG.useLocalTime)
    self.offsetBox:SetText(tostring(AUCTRENDS_CONFIG.localTimeOffsetHours or 0))
    self.cbOutlier:SetChecked(AUCTRENDS_CONFIG.outlierProtection ~= false)
    self.cbMinimap:SetChecked(not AUCTRENDS_CONFIG.minimapHidden)
  else
    self.settingsPanel:Hide()
    self.detailPanel:Show()
  end
end

function MainFrame:RebuildItemList()
  local datasetKey = AUCTRENDS_CONFIG.selectedDataset
  local query = strtrim((self.searchBox:GetText() or ""):lower())
  local favOnly = (self.activeListTab == "favorites")
  local bagsOnly = (self.activeListTab == "bags")

  local allKeys = bagsOnly and Utils.GetTradeableBagItemKeys() or DB.GetAllItemKeys(datasetKey)

  -- Flat list when searching, viewing Favorites, or viewing tradeable Bags
  if favOnly or bagsOnly or query ~= "" then
    local list = {}
    for _, dbKey in ipairs(allKeys) do
      local isFav = DB.IsFavorite(dbKey)
      if (not favOnly) or isFav then
        local name = Utils.GetItemDisplayInfo(dbKey)
        if query == "" or (name and name:lower():find(query, 1, true)) then
          table.insert(list, {
            kind = "item",
            indent = 6,
            key = dbKey,
            name = name or dbKey,
            isFav = isFav,
            hasData = DB.HasData(datasetKey, dbKey),
          })
        end
      end
    end

    table.sort(list, function(a, b)
      if query ~= "" then
        local aLow, bLow = a.name:lower(), b.name:lower()
        local aExact = (aLow == query)
        local bExact = (bLow == query)
        if aExact ~= bExact then return aExact end
        local aPrefix = (aLow:sub(1, #query) == query)
        local bPrefix = (bLow:sub(1, #query) == query)
        if aPrefix ~= bPrefix then return aPrefix end
      end
      if a.isFav ~= b.isFav then return a.isFav end
      if a.hasData ~= b.hasData then return a.hasData end
      return a.name < b.name
    end)

    self.filteredKeys = list
    self.countText:SetText(string.format("%d items", #list))
    self:RenderItemRows()
    return
  end

  -- Auction House Category -> Subcategory -> Item tree
  local cats = {}
  local totalItems = 0
  for _, dbKey in ipairs(allKeys) do
    local name, _, _, _, itemType, itemSubType, classID = Utils.GetItemDisplayInfo(dbKey)
    local catName, subName, catOrder = Utils.GetCategoryInfo(classID, itemType, itemSubType)
    local cat = cats[catName]
    if not cat then
      cat = { name = catName, order = catOrder, count = 0, subs = {} }
      cats[catName] = cat
    end
    cat.count = cat.count + 1
    totalItems = totalItems + 1

    local sub = cat.subs[subName]
    if not sub then
      sub = { name = subName, items = {} }
      cat.subs[subName] = sub
    end
    table.insert(sub.items, {
      kind = "item",
      indent = 22,
      key = dbKey,
      name = name or dbKey,
      isFav = DB.IsFavorite(dbKey),
      hasData = DB.HasData(datasetKey, dbKey),
    })
  end

  local sortedCats = {}
  for _, cat in pairs(cats) do
    table.insert(sortedCats, cat)
  end
  table.sort(sortedCats, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.name < b.name
  end)

  local tree = {}
  for _, cat in ipairs(sortedCats) do
    local catKey = cat.name
    local catOpen = self.expandedCats[catKey] == true
    table.insert(tree, {
      kind = "category",
      catKey = catKey,
      name = cat.name,
      count = cat.count,
      expanded = catOpen,
    })

    if catOpen then
      local sortedSubs = {}
      for _, sub in pairs(cat.subs) do
        table.insert(sortedSubs, sub)
      end
      table.sort(sortedSubs, function(a, b) return a.name < b.name end)

      for _, sub in ipairs(sortedSubs) do
        local subKey = catKey .. "::" .. sub.name
        local subOpen = self.expandedSubs[subKey] == true
        table.insert(tree, {
          kind = "subcategory",
          subKey = subKey,
          name = sub.name,
          count = #sub.items,
          expanded = subOpen,
        })

        if subOpen then
          table.sort(sub.items, function(a, b)
            if a.hasData ~= b.hasData then return a.hasData end
            return a.name < b.name
          end)
          for _, itemEntry in ipairs(sub.items) do
            table.insert(tree, itemEntry)
          end
        end
      end
    end
  end

  self.filteredKeys = tree
  local vis = self.visibleRows or 12
  local maxOffset = math.max(0, #tree - vis)
  if self.scrollOffset > maxOffset then
    self.scrollOffset = maxOffset
  end
  self.countText:SetText(string.format("%d items in %d categories", totalItems, #sortedCats))
  self:RenderItemRows()
end

function MainFrame:RenderItemRows()
  local datasetKey = AUCTRENDS_CONFIG.selectedDataset
  local vis = self.visibleRows or 12
  for i = 1, MAX_ROW_POOL do
    local row = self.rows[i]
    local entry = (i <= vis) and self.filteredKeys[self.scrollOffset + i] or nil
    if entry then
      row.entry = entry
      if entry.kind == "category" then
        row.icon:Hide()
        row.nameText:Hide()
        row.priceText:Hide()
        row.starBtn:Hide()
        row.catText:ClearAllPoints()
        row.catText:SetPoint("LEFT", 8, 0)
        row.catText:SetPoint("RIGHT", -8, 0)
        row.catText:SetTextColor(Colors.orange[1], Colors.orange[2], Colors.orange[3], 1)
        row.catText:SetText(string.format("%s %s |cff75715E(%d)|r", entry.expanded and "[-]" or "[+]", entry.name, entry.count))
        row.catText:Show()
        row:SetBackdropColor(Colors.surface[1], Colors.surface[2], Colors.surface[3], 0.55)
        row:SetBackdropBorderColor(Colors.border[1], Colors.border[2], Colors.border[3], 0.6)
      elseif entry.kind == "subcategory" then
        row.icon:Hide()
        row.nameText:Hide()
        row.priceText:Hide()
        row.starBtn:Hide()
        row.catText:ClearAllPoints()
        row.catText:SetPoint("LEFT", 18, 0)
        row.catText:SetPoint("RIGHT", -8, 0)
        row.catText:SetTextColor(Colors.cyan[1], Colors.cyan[2], Colors.cyan[3], 1)
        row.catText:SetText(string.format("%s %s |cff75715E(%d)|r", entry.expanded and "[-]" or "[+]", entry.name, entry.count))
        row.catText:Show()
        row:SetBackdropColor(Colors.bgDark[1], Colors.bgDark[2], Colors.bgDark[3], 1)
        row:SetBackdropBorderColor(Colors.bgDark[1], Colors.bgDark[2], Colors.bgDark[3], 1)
      else
        row.catText:Hide()
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", entry.indent or 6, 0)
        row.icon:Show()
        row.nameText:Show()
        row.priceText:Show()
        row.starBtn:Show()

        local name, texture = Utils.GetItemDisplayInfo(entry.key)
        if name and name:sub(1, 6) == "Item #" then
          Utils.RequestItemLoad(entry.key)
        end
        row.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.nameText:SetText(name)

        local latest = DB.GetLatestPrice(datasetKey, entry.key)
        row.priceText:SetText(latest and Utils.FormatMoney(latest) or "|cff75715ENo data|r")

        if entry.isFav then
          row.starBtn.tex:SetDesaturated(false)
          row.starBtn.tex:SetVertexColor(Colors.yellow[1], Colors.yellow[2], Colors.yellow[3], 1)
        else
          row.starBtn.tex:SetDesaturated(true)
          row.starBtn.tex:SetVertexColor(Colors.muted[1], Colors.muted[2], Colors.muted[3], 0.55)
        end

        local absIdx = self.scrollOffset + i
        local altBg = (absIdx % 2 == 0) and ROW_ALT_BG or Colors.bgDark
        row.baseBg = altBg

        if entry.key == self.selectedItemKey then
          row:SetBackdropColor(Colors.surface[1], Colors.surface[2], Colors.surface[3], 1)
          row:SetBackdropBorderColor(Colors.cyan[1], Colors.cyan[2], Colors.cyan[3], 0.8)
        else
          row:SetBackdropColor(altBg[1], altBg[2], altBg[3], altBg[4] or 1)
          row:SetBackdropBorderColor(altBg[1], altBg[2], altBg[3], altBg[4] or 1)
        end
      end
      row:Show()
    else
      row.entry = nil
      row:Hide()
    end
  end
end

function MainFrame:RenderDetailPanel()
  local datasetKey = AUCTRENDS_CONFIG.selectedDataset
  local dbKey = self.selectedItemKey

  if not dbKey then
    self.detailIcon:SetTexture("Interface\\AddOns\\AucTrends\\trend.png")
    self.detailName:SetText("Select an item from the list")
    self.detailSub:SetText("Search any Auctionator item or pick a favorite.")
    self.favDetailBtn:Hide()
    for _, box in pairs(self.statBoxes) do box:SetText("--") end
    self.graph:ShowEmpty("Select an item to view price history, daily hours, and weekly trends.")
    return
  end

  self.favDetailBtn:Show()
  local name, texture = Utils.GetItemDisplayInfo(dbKey)
  self.detailIcon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
  self.detailName:SetText(name)

  local isFav = DB.IsFavorite(dbKey)
  self.favDetailBtn:SetSelected(isFav)
  self.favDetailBtn.label:SetText(isFav and "Favorited" or "Favorite")

  local history = DB.GetCombinedHistory(datasetKey, dbKey)
  if #history == 0 then
    self.detailSub:SetText("No trend data recorded for this item yet.")
    for _, box in pairs(self.statBoxes) do box:SetText("--") end
    self.graph:ShowEmpty("There is no data for this item yet.\nRun an Auctionator scan at the Auction House to record prices.")
    return
  end

  local latest = history[#history]
  local tParts = Utils.GetDisplayTimeParts(latest.t)
  local timeLabel = Utils.GetTimeModeLabel()
  self.detailSub:SetText(string.format("Last scan: %04d-%02d-%02d %02d:%02d (%s)  |  %d points",
    tParts.year, tParts.month, tParts.day, tParts.hour, tParts.min, timeLabel, #history))

  local minP, maxP, sumP = history[1].p, history[1].p, 0
  for _, pt in ipairs(history) do
    if pt.p < minP then minP = pt.p end
    if pt.p > maxP then maxP = pt.p end
    sumP = sumP + pt.p
  end
  local avgP = math.floor(sumP / #history + 0.5)

  local _, peakHour, lowHour = DB.GetHourlyTrends(datasetKey, dbKey)
  local _, _, lowDay = DB.GetWeeklyTrends(datasetKey, dbKey)

  self.statBoxes.current:SetText(Utils.FormatMoneyShort(latest.p))
  self.statBoxes.min:SetText(Utils.FormatMoneyShort(minP))
  self.statBoxes.avg:SetText(Utils.FormatMoneyShort(avgP))
  self.statBoxes.max:SetText(Utils.FormatMoneyShort(maxP))
  self.statBoxes.peakH:SetText(peakHour and string.format("%02d:00", peakHour) or "--")
  self.statBoxes.lowH:SetText(lowHour and string.format("%02d:00", lowHour) or "--")
  self.statBoxes.bestD:SetText(lowDay and ns.Constants.WEEKDAY_NAMES[lowDay] or "--")

  self:RenderGraph()
end

function MainFrame:RenderGraph()
  local datasetKey = AUCTRENDS_CONFIG.selectedDataset
  local dbKey = self.selectedItemKey
  local timeLabel = Utils.GetTimeModeLabel()

  if not dbKey or not DB.HasData(datasetKey, dbKey) then
    self.legendText:SetText("")
    return
  end

  if self.activeGraphTab == "history" then
    self.legendText:SetText(string.format("|cff66D9EF● Recent|r  |cffE6DB74● Daily (1m+)|r  |cffAE81FF● Weekly (2m+)|r  [%s]", timeLabel))
    local history = DB.GetCombinedHistory(datasetKey, dbKey)
    self.graph:SetLineData(history)
  elseif self.activeGraphTab == "hourly" then
    self.legendText:SetText(string.format("|cffF92672■ Highest Hour|r  |cffA6E22E■ Lowest Hour|r  [%s]", timeLabel))
    local buckets, peakH, lowH = DB.GetHourlyTrends(datasetKey, dbKey)
    local bars = {}
    for h = 0, 23 do
      local b = buckets[h]
      table.insert(bars, {
        key = h,
        label = string.format("%02d", h),
        title = string.format("%02d:00 - %02d:59", h, h),
        avg = b.avg,
        min = b.min,
        max = b.max,
        count = b.count,
      })
    end
    self.graph:SetBarData(bars, peakH, lowH)
  elseif self.activeGraphTab == "weekly" then
    self.legendText:SetText(string.format("|cffF92672■ Highest Day|r  |cffA6E22E■ Lowest Day|r  [%s]", timeLabel))
    local buckets, peakD, lowD = DB.GetWeeklyTrends(datasetKey, dbKey)
    local bars = {}
    for _, w in ipairs(ns.Constants.WEEKDAY_ORDER) do
      local b = buckets[w]
      table.insert(bars, {
        key = w,
        label = b.name,
        title = b.name,
        avg = b.avg,
        min = b.min,
        max = b.max,
        count = b.count,
      })
    end
    self.graph:SetBarData(bars, peakD, lowD)
  end
end

function MainFrame:Refresh()
  if not self.frame then return end
  Utils.UpdateRealmOffset()
  local timeLabel = Utils.GetTimeModeLabel()
  local tParts = Utils.GetDisplayTimeParts(time())
  self.timeBadge:SetText(string.format("%s: %02d:%02d", timeLabel, tParts.hour, tParts.min))
  self.datasetBtn.label:SetText(AUCTRENDS_CONFIG.selectedDataset or "Dataset")

  self:UpdateViewMode()
  self:RebuildItemList()
  if not self.showSettings then
    self:RenderDetailPanel()
  end
end

function MainFrame:Open()
  self:Create()
  -- Auto-import any new/missing Auctionator favorites every time AucTrends is opened
  DB.ImportAuctionatorFavorites()

  -- If at the Auction House, auto-select the active AH dataset (Faction vs Neutral)
  if AuctionFrame and AuctionFrame:IsShown() then
    AUCTRENDS_CONFIG.selectedDataset = Utils.GetDatasetKey()
  end

  self.frame:Show()
  self.frame:Raise()
  self:Refresh()
end

function MainFrame:Toggle()
  if self.frame and self.frame:IsShown() then
    self.frame:Hide()
  else
    self:Open()
  end
end
