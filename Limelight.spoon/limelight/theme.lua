-- Canvas side of the "Stage light" tokens in docs/design/visual-proposal.html.
-- The webview side is web/theme.css; a color changed here changes there too.
local theme = {}

-- The Spoon's folder, which holds icons/ and web/ next to limelight/.
theme.root = hs.spoons.scriptPath():match("^(.*/)limelight/$")

local function hex(value, alpha)
  local number = tonumber(value:sub(2), 16)
  return {
    red = (number >> 16) / 255,
    green = ((number >> 8) & 255) / 255,
    blue = (number & 255) / 255,
    alpha = alpha or 1,
  }
end

-- Overlays sit on top of other apps' windows, which stay dark or light on
-- their own, so they look the same in both appearances.
theme.overlay = {
  accent = hex("#8CC2FF"),
  onAccent = hex("#03182F"),
  glow = hex("#8CC2FF", 0.42),
  fill = hex("#181716", 0.90),
  ring = hex("#FFFFFF", 0.14),
  text = hex("#FFFFFF"),
  textSecondary = hex("#FFFFFF", 0.62),
  key = hex("#FFFFFF", 0.10),
  scrim = hex("#060606", 0.46),
  hairline = hex("#000000", 0.55),
  shadow = hex("#000000", 0.45),
}

local surfaces = {
  light = {
    surface = hex("#FAF9F7"),
    raised = hex("#FFFFFF"),
    ring = hex("#281E0A", 0.16),
    edge = hex("#FFFFFF", 0.70),
    hairline = hex("#281E0A", 0.09),
    text = hex("#1C1A17"),
    textSecondary = hex("#6E6A63"),
    textTertiary = hex("#9C978F"),
    accent = hex("#2F7CF6"),
    accentStrong = hex("#1559C7"),
    onAccent = hex("#FFFFFF"),
    shadow = hex("#1E1400", 0.30),
  },
  dark = {
    surface = hex("#1D1C1B"),
    raised = hex("#292826"),
    ring = hex("#000000", 0.65),
    edge = hex("#FFFFFF", 0.075),
    hairline = hex("#FFFFFF", 0.075),
    text = hex("#F3F1EE"),
    textSecondary = hex("#A39F98"),
    textTertiary = hex("#6F6B65"),
    accent = hex("#86BDFF"),
    accentStrong = hex("#A3CEFF"),
    onAccent = hex("#03182F"),
    shadow = hex("#000000", 0.72),
  },
}

-- Canvases address fonts by name; these are the system font's own faces,
-- so they work without Apple's SF Pro fonts installed.
theme.font = {
  regular = ".AppleSystemUIFont",
  medium = ".AppleSystemUIFontMedium",
  semibold = ".AppleSystemUIFontDemi",
  rounded = ".AppleSystemUIFontRounded-Semibold",
  roundedBold = ".AppleSystemUIFontRounded-Bold",
}

theme.radius = { window = 12, badge = 13, badgeHighlighted = 16, toast = 12, modeToast = 14, segment = 10 }

theme.outlineWidth = 3

local PREFERENCE_KEY = "limelight.appearance"

local defaultPreference = "dark"

function theme.setup(preference)
  defaultPreference = preference
end

function theme.preference()
  return hs.settings.get(PREFERENCE_KEY) or defaultPreference
end

function theme.setPreference(preference)
  hs.settings.set(PREFERENCE_KEY, preference)
end

function theme.appearance()
  local preference = theme.preference()
  if preference ~= "system" then return preference end
  return hs.host.interfaceStyle() == "Dark" and "dark" or "light"
end

-- Read when a piece is drawn, so a new appearance shows from the next one on.
function theme.surface()
  return surfaces[theme.appearance()]
end

function theme.textSize(text, font, size)
  return hs.drawing.getTextDrawingSize(text, { name = font, size = size })
end

function theme.shadow(color, blur, y)
  return { blurRadius = blur, color = color, offset = { h = -y, w = 0 } }
end

return theme
