local _, ns = ...
local OutlierFilter = {}
ns.OutlierFilter = OutlierFilter

-- Given a list of { price = number, available = number } for a single item in a scan,
-- returns: filteredMinPrice, totalAvailable, wasFiltered
function OutlierFilter.ComputeSafePrice(listings, recentMedian, enableProtection)
  if not listings or #listings == 0 then
    return nil, 0, false
  end

  local valid = {}
  local totalAvailable = 0
  for i = 1, #listings do
    local entry = listings[i]
    if entry.price and entry.price > 0 and entry.available and entry.available > 0 then
      table.insert(valid, { price = entry.price, available = entry.available })
      totalAvailable = totalAvailable + entry.available
    end
  end

  if #valid == 0 then
    return nil, 0, false
  end

  table.sort(valid, function(a, b) return a.price < b.price end)

  if not enableProtection then
    return valid[1].price, totalAvailable, false
  end

  local n = #valid

  -- Case 1: Single listing -> compare against recent historical median if available
  if n == 1 then
    if recentMedian and recentMedian > 0 then
      if valid[1].price < (recentMedian * ns.Constants.HISTORICAL_BAIT_RATIO) then
        -- Suspiciously cheap single listing compared to established history: skip recording
        return nil, totalAvailable, true
      end
    end
    return valid[1].price, totalAvailable, false
  end

  -- Case 2: Two listings -> if cheapest is < 30% of second and has <= quantity, treat as bait
  if n == 2 then
    if valid[1].price < (valid[2].price * 0.30) and valid[1].available <= valid[2].available then
      return valid[2].price, totalAvailable, true
    end
    return valid[1].price, totalAvailable, false
  end

  -- Case 3: 3+ listings -> compute median of the cheapest up to 25 listings
  -- (Using cheapest <= 25 avoids huge overpriced walls at the top skewing the reference)
  local sampleCount = math.min(n, 25)
  local midIdx = math.ceil(sampleCount / 2)
  local refPrice
  if sampleCount % 2 == 1 then
    refPrice = valid[midIdx].price
  else
    refPrice = (valid[midIdx].price + valid[midIdx + 1].price) / 2
  end

  local threshold = refPrice * ns.Constants.OUTLIER_RATIO_THRESHOLD
  local maxBaitQty = totalAvailable * ns.Constants.OUTLIER_MAX_QTY_SHARE

  local skippedQty = 0
  for i = 1, n do
    local p = valid[i].price
    local q = valid[i].available
    if p < threshold and (skippedQty + q) <= maxBaitQty and i < n then
      skippedQty = skippedQty + q
    else
      return p, totalAvailable, (i > 1)
    end
  end

  return valid[1].price, totalAvailable, false
end
