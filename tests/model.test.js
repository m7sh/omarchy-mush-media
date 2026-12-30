const test = require("node:test")
const assert = require("node:assert/strict")
const Model = require("../SpectrumModel.js")

test("parseLine turns one raw Cava frame into normalized bands", () => {
  const frame = [10, 50, 100, 0, 25].join(";")
  const levels = Model.parseLine(frame, 6)
  assert.deepEqual(levels, [0.1, 0.5, 1, 0, 0.25, 0])
  assert.equal(levels.length, 6)
  assert.deepEqual(Model.parseLine("120;-4;abc", 4), [1, 0, 0, 0])
  assert.equal(Model.parseLine("", 24), null)
  assert.equal(Model.parseLine("x".repeat(5000), 24), null)
})

test("parseLine keeps a full default frame", () => {
  const frame = []
  for (let i = 0; i < 24; i++) frame.push(i * 4)
  const levels = Model.parseLine(frame.join(";"))
  assert.equal(levels.length, 24)
  assert.equal(levels[24 - 1], 92 / 100)
})

test("sameLevels compares by value and length", () => {
  assert.equal(Model.sameLevels([0.1, 0.2], [0.1, 0.2]), true)
  assert.equal(Model.sameLevels([0.1, 0.2], [0.1, 0.3]), false)
  assert.equal(Model.sameLevels([0.1], [0.1, 0.2]), false)
  assert.equal(Model.sameLevels(null, [0.1]), false)
})

test("cavaConfig asks for 24 raw ascii bars at 60 fps", () => {
  const config = Model.cavaConfig(24)
  assert.match(config, /^\[general\]\nbars = 24\nframerate = 60\n/)
  assert.match(config, /method = pipewire\nsource = auto/)
  assert.match(config, /method = raw\nraw_target = \/dev\/stdout\ndata_format = ascii\nascii_max_range = 100/)
  assert.match(config, /noise_reduction = 35/)
})

test("cavaConfig clamps the band count", () => {
  const config = Model.cavaConfig(500)
  assert.match(config, /bars = 48\n/)
  assert.match(Model.cavaConfig(0), /bars = 1\n/)
})

test("parseCavaTheme reads an enabled gradient and validates colors", () => {
  const raw = [
    "# theme comment",
    "gradient=1",
    "gradient_count=3",
    "gradient_color_1='#112233'",
    'gradient_color_2 = "#445566" # trailing comment',
    "gradient_color_3=#778899",
    "gradient_color_4=not-a-color"
  ].join("\n")
  assert.deepEqual(Model.parseCavaTheme(raw), ["#112233", "#445566", "#778899"])
})

test("parseCavaTheme falls back to foreground when gradient is off or incomplete", () => {
  assert.deepEqual(Model.parseCavaTheme("gradient=0\nforeground='#abcdef'"), ["#abcdef"])
  assert.deepEqual(
    Model.parseCavaTheme("gradient=1\ngradient_count=2\ngradient_color_1=#112233\nforeground=#aabbcc"),
    ["#aabbcc"]
  )
  assert.deepEqual(Model.parseCavaTheme("gradient=1\ngradient_color_1=#111111\ngradient_color_2=#222222"), ["#111111", "#222222"])
  assert.deepEqual(Model.parseCavaTheme(""), [])
})

test("parseColorsToml keeps quoted hex colors and ignores comments", () => {
  const raw = [
    "# Sumi",
    'foreground = "#D5DAD9"',
    'blue = "#9FB4C6" # steel',
    "cyan = '#89C2BD'",
    'green = "#A1CEBC"',
    'accent = "#C4D0D3"',
    'blue = "not-a-color"'
  ].join("\n")
  assert.deepEqual(Model.parseColorsToml(raw), ["#9FB4C6", "#89C2BD", "#A1CEBC", "#C4D0D3"])
})

test("themePalette prefers cava_theme and falls back to colors.toml", () => {
  const colors = 'blue = "#9FB4C6"\ncyan = "#89C2BD"\ngreen = "#A1CEBC"\nforeground = "#D5DAD9"\n'
  assert.deepEqual(
    Model.themePalette("gradient=1\ngradient_color_1=#111111\ngradient_color_2=#222222", colors),
    ["#111111", "#222222"]
  )
  assert.deepEqual(
    Model.themePalette("", colors),
    ["#9FB4C6", "#89C2BD", "#A1CEBC"]
  )
  assert.deepEqual(Model.themePalette("", 'muted = "#7F908C"'), [])
  assert.deepEqual(Model.themePalette("", ""), [])
})

test("audioEnergy computes bass, mid, overall, and peak safely", () => {
  assert.deepEqual(Model.audioEnergy([]), { bass: 0, mid: 0, overall: 0, peak: 0 })
  assert.deepEqual(Model.audioEnergy(null), { bass: 0, mid: 0, overall: 0, peak: 0 })
  const energy = Model.audioEnergy([1, 1, 0.5, 0.5, 0.5, 0, 0, 0])
  assert.equal(energy.bass, 1)
  assert.equal(energy.mid, 0.5)
  assert.equal(energy.overall, 3.5 / 8)
  assert.equal(energy.peak, 1)
})

test("style, widths and time normalization", () => {
  assert.equal(Model.normalizeStyle("title"), "title")
  assert.equal(Model.normalizeStyle("compact"), "compact")
  assert.equal(Model.normalizeStyle("pulse"), "pulse")
  assert.equal(Model.normalizeStyle("bogus"), "spectrum")
  assert.equal(Model.normalizeTitleWidth(100), 100)
  assert.equal(Model.normalizeTitleWidth(4), 40)
  assert.equal(Model.normalizeTitleWidth(999), 240)
  assert.equal(Model.normalizeTitleWidth("nope"), 120)
  assert.equal(Model.normalizeTitleWidth(63.6), 64)
  assert.equal(Model.normalizePulseWidth(200), 200)
  assert.equal(Model.normalizePulseWidth(10), 60)
  assert.equal(Model.normalizePulseWidth(999), 400)
  assert.equal(Model.normalizePulseWidth("nope"), 180)
  assert.equal(Model.normalizePulseWidth(153.4), 153)
  assert.equal(Model.formatTime(0), "0:00")
  assert.equal(Model.formatTime(65.9), "1:05")
  assert.equal(Model.formatTime(-4), "0:00")
})
