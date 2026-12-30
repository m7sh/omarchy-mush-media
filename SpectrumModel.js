// Pure helpers for the Media plugin: Cava output/theme parsing, palette
// fallback from the active Omarchy theme, and small normalization helpers.
// No QML imports so the same functions run under Node in tests.

var ColorPattern = /^#(?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$/
var MaxInputLength = 65536
var MaxLines = 1024
var MaxGradientColors = 8

var BandCount = 24
var MaxBands = 48
var TitleWidthMin = 40
var TitleWidthMax = 240
var TitleWidthDefault = 120
var PulseWidthMin = 60
var PulseWidthMax = 400
var PulseWidthDefault = 180
var Styles = ["spectrum", "title", "compact", "pulse"]

function clamp(value, min, max) {
  var n = Number(value)
  if (!isFinite(n)) return min
  return Math.max(min, Math.min(max, n))
}

function sameLevels(left, right) {
  if (!left || !right || left.length !== right.length) return false
  for (var index = 0; index < left.length; index++) {
    if (left[index] !== right[index]) return false
  }
  return true
}

function flatLevels(value, count) {
  var bands = clamp(Math.round(Number(count) || BandCount), 1, MaxBands)
  var level = clamp(Number(value) || 0, 0, 1)
  var result = []
  for (var index = 0; index < bands; index++) result.push(level)
  return result
}

// One Cava raw-ascii frame ("12;40;...") becomes BandCount levels in 0..1.
// Malformed lines are ignored rather than zeroing the display.
function parseLine(raw, bandCount) {
  var bands = clamp(Math.round(Number(bandCount) || BandCount), 1, MaxBands)
  var line = String(raw || "")
  if (line.length === 0 || line.length > 4096) return null
  var fields = line.split(";")
  var result = []
  for (var index = 0; index < bands; index++) {
    var parsed = parseInt(fields[index], 10)
    result.push(isNaN(parsed) ? 0 : clamp(parsed / 100, 0, 1))
  }
  return result
}

function cavaConfig(bands) {
  var given = bands !== undefined && bands !== null && bands !== "" && isFinite(Number(bands))
  var count = given ? clamp(Math.round(Number(bands)), 1, MaxBands) : BandCount
  return [
    "[general]",
    "bars = " + count,
    "framerate = 60",
    "autosens = 1",
    "sleep_timer = 0",
    "[input]",
    "method = pipewire",
    "source = auto",
    "[output]",
    "method = raw",
    "raw_target = /dev/stdout",
    "data_format = ascii",
    "ascii_max_range = 100",
    "[smoothing]",
    "monstercat = 0",
    "waves = 0",
    // Cava 1.0.0 changed smoothing (upstream #752); 35 restores the older
    // dynamics this visualizer was tuned around.
    "noise_reduction = 35",
    ""
  ].join("\n")
}

// Drop a trailing # comment while leaving # hex colors inside quotes or as a
// bare value (cava_theme accepts unquoted colors) alone.
function stripComment(line) {
  var text = String(line || "")
  var quote = ""
  for (var index = 0; index < text.length; index++) {
    var ch = text.charAt(index)
    if (quote) {
      if (ch === quote) quote = ""
    } else if (ch === '"' || ch === "'") {
      quote = ch
    } else if (ch === "#") {
      var rest = text.slice(index)
      if (/^#(?:[0-9A-Fa-f]{3}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})(?=\s|$)/.test(rest)) continue
      return text.slice(0, index)
    }
  }
  return text
}

// A theme's cava_theme file, when it ships an enabled gradient.
function parseCavaTheme(raw) {
  var gradientEnabled = false
  var gradientCount = 0
  var foreground = ""
  var indexedColors = {}
  var lines = String(raw || "").slice(0, MaxInputLength).split("\n")

  for (var i = 0; i < lines.length && i < MaxLines; i++) {
    var line = stripComment(lines[i])
    var assignment = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/)
    if (!assignment) continue
    var key = String(assignment[1]).toLowerCase()
    var value = String(assignment[2]).replace(/^\s*["']?|["']?\s*$/g, "")

    if (key === "gradient") {
      gradientEnabled = value === "1" || value.toLowerCase() === "true"
    } else if (key === "gradient_count") {
      var count = parseInt(value, 10)
      gradientCount = isNaN(count) ? 0 : clamp(count, 0, MaxGradientColors)
    } else if (key === "foreground" && ColorPattern.test(value)) {
      foreground = value
    } else {
      var colorMatch = key.match(/^gradient_color_([1-8])$/)
      if (colorMatch && ColorPattern.test(value)) {
        indexedColors[parseInt(colorMatch[1], 10)] = value
      }
    }
  }

  if (!gradientEnabled) return foreground ? [foreground] : []

  var count = gradientCount
  if (count === 0) {
    while (count < MaxGradientColors && indexedColors[count + 1]) count++
  }
  if (count < 2) return foreground ? [foreground] : []

  var colors = []
  for (var index = 1; index <= count; index++) {
    if (!indexedColors[index]) return foreground ? [foreground] : []
    colors.push(indexedColors[index])
  }
  return colors
}

// Fallback palette when the active theme has no cava_theme file: take the
// terminal accent roles from colors.toml, bottom to top, so the bars rise
// from blue through cyan and green to the theme accent.
function parseColorsToml(raw) {
  var values = {}
  var lines = String(raw || "").slice(0, MaxInputLength).split("\n")

  for (var i = 0; i < lines.length && i < MaxLines; i++) {
    var line = stripComment(lines[i])
    var assignment = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/)
    if (!assignment) continue
    var key = String(assignment[1]).toLowerCase()
    var value = String(assignment[2]).replace(/^\s*["']|["']\s*$/g, "")
    if (ColorPattern.test(value)) values[key] = value
  }

  var roles = ["blue", "cyan", "green", "accent"]
  var colors = []
  for (var r = 0; r < roles.length; r++) {
    var color = values[roles[r]]
    if (!color) continue
    if (colors.length > 0 && colors[colors.length - 1] === color) continue
    colors.push(color)
  }
  if (colors.length === 0 && values.foreground) colors.push(values.foreground)
  return colors
}

function themePalette(cavaThemeRaw, colorsRaw) {
  var cava = parseCavaTheme(cavaThemeRaw)
  if (cava.length > 0) return cava
  return parseColorsToml(colorsRaw)
}

function audioEnergy(levels) {
  var values = levels || []
  if (values.length === 0) return { bass: 0, mid: 0, overall: 0, peak: 0 }
  var bassSum = 0
  var bassCount = 0
  var midSum = 0
  var midCount = 0
  var sum = 0
  var peak = 0
  var bassEnd = Math.max(1, Math.floor(values.length * 0.25))
  var midEnd = Math.max(bassEnd + 1, Math.floor(values.length * 0.65))
  for (var i = 0; i < values.length; i++) {
    var v = clamp(Number(values[i]) || 0, 0, 1)
    sum += v
    if (v > peak) peak = v
    if (i < bassEnd) {
      bassSum += v
      bassCount++
    } else if (i < midEnd) {
      midSum += v
      midCount++
    }
  }
  return {
    bass: bassCount > 0 ? bassSum / bassCount : 0,
    mid: midCount > 0 ? midSum / midCount : 0,
    overall: sum / values.length,
    peak: peak
  }
}

function normalizeStyle(value) {
  var style = String(value || "")
  return Styles.indexOf(style) >= 0 ? style : "spectrum"
}

function normalizeTitleWidth(value) {
  var n = Number(value)
  if (!isFinite(n)) return TitleWidthDefault
  return Math.round(clamp(n, TitleWidthMin, TitleWidthMax))
}

function normalizePulseWidth(value) {
  var n = Number(value)
  if (!isFinite(n)) return PulseWidthDefault
  return Math.round(clamp(n, PulseWidthMin, PulseWidthMax))
}

function formatTime(seconds) {
  var value = Math.max(0, Math.floor(Number(seconds) || 0))
  var minutes = Math.floor(value / 60)
  var rest = value % 60
  return minutes + ":" + (rest < 10 ? "0" : "") + rest
}

if (typeof module !== "undefined") {
  module.exports = {
    BandCount: BandCount,
    TitleWidthMin: TitleWidthMin,
    TitleWidthMax: TitleWidthMax,
    TitleWidthDefault: TitleWidthDefault,
    PulseWidthMin: PulseWidthMin,
    PulseWidthMax: PulseWidthMax,
    PulseWidthDefault: PulseWidthDefault,
    Styles: Styles,
    sameLevels: sameLevels,
    flatLevels: flatLevels,
    audioEnergy: audioEnergy,
    parseLine: parseLine,
    cavaConfig: cavaConfig,
    parseCavaTheme: parseCavaTheme,
    parseColorsToml: parseColorsToml,
    themePalette: themePalette,
    stripComment: stripComment,
    normalizeStyle: normalizeStyle,
    normalizeTitleWidth: normalizeTitleWidth,
    normalizePulseWidth: normalizePulseWidth,
    formatTime: formatTime
  }
}
