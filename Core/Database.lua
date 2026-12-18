local _, ns = ...
local DB = {}
ns.DB = DB

local Constants = ns.Constants
local Utils = ns.Utils
local OutlierFilter = ns.OutlierFilter

function DB.Initialize()
  if not AUCTRENDS_CONFIG then
    AUCTRENDS_CONFIG = {}
  end
  for k, v in pairs(ns.DefaultConfig) do
    if AUCTRENDS_CONFIG[k] == nil then
      AUCTRENDS_CONFIG[k] = v
    end
  end

  if not AUCTRENDS_CHAR_CONFIG then
    AUCTRENDS_CHAR_CONFIG = {}
  end

  if not AUCTRENDS_DB then
    AUCTRENDS_DB = {
      version = 1,
      datasets = {},
      favorites = {},
    }
  end
  AUCTRENDS_DB.datasets = AUCTRENDS_DB.datasets or {}
  AUCTRENDS_DB.favorites = AUCTRENDS_DB.favorites or {}
  AUCTRENDS_DB.itemNames = AUCTRENDS_DB.itemNames or {}

  -- Ensure current faction dataset exists (only once GetRealmName() is valid)
  local realm = GetRealmName()
  if realm and realm ~= "" then
    local defaultKey = Utils.GetDefaultFactionDatasetKey()
    if not AUCTRENDS_DB.datasets[defaultKey] then
      AUCTRENDS_DB.datasets[defaultKey] = { items = {} }
    end

    -- Clean up empty placeholder dataset if created before GetRealmName() was ready
    local faction = UnitFactionGroup("player") or "Neutral"
    local badKey = " - " .. faction
    if AUCTRENDS_DB.datasets[badKey] and next(AUCTRENDS_DB.datasets[badKey].items or {}) == nil then
      AUCTRENDS_DB.datasets[badKey] = nil
    end

    if not AUCTRENDS_CONFIG.selectedDataset or AUCTRENDS_CONFIG.selectedDataset == badKey or not AUCTRENDS_DB.datasets[AUCTRENDS_CONFIG.selectedDataset] then
      AUCTRENDS_CONFIG.selectedDataset = defaultKey
    end
  end
end

function DB.GetDataset(datasetKey)
  datasetKey = datasetKey or AUCTRENDS_CONFIG.selectedDataset or Utils.GetDefaultFactionDatasetKey()
  if not AUCTRENDS_DB.datasets[datasetKey] then
    AUCTRENDS_DB.datasets[datasetKey] = { items = {} }
  end
  return AUCTRENDS_DB.datasets[datasetKey], datasetKey
end

function DB.GetAvailableDatasets()
  local list = {}
  local seen = {}
  local defaultKey = Utils.GetDefaultFactionDatasetKey()
  local neutralKey = Utils.GetDatasetKey(true)

  for _, k in ipairs({ defaultKey, neutralKey }) do
    if not seen[k] then
      seen[k] = true
      table.insert(list, k)
    end
  end

  for key in pairs(AUCTRENDS_DB.datasets or {}) do
    if not seen[key] then
      seen[key] = true
      table.insert(list, key)
    end
  end
  table.sort(list)
  return list
end

-- Compute recent median price from raw points (used for single-listing bait check)
function DB.GetRecentMedian(itemRecord)
  if not itemRecord or not itemRecord.raw or #itemRecord.raw < 3 then
    return nil
  end
  local prices = {}
  local startIdx = math.max(1, #itemRecord.raw - 14)
  for i = startIdx, #itemRecord.raw do
    table.insert(prices, itemRecord.raw[i].p)
  end
  table.sort(prices)
  local mid = math.ceil(#prices / 2)
  return prices[mid]
end

-- Merge points into bucketed array (daily or weekly) using weighted average
local function MergeIntoBuckets(buckets, newBucketsByKey)
  local byTime = {}
  for _, b in ipairs(buckets) do
    byTime[b.t] = b
  end

  for bucketTs, agg in pairs(newBucketsByKey) do
    local existing = byTime[bucketTs]
    if existing then
      local totalN = (existing.n or 1) + agg.n
      existing.p = math.floor(((existing.p * (existing.n or 1)) + agg.sumP) / totalN + 0.5)
      existing.a = math.floor(((existing.a * (existing.n or 1)) + agg.sumA) / totalN + 0.5)
      existing.min = math.min(existing.min or existing.p, agg.min)
      existing.max = math.max(existing.max or existing.p, agg.max)
      existing.n = totalN
    else
      local entry = {
        t = bucketTs,
        p = math.floor(agg.sumP / agg.n + 0.5),
        min = agg.min,
        max = agg.max,
        a = math.floor(agg.sumA / agg.n + 0.5),
        n = agg.n,
      }
      table.insert(buckets, entry)
      byTime[bucketTs] = entry
    end
  end

  table.sort(buckets, function(a, b) return a.t < b.t end)
end

-- Compact 1 month+ raw -> daily, and 2 months+ daily -> weekly
function DB.CompactItemRecord(itemRecord, now)
  if not itemRecord then return end
  now = now or time()

  local dailyCutoff = now - Constants.DAILY_COMPACT_AGE
  local weeklyCutoff = now - Constants.WEEKLY_COMPACT_AGE

  -- 1) Raw -> Daily (>= 30 days old)
  if itemRecord.raw and #itemRecord.raw > 0 then
    local keepRaw = {}
    local toDaily = {}
    for _, pt in ipairs(itemRecord.raw) do
      if pt.t < dailyCutoff then
        local dayTs = math.floor(pt.t / Constants.SECONDS_PER_DAY) * Constants.SECONDS_PER_DAY
        local agg = toDaily[dayTs]
        if not agg then
          agg = { sumP = 0, sumA = 0, min = pt.p, max = pt.p, n = 0 }
          toDaily[dayTs] = agg
        end
        agg.sumP = agg.sumP + pt.p
        agg.sumA = agg.sumA + (pt.a or 0)
        agg.min = math.min(agg.min, pt.p)
        agg.max = math.max(agg.max, pt.p)
        agg.n = agg.n + 1
      else
        table.insert(keepRaw, pt)
      end
    end
    if next(toDaily) ~= nil then
      itemRecord.raw = keepRaw
      itemRecord.daily = itemRecord.daily or {}
      MergeIntoBuckets(itemRecord.daily, toDaily)
    end
  end

  -- 2) Daily -> Weekly (>= 60 days old)
  if itemRecord.daily and #itemRecord.daily > 0 then
    local keepDaily = {}
    local toWeekly = {}
    local weekSec = Constants.SECONDS_PER_DAY * 7
    for _, pt in ipairs(itemRecord.daily) do
      if pt.t < weeklyCutoff then
        local weekTs = math.floor(pt.t / weekSec) * weekSec
        local agg = toWeekly[weekTs]
        local n = pt.n or 1
        if not agg then
          agg = { sumP = 0, sumA = 0, min = pt.min or pt.p, max = pt.max or pt.p, n = 0 }
          toWeekly[weekTs] = agg
        end
        agg.sumP = agg.sumP + (pt.p * n)
        agg.sumA = agg.sumA + ((pt.a or 0) * n)
        agg.min = math.min(agg.min, pt.min or pt.p)
        agg.max = math.max(agg.max, pt.max or pt.p)
        agg.n = agg.n + n
      else
        table.insert(keepDaily, pt)
      end
    end
    if next(toWeekly) ~= nil then
      itemRecord.daily = keepDaily
      itemRecord.weekly = itemRecord.weekly or {}
      MergeIntoBuckets(itemRecord.weekly, toWeekly)
    end
  end
end

function DB.CompactAllDatasets()
  local now = time()
  for _, ds in pairs(AUCTRENDS_DB.datasets or {}) do
    for _, rec in pairs(ds.items or {}) do
      DB.CompactItemRecord(rec, now)
    end
  end
end

function DB.ResetAllPriceData()
  if not AUCTRENDS_DB or not AUCTRENDS_DB.datasets then return end
  for _, ds in pairs(AUCTRENDS_DB.datasets) do
    ds.items = {}
  end
end

-- Generate 3 months (90 days) of realistic simulated data for Tender Wolf Meat (itemID 18045)
function DB.SimulateTenderWolfMeat(datasetKey)
  local ds, resolvedKey = DB.GetDataset(datasetKey)
  local dbKey = "18045"
  AUCTRENDS_DB.itemNames = AUCTRENDS_DB.itemNames or {}
  AUCTRENDS_DB.itemNames[18045] = "Tender Wolf Meat"

  local now = time()
  local rec = { raw = {}, daily = {}, weekly = {} }

  -- Helper for realistic hourly & weekday price curve centered around 700c (7s)
  local function SimPrice(ts, trendShift)
    local tParts = Utils.GetDisplayTimeParts(ts)
    local h = tParts.hour
    local w = (tParts.wday or 1) - 1 -- 0=Sun..6=Sat

    -- Daily curve: low ~05:00-07:00 (-22%), peak ~19:00-21:00 (+26%)
    local hourFactor = -0.22 * math.cos((h - 6) * math.pi / 12)
    -- Weekly curve: cheaper mid-week (Tue/Wed/Thu), pricier Fri/Sat/Sun
    local weekOffsets = { [0] = 0.14, [1] = -0.02, [2] = -0.08, [3] = -0.12, [4] = -0.06, [5] = 0.08, [6] = 0.12 }
    local weekFactor = weekOffsets[w] or 0
    -- Deterministic pseudo-noise
    local noise = (((ts / 3600) * 37) % 13 - 6) * 0.012

    local base = 700 + (trendShift or 0)
    local price = math.floor(base * (1 + hourFactor + weekFactor + noise) + 0.5)
    return math.max(350, price)
  end

  -- 1) 60-90 days ago -> weekly buckets
  local weekSec = Constants.SECONDS_PER_DAY * 7
  for wIdx = 12, 9, -1 do
    local wTs = math.floor((now - wIdx * weekSec) / weekSec) * weekSec
    local baseP = 580 + (12 - wIdx) * 25
    table.insert(rec.weekly, {
      t = wTs,
      p = baseP,
      min = math.floor(baseP * 0.78),
      max = math.floor(baseP * 1.24),
      a = 45 + (wIdx * 3),
      n = 40,
    })
  end

  -- 2) 30-59 days ago -> daily buckets
  for dIdx = 59, 30, -1 do
    local dTs = math.floor((now - dIdx * Constants.SECONDS_PER_DAY) / Constants.SECONDS_PER_DAY) * Constants.SECONDS_PER_DAY
    local p = SimPrice(dTs + 15 * 3600, -(dIdx - 30) * 2)
    table.insert(rec.daily, {
      t = dTs,
      p = p,
      min = math.floor(p * 0.80),
      max = math.floor(p * 1.22),
      a = 30 + (dIdx % 35),
      n = 8,
    })
  end

  -- 3) 0-29 days ago -> raw points every 2 hours
  local totalHours = 29 * 24
  for hBack = totalHours, 2, -2 do
    local ts = now - (hBack * 3600)
    local p = SimPrice(ts, 0)
    local avail = 20 + ((hBack * 7) % 60)
    table.insert(rec.raw, { t = ts, p = p, a = avail })
  end

  -- Latest point right now at 7s (700c)
  table.insert(rec.raw, { t = now, p = 700, a = 42 })

  ds.items[dbKey] = rec
  return resolvedKey, dbKey
end

function DB.RecordItemScan(datasetKey, dbKey, listings, now)
  if not dbKey or not listings or #listings == 0 then return end
  now = now or time()

  local ds = DB.GetDataset(datasetKey)
  local rec = ds.items[dbKey]
  if not rec then
    rec = { raw = {}, daily = {}, weekly = {} }
    ds.items[dbKey] = rec
  end

  -- Avoid duplicate spam within MIN_RECORD_INTERVAL
  local lastRaw = rec.raw[#rec.raw]
  if lastRaw and (now - lastRaw.t) < Constants.MIN_RECORD_INTERVAL then
    return
  end

  local recentMedian = DB.GetRecentMedian(rec)
  local enableProtection = AUCTRENDS_CONFIG.outlierProtection ~= false
  local safePrice, totalAvail = OutlierFilter.ComputeSafePrice(listings, recentMedian, enableProtection)

  if not safePrice or safePrice <= 0 then
    return
  end

  table.insert(rec.raw, {
    t = now,
    p = safePrice,
    a = totalAvail,
  })

  DB.CompactItemRecord(rec, now)
end

-- Hook Auctionator.Database:ProcessScan so every scan (full or search) is captured
local scanTicker = nil
function DB.HookAuctionator()
  if not Auctionator or not Auctionator.Database or not Auctionator.Database.ProcessScan then
    return false
  end

  hooksecurefunc(Auctionator.Database, "ProcessScan", function(_, itemIndexes)
    if type(itemIndexes) ~= "table" then return end

    -- Snapshot datasetKey right when scan processes (while still at the AH)
    local datasetKey = Utils.GetDatasetKey()
    local now = time()
    local keys = {}
    for k in pairs(itemIndexes) do
      table.insert(keys, k)
    end
    if #keys == 0 then return end

    if scanTicker then
      scanTicker:Cancel()
      scanTicker = nil
    end

    local idx = 1
    local STEP = 250
    scanTicker = C_Timer.NewTicker(0, function()
      local limit = math.min(idx + STEP - 1, #keys)
      for i = idx, limit do
        local dbKey = keys[i]
        DB.RecordItemScan(datasetKey, dbKey, itemIndexes[dbKey], now)
      end
      idx = limit + 1
      if idx > #keys then
        scanTicker:Cancel()
        scanTicker = nil
        if ns.MainFrame and ns.MainFrame.frame and ns.MainFrame.frame:IsShown() then
          ns.MainFrame:Refresh()
        end
      end
    end)
  end)

  return true
end

-- Favorites management & Auctionator import
function DB.IsFavorite(dbKey)
  return AUCTRENDS_DB.favorites and AUCTRENDS_DB.favorites[dbKey] == true
end

function DB.SetFavorite(dbKey, isFav)
  if not dbKey then return end
  AUCTRENDS_DB.favorites = AUCTRENDS_DB.favorites or {}
  if isFav then
    AUCTRENDS_DB.favorites[dbKey] = true
  else
    AUCTRENDS_DB.favorites[dbKey] = nil
  end
end

function DB.ToggleFavorite(dbKey)
  DB.SetFavorite(dbKey, not DB.IsFavorite(dbKey))
  return DB.IsFavorite(dbKey)
end

-- Imports any new/missing favorites from Auctionator every time AucTrends is opened
function DB.ImportAuctionatorFavorites()
  if not Auctionator then return 0 end
  local imported = 0

  -- 1) Modern Auctionator Groups ("FAVOURITES")
  if Auctionator.Groups and Auctionator.Groups.GetGroupList then
    local ok, list = pcall(Auctionator.Groups.GetGroupList, "FAVOURITES")
    if ok and type(list) == "table" then
      for _, itemLink in ipairs(list) do
        local dbKey = Utils.NormalizeDBKey(itemLink)
        if dbKey and not AUCTRENDS_DB.favorites[dbKey] then
          AUCTRENDS_DB.favorites[dbKey] = true
          imported = imported + 1
        end
      end
    end
  end

  -- 2) Legacy SELLING_FAVOURITE_KEYS config
  if Auctionator.Config and Auctionator.Config.Get and Auctionator.Config.Options and Auctionator.Config.Options.SELLING_FAVOURITE_KEYS then
    local ok, favTable = pcall(Auctionator.Config.Get, Auctionator.Config.Options.SELLING_FAVOURITE_KEYS)
    if ok and type(favTable) == "table" then
      for key, data in pairs(favTable) do
        local linkOrKey = (type(data) == "table" and data.itemLink) or key
        local dbKey = Utils.NormalizeDBKey(linkOrKey)
        if dbKey and not AUCTRENDS_DB.favorites[dbKey] then
          AUCTRENDS_DB.favorites[dbKey] = true
          imported = imported + 1
        end
      end
    end
  end

  return imported
end

-- Build searchable list of all known items (Auctionator DB + AucTrends DB + Favorites)
function DB.GetAllItemKeys(datasetKey)
  local seen = {}
  local result = {}

  local function AddKey(k)
    if k and not seen[k] and Utils.GetItemIDFromKey(k) then
      seen[k] = true
      table.insert(result, k)
    end
  end

  -- 1) AucTrends recorded items in selected dataset
  local ds = DB.GetDataset(datasetKey)
  for k in pairs(ds.items or {}) do
    AddKey(k)
  end

  -- 2) Favorites
  for k in pairs(AUCTRENDS_DB.favorites or {}) do
    AddKey(k)
  end

  -- 3) Auctionator price database for current realm+faction (or all realms in AUCTIONATOR_PRICE_DATABASE)
  if AUCTIONATOR_PRICE_DATABASE then
    local aucRoot = Auctionator and Auctionator.Variables and Auctionator.Variables.GetConnectedRealmRoot and Auctionator.Variables.GetConnectedRealmRoot()
    if aucRoot and type(AUCTIONATOR_PRICE_DATABASE[aucRoot]) == "table" then
      for k in pairs(AUCTIONATOR_PRICE_DATABASE[aucRoot]) do
        if k ~= "__dbversion" then
          AddKey(k)
        end
      end
    else
      for rootKey, tbl in pairs(AUCTIONATOR_PRICE_DATABASE) do
        if rootKey ~= "__dbversion" and type(tbl) == "table" then
          for k in pairs(tbl) do
            if k ~= "__dbversion" then
              AddKey(k)
            end
          end
        end
      end
    end
  end

  return result
end

function DB.HasData(datasetKey, dbKey)
  local ds = DB.GetDataset(datasetKey)
  local rec = ds.items[dbKey]
  if not rec then return false end
  return (#(rec.raw or {}) + #(rec.daily or {}) + #(rec.weekly or {})) > 0
end

function DB.GetLatestPrice(datasetKey, dbKey)
  local ds = DB.GetDataset(datasetKey)
  local rec = ds.items[dbKey]
  if not rec then return nil end
  if rec.raw and #rec.raw > 0 then
    return rec.raw[#rec.raw].p, rec.raw[#rec.raw].t
  elseif rec.daily and #rec.daily > 0 then
    return rec.daily[#rec.daily].p, rec.daily[#rec.daily].t
  elseif rec.weekly and #rec.weekly > 0 then
    return rec.weekly[#rec.weekly].p, rec.weekly[#rec.weekly].t
  end
  return nil
end

-- Combined chronological price history (weekly -> daily -> raw), enforcing >= 1h spacing
function DB.GetCombinedHistory(datasetKey, dbKey)
  local ds = DB.GetDataset(datasetKey)
  local rec = ds.items[dbKey]
  if not rec then return {} end

  local points = {}
  for _, pt in ipairs(rec.weekly or {}) do
    table.insert(points, { t = pt.t, p = pt.p, min = pt.min or pt.p, max = pt.max or pt.p, a = pt.a, tier = "weekly" })
  end
  for _, pt in ipairs(rec.daily or {}) do
    table.insert(points, { t = pt.t, p = pt.p, min = pt.min or pt.p, max = pt.max or pt.p, a = pt.a, tier = "daily" })
  end

  local lastRawT = nil
  for _, pt in ipairs(rec.raw or {}) do
    if not lastRawT or (pt.t - lastRawT) >= Constants.MIN_RECORD_INTERVAL then
      table.insert(points, { t = pt.t, p = pt.p, min = pt.p, max = pt.p, a = pt.a, tier = "raw" })
      lastRawT = pt.t
    end
  end

  table.sort(points, function(a, b) return a.t < b.t end)
  return points
end

-- Hourly trends (0..23) using Realm Time or configured Local Time
function DB.GetHourlyTrends(datasetKey, dbKey)
  local ds = DB.GetDataset(datasetKey)
  local rec = ds.items[dbKey]
  local buckets = {}
  for h = 0, 23 do
    buckets[h] = { hour = h, sum = 0, count = 0, min = nil, max = nil, avg = nil }
  end

  if rec and rec.raw then
    for _, pt in ipairs(rec.raw) do
      local tParts = Utils.GetDisplayTimeParts(pt.t)
      local h = tParts.hour
      local b = buckets[h]
      b.sum = b.sum + pt.p
      b.count = b.count + 1
      b.min = b.min and math.min(b.min, pt.p) or pt.p
      b.max = b.max and math.max(b.max, pt.p) or pt.p
    end
  end

  local peakHour, lowHour
  local peakVal, lowVal
  for h = 0, 23 do
    local b = buckets[h]
    if b.count > 0 then
      b.avg = math.floor(b.sum / b.count + 0.5)
      if not peakVal or b.avg > peakVal then
        peakVal = b.avg
        peakHour = h
      end
      if not lowVal or b.avg < lowVal then
        lowVal = b.avg
        lowHour = h
      end
    end
  end

  return buckets, peakHour, lowHour
end

-- Weekly trends (Mon..Sun) using raw + daily points
function DB.GetWeeklyTrends(datasetKey, dbKey)
  local ds = DB.GetDataset(datasetKey)
  local rec = ds.items[dbKey]
  local buckets = {}
  for _, w in ipairs(Constants.WEEKDAY_ORDER) do
    buckets[w] = { wday = w, name = Constants.WEEKDAY_NAMES[w], sum = 0, count = 0, min = nil, max = nil, avg = nil }
  end

  local function AddPoint(t, p)
    local tParts = Utils.GetDisplayTimeParts(t)
    local w = (tParts.wday or 1) - 1 -- Lua date("*t").wday is 1=Sun..7=Sat -> 0=Sun..6=Sat
    local b = buckets[w]
    if b then
      b.sum = b.sum + p
      b.count = b.count + 1
      b.min = b.min and math.min(b.min, p) or p
      b.max = b.max and math.max(b.max, p) or p
    end
  end

  if rec then
    for _, pt in ipairs(rec.raw or {}) do
      AddPoint(pt.t, pt.p)
    end
    for _, pt in ipairs(rec.daily or {}) do
      AddPoint(pt.t, pt.p)
    end
  end

  local peakDay, lowDay
  local peakVal, lowVal
  for _, w in ipairs(Constants.WEEKDAY_ORDER) do
    local b = buckets[w]
    if b.count > 0 then
      b.avg = math.floor(b.sum / b.count + 0.5)
      if not peakVal or b.avg > peakVal then
        peakVal = b.avg
        peakDay = w
      end
      if not lowVal or b.avg < lowVal then
        lowVal = b.avg
        lowDay = w
      end
    end
  end

  return buckets, peakDay, lowDay
end
