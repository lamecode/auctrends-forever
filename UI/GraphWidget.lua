local _, ns = ...
local GraphWidget = {}
ns.GraphWidget = GraphWidget

local Colors = ns.Colors
local Theme = ns.Theme
local Utils = ns.Utils

local TIER_COLORS = {
  raw    = Colors.cyan,
  daily  = Colors.yellow,
  weekly = Colors.purple,
}

local TIER_NAMES = {
  raw    = "Recent Scan",
  daily  = "Daily Avg (1m+)",
  weekly = "Weekly Avg (2m+)",
}

function GraphWidget.Create(parent)
  local frame = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  Theme.ApplyBackdrop(frame, Colors.bgDark, Colors.border)

  local plot = CreateFrame("Frame", nil, frame)
  plot:SetPoint("TOPLEFT", 58, -22)
  plot:SetPoint("BOTTOMRIGHT", -18, 30)
  frame.plot = plot

  -- Reusable pools
  frame.gridLines = {}
  frame.yLabels = {}
  frame.xLabels = {}
  frame.lines = {}
  frame.dots = {}
  frame.bars = {}
  frame.barLabels = {}
  frame.barTags = {}

  -- Empty / No Data overlay
  local emptyText = Theme.CreateText(frame, 13, Colors.muted, "CENTER")
  emptyText:SetPoint("CENTER", plot, "CENTER", 0, 0)
  emptyText:Hide()
  frame.emptyText = emptyText

  -- Crosshair line for line chart
  local crosshair = plot:CreateTexture(nil, "OVERLAY")
  crosshair:SetTexture("Interface\\Buttons\\WHITE8X8")
  crosshair:SetVertexColor(Colors.muted[1], Colors.muted[2], Colors.muted[3], 0.45)
  crosshair:SetWidth(1)
  crosshair:Hide()
  frame.crosshair = crosshair

  local function ClearVisuals()
    for _, l in pairs(frame.gridLines) do l:Hide() end
    for _, fs in pairs(frame.yLabels) do fs:Hide() end
    for _, fs in pairs(frame.xLabels) do fs:Hide() end
    for _, l in pairs(frame.lines) do l:Hide() end
    for _, d in pairs(frame.dots) do d:Hide() end
    for _, b in pairs(frame.bars) do b:Hide() end
    for _, fs in pairs(frame.barLabels) do fs:Hide() end
    for _, fs in pairs(frame.barTags) do fs:Hide() end
    frame.crosshair:Hide()
    frame.emptyText:Hide()
    frame.mode = nil
    frame.linePoints = nil
    frame.barData = nil
  end

  local function GetOrCreateGridLine(i)
    if not frame.gridLines[i] then
      local tex = plot:CreateTexture(nil, "BACKGROUND")
      tex:SetTexture("Interface\\Buttons\\WHITE8X8")
      tex:SetVertexColor(Colors.border[1], Colors.border[2], Colors.border[3], 0.45)
      tex:SetHeight(1)
      frame.gridLines[i] = tex
    end
    return frame.gridLines[i]
  end

  local function GetOrCreateYLabel(i)
    if not frame.yLabels[i] then
      frame.yLabels[i] = Theme.CreateText(frame, 10, Colors.muted, "RIGHT")
    end
    return frame.yLabels[i]
  end

  local function GetOrCreateXLabel(i)
    if not frame.xLabels[i] then
      frame.xLabels[i] = Theme.CreateText(frame, 10, Colors.muted, "CENTER")
    end
    return frame.xLabels[i]
  end

  local function GetOrCreateLine(i)
    if not frame.lines[i] then
      local line = plot:CreateLine(nil, "ARTWORK")
      line:SetThickness(2)
      frame.lines[i] = line
    end
    return frame.lines[i]
  end

  local function GetOrCreateDot(i)
    if not frame.dots[i] then
      local tex = plot:CreateTexture(nil, "OVERLAY")
      tex:SetTexture("Interface\\Buttons\\WHITE8X8")
      tex:SetSize(5, 5)
      frame.dots[i] = tex
    end
    return frame.dots[i]
  end

  local function GetOrCreateBar(i)
    if not frame.bars[i] then
      local bar = CreateFrame("Frame", nil, plot, BackdropTemplateMixin and "BackdropTemplate" or nil)
      Theme.ApplyBackdrop(bar, Colors.cyan, Colors.cyan)
      frame.bars[i] = bar
    end
    return frame.bars[i]
  end

  local function GetOrCreateBarLabel(i)
    if not frame.barLabels[i] then
      frame.barLabels[i] = Theme.CreateText(frame, 9, Colors.muted, "CENTER")
    end
    return frame.barLabels[i]
  end

  local function GetOrCreateBarTag(i)
    if not frame.barTags[i] then
      frame.barTags[i] = Theme.CreateText(plot, 9, Colors.text, "CENTER")
    end
    return frame.barTags[i]
  end

  local function DrawGrid(minVal, maxVal)
    local w = plot:GetWidth()
    local h = plot:GetHeight()
    if w <= 10 or h <= 10 then return end

    local steps = 4
    for i = 0, steps do
      local frac = i / steps
      local y = frac * h
      local gl = GetOrCreateGridLine(i + 1)
      gl:ClearAllPoints()
      gl:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, y)
      gl:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", 0, y)
      gl:Show()

      local val = minVal + (maxVal - minVal) * frac
      local yl = GetOrCreateYLabel(i + 1)
      yl:ClearAllPoints()
      yl:SetPoint("RIGHT", plot, "BOTTOMLEFT", -6, y)
      yl:SetText(Utils.FormatMoneyShort(val))
      yl:Show()
    end
  end

  function frame:ShowEmpty(msg)
    ClearVisuals()
    frame.emptyText:SetText(msg or "No data recorded for this item yet.")
    frame.emptyText:Show()
  end

  function frame:SetLineData(points)
    ClearVisuals()
    if not points or #points == 0 then
      frame:ShowEmpty("No price history recorded for this item yet.")
      return
    end

    frame.mode = "line"
    frame.linePoints = points

    local w = plot:GetWidth()
    local h = plot:GetHeight()
    if w <= 10 or h <= 10 then return end

    local minP, maxP = points[1].p, points[1].p
    for i = 2, #points do
      if points[i].p < minP then minP = points[i].p end
      if points[i].p > maxP then maxP = points[i].p end
    end
    if minP == maxP then
      minP = math.max(0, minP * 0.85)
      maxP = maxP * 1.15
    else
      local pad = (maxP - minP) * 0.1
      minP = math.max(0, minP - pad)
      maxP = maxP + pad
    end

    DrawGrid(minP, maxP)

    local minT, maxT = points[1].t, points[#points].t
    local spanT = math.max(1, maxT - minT)

    -- Downsample if huge number of points for smooth rendering
    local displayPts = points
    if #points > 180 then
      displayPts = {}
      local step = #points / 180
      for i = 1, 180 do
        local idx = math.min(#points, math.floor((i - 1) * step + 1))
        table.insert(displayPts, points[idx])
      end
      displayPts[#displayPts] = points[#points]
    end
    frame.displayPts = displayPts

    local coords = {}
    for i, pt in ipairs(displayPts) do
      local x = (#displayPts == 1) and (w / 2) or ((pt.t - minT) / spanT) * w
      local y = ((pt.p - minP) / math.max(1, maxP - minP)) * h
      coords[i] = { x = x, y = y, pt = pt }

      local dot = GetOrCreateDot(i)
      local c = TIER_COLORS[pt.tier] or Colors.cyan
      dot:SetVertexColor(c[1], c[2], c[3], 1)
      dot:ClearAllPoints()
      dot:SetPoint("CENTER", plot, "BOTTOMLEFT", x, y)
      dot:Show()
    end

    for i = 1, #coords - 1 do
      local p1, p2 = coords[i], coords[i + 1]
      local line = GetOrCreateLine(i)
      local c = TIER_COLORS[p2.pt.tier] or Colors.cyan
      line:SetColorTexture(c[1], c[2], c[3], 0.9)
      line:SetStartPoint("BOTTOMLEFT", plot, p1.x, p1.y)
      line:SetEndPoint("BOTTOMLEFT", plot, p2.x, p2.y)
      line:Show()
    end
    frame.coords = coords

    -- X-axis labels (start, mid, end)
    local xIndices = { 1, math.ceil(#displayPts / 2), #displayPts }
    for idxNum, ptIdx in ipairs(xIndices) do
      local c = coords[ptIdx]
      if c then
        local xl = GetOrCreateXLabel(idxNum)
        local tParts = Utils.GetDisplayTimeParts(c.pt.t)
        xl:ClearAllPoints()
        xl:SetPoint("TOP", plot, "BOTTOMLEFT", c.x, -8)
        xl:SetText(string.format("%02d/%02d %02d:%02d", tParts.month, tParts.day, tParts.hour, tParts.min))
        xl:Show()
      end
    end
  end

  function frame:SetBarData(bars, peakKey, lowKey)
    ClearVisuals()
    if not bars or #bars == 0 then
      frame:ShowEmpty("No trend data recorded for this item yet.")
      return
    end

    local hasAny = false
    local maxAvg = 0
    for _, b in ipairs(bars) do
      if b.avg and b.avg > 0 then
        hasAny = true
        if b.avg > maxAvg then maxAvg = b.avg end
      end
    end

    if not hasAny then
      frame:ShowEmpty("No trend data recorded for this item yet.")
      return
    end

    frame.mode = "bar"
    frame.barData = bars

    local w = plot:GetWidth()
    local h = plot:GetHeight()
    if w <= 10 or h <= 10 then return end

    local minP = 0
    local maxP = maxAvg * 1.15
    DrawGrid(minP, maxP)

    local n = #bars
    local slotW = w / n
    local barW = math.max(6, math.min(36, slotW * 0.68))

    for i, b in ipairs(bars) do
      local centerX = (i - 0.5) * slotW
      local bl = GetOrCreateBarLabel(i)
      bl:ClearAllPoints()
      bl:SetPoint("TOP", plot, "BOTTOMLEFT", centerX, -8)
      bl:SetText(b.label)
      bl:Show()

      local bar = GetOrCreateBar(i)
      if b.avg and b.avg > 0 then
        local barH = math.max(3, (b.avg / maxP) * h)
        local color = Colors.cyan
        local tagText = nil
        if b.key == peakKey then
          color = Colors.pink
          tagText = "HIGH"
        elseif b.key == lowKey then
          color = Colors.green
          tagText = "LOW"
        end

        bar:ClearAllPoints()
        bar:SetSize(barW, barH)
        bar:SetPoint("BOTTOM", plot, "BOTTOMLEFT", centerX, 0)
        bar:SetBackdropColor(color[1], color[2], color[3], 0.85)
        bar:SetBackdropBorderColor(color[1], color[2], color[3], 1)
        bar:Show()

        if tagText then
          local tag = GetOrCreateBarTag(i)
          tag:ClearAllPoints()
          tag:SetPoint("BOTTOM", bar, "TOP", 0, 3)
          tag:SetTextColor(color[1], color[2], color[3], 1)
          tag:SetText(tagText)
          tag:Show()
        end
      else
        -- Muted stub for empty hours/days
        bar:ClearAllPoints()
        bar:SetSize(barW, 2)
        bar:SetPoint("BOTTOM", plot, "BOTTOMLEFT", centerX, 0)
        bar:SetBackdropColor(Colors.border[1], Colors.border[2], Colors.border[3], 0.4)
        bar:SetBackdropBorderColor(Colors.border[1], Colors.border[2], Colors.border[3], 0.4)
        bar:Show()
      end
    end
  end

  -- Interactive mouseover tooltip (throttled & only redrawn when hovered item changes)
  plot:EnableMouse(true)
  local lastHoverKey = nil
  local hoverElapsed = 0

  plot:SetScript("OnLeave", function()
    lastHoverKey = nil
    frame.crosshair:Hide()
    GameTooltip:Hide()
  end)

  plot:SetScript("OnUpdate", function(self, elapsed)
    hoverElapsed = hoverElapsed + (elapsed or 0)
    if hoverElapsed < 0.05 then return end
    hoverElapsed = 0

    if not self:IsMouseOver() then
      if lastHoverKey ~= nil or frame.crosshair:IsShown() then
        lastHoverKey = nil
        frame.crosshair:Hide()
        GameTooltip:Hide()
      end
      return
    end

    local cx = GetCursorPosition()
    local scale = self:GetEffectiveScale()
    cx = cx / scale
    local left = self:GetLeft()
    if not left then return end

    local relX = cx - left
    local timeLabel = Utils.GetTimeModeLabel()

    if frame.mode == "line" and frame.coords and #frame.coords > 0 then
      local best, bestDist, bestIdx
      for idx, c in ipairs(frame.coords) do
        local d = math.abs(c.x - relX)
        if not bestDist or d < bestDist then
          bestDist = d
          best = c
          bestIdx = idx
        end
      end
      if best then
        local hoverKey = "line:" .. tostring(bestIdx)
        if hoverKey == lastHoverKey then return end
        lastHoverKey = hoverKey

        frame.crosshair:ClearAllPoints()
        frame.crosshair:SetPoint("TOP", plot, "TOPLEFT", best.x, 0)
        frame.crosshair:SetPoint("BOTTOM", plot, "BOTTOMLEFT", best.x, 0)
        frame.crosshair:Show()

        local pt = best.pt
        local tParts = Utils.GetDisplayTimeParts(pt.t)
        local timeStr = string.format("%04d-%02d-%02d %02d:%02d (%s)", tParts.year, tParts.month, tParts.day, tParts.hour, tParts.min, timeLabel)

        GameTooltip:SetOwner(plot, "ANCHOR_CURSOR")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(TIER_NAMES[pt.tier] or "Price", 0.4, 0.85, 0.94)
        GameTooltip:AddDoubleLine("Price:", Utils.FormatMoney(pt.p), 0.7, 0.7, 0.7, 1, 1, 1)
        if pt.min and pt.max and pt.min ~= pt.max then
          GameTooltip:AddDoubleLine("Range:", Utils.FormatMoney(pt.min) .. " - " .. Utils.FormatMoney(pt.max), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        if pt.a and pt.a > 0 then
          GameTooltip:AddDoubleLine("Available:", tostring(pt.a), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        GameTooltip:AddLine(timeStr, 0.46, 0.44, 0.37)
        GameTooltip:Show()
      end
    elseif frame.mode == "bar" and frame.barData and #frame.barData > 0 then
      local w = plot:GetWidth()
      local slotW = w / #frame.barData
      local idx = math.max(1, math.min(#frame.barData, math.floor(relX / slotW) + 1))
      local hoverKey = "bar:" .. tostring(idx)
      if hoverKey == lastHoverKey then return end
      lastHoverKey = hoverKey

      local b = frame.barData[idx]
      if b then
        GameTooltip:SetOwner(plot, "ANCHOR_CURSOR")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(string.format("%s (%s)", b.title or b.label, timeLabel), 0.4, 0.85, 0.94)
        if b.avg and b.avg > 0 then
          GameTooltip:AddDoubleLine("Average:", Utils.FormatMoney(b.avg), 0.7, 0.7, 0.7, 1, 1, 1)
          GameTooltip:AddDoubleLine("Lowest:", Utils.FormatMoney(b.min), 0.7, 0.7, 0.7, 1, 1, 1)
          GameTooltip:AddDoubleLine("Highest:", Utils.FormatMoney(b.max), 0.7, 0.7, 0.7, 1, 1, 1)
          GameTooltip:AddDoubleLine("Samples:", tostring(b.count), 0.7, 0.7, 0.7, 1, 1, 1)
        else
          GameTooltip:AddLine("No scans recorded in this slot.", 0.46, 0.44, 0.37)
        end
        GameTooltip:Show()
      end
    end
  end)

  return frame
end
