import QtQuick

// 24-band bar spectrum drawn from the service's Cava levels. Shared by the
// bar widget and the now-playing panel. Uses the active theme's Cava gradient
// palette when there is one, otherwise the single accent tint.
Canvas {
  id: root

  property var levels: []
  property color tint: "white"
  property var themeColors: []
  property real barWidth: 4

  antialiasing: true
  onLevelsChanged: requestPaint()
  onTintChanged: requestPaint()
  onThemeColorsChanged: requestPaint()
  onBarWidthChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()
  Component.onCompleted: requestPaint()

  onPaint: {
    const ctx = getContext("2d")
    ctx.clearRect(0, 0, width, height)
    const values = levels || []
    if (values.length === 0) return

    const bw = Math.max(2, Math.min(barWidth, Math.max(2, (width - 2) / values.length)))
    const gap = Math.max(1, (width - values.length * bw) / (values.length + 1))
    const maxHeight = Math.max(bw, height - 2)
    const palette = themeColors || []
    if (palette.length > 1) {
      const gradient = ctx.createLinearGradient(0, height, 0, 0)
      for (let index = 0; index < palette.length; index++) {
        gradient.addColorStop(index / (palette.length - 1), palette[index])
      }
      ctx.fillStyle = gradient
    } else {
      ctx.fillStyle = palette.length === 1 ? palette[0] : tint
    }

    for (let i = 0; i < values.length; i++) {
      const barHeight = Math.max(bw, Math.min(1, Number(values[i]) || 0) * maxHeight)
      const x = gap + i * (bw + gap)
      const y = height - barHeight
      const radius = bw / 2

      ctx.beginPath()
      ctx.moveTo(x + radius, y)
      ctx.lineTo(x + bw - radius, y)
      ctx.arcTo(x + bw, y, x + bw, y + radius, radius)
      ctx.lineTo(x + bw, y + barHeight)
      ctx.lineTo(x, y + barHeight)
      ctx.lineTo(x, y + radius)
      ctx.arcTo(x, y, x + radius, y, radius)
      ctx.closePath()
      ctx.fill()
    }
  }
}
