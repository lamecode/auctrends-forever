local ADDON_NAME, ns = ...
ns.ADDON_NAME = ADDON_NAME

AucTrends = AucTrends or {}
AucTrends.ns = ns

ns.Constants = {
  -- Retention thresholds (in seconds)
  SECONDS_PER_HOUR = 3600,
  SECONDS_PER_DAY = 86400,
  DAILY_COMPACT_AGE = 30 * 86400,   -- 1 month+ -> merge into daily price
  WEEKLY_COMPACT_AGE = 60 * 86400,  -- 2 months+ -> merge into weekly price

  -- Outlier / bait-listing protection
  OUTLIER_RATIO_THRESHOLD = 0.35,   -- Ignore listings below 35% of local market reference
  OUTLIER_MAX_QTY_SHARE = 0.20,     -- Only treat as bait if < 20% of total listed quantity
  HISTORICAL_BAIT_RATIO = 0.25,     -- Single-listing fallback vs recent median

  -- Minimum interval between two raw points for the same item (1 hour)
  MIN_RECORD_INTERVAL = 3600,       -- 1 hour

  -- Weekday names (Lua date("%w"): 0=Sun..6=Sat; we display Mon..Sun)
  WEEKDAY_ORDER = { 1, 2, 3, 4, 5, 6, 0 },
  WEEKDAY_NAMES = {
    [0] = "Sun",
    [1] = "Mon",
    [2] = "Tue",
    [3] = "Wed",
    [4] = "Thu",
    [5] = "Fri",
    [6] = "Sat",
  },
}

-- Monokai Color Palette (RGBA 0..1 and Hex)
ns.Colors = {
  bg          = { 0x27/255, 0x28/255, 0x22/255, 0.97 }, -- #272822
  bgDark      = { 0x1E/255, 0x1F/255, 0x1C/255, 0.98 }, -- #1E1F1C
  surface     = { 0x2E/255, 0x2F/255, 0x2A/255, 1.00 }, -- #2E2F2A
  surfaceHover= { 0x3E/255, 0x3D/255, 0x32/255, 1.00 }, -- #3E3D32
  border      = { 0x49/255, 0x48/255, 0x3E/255, 1.00 }, -- #49483E
  text        = { 0xF8/255, 0xF8/255, 0xF2/255, 1.00 }, -- #F8F8F2
  muted       = { 0x75/255, 0x71/255, 0x5E/255, 1.00 }, -- #75715E
  pink        = { 0xF9/255, 0x26/255, 0x72/255, 1.00 }, -- #F92672
  green       = { 0xA6/255, 0xE2/255, 0x2E/255, 1.00 }, -- #A6E22E
  cyan        = { 0x66/255, 0xD9/255, 0xEF/255, 1.00 }, -- #66D9EF
  orange      = { 0xFD/255, 0x97/255, 0x1F/255, 1.00 }, -- #FD971F
  yellow      = { 0xE6/255, 0xDB/255, 0x74/255, 1.00 }, -- #E6DB74
  purple      = { 0xAE/255, 0x81/255, 0xFF/255, 1.00 }, -- #AE81FF

  hex = {
    bg     = "272822",
    text   = "F8F8F2",
    muted  = "75715E",
    pink   = "F92672",
    green  = "A6E22E",
    cyan   = "66D9EF",
    orange = "FD971F",
    yellow = "E6DB74",
    purple = "AE81FF",
  },
}

ns.DefaultConfig = {
  useLocalTime = false,
  localTimeOffsetHours = 0,
  outlierProtection = true,
  minimapAngle = 225,
  minimapHidden = false,
  selectedDataset = nil,
}
