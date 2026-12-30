# Media

A visual-only now-playing display for the Omarchy bar: a live 24-band Cava
spectrum by default, or a scrolling track title. The widget hides itself
completely from the bar while nothing is playing. There is no popup or panel,
and nothing here controls playback: there are no transport, shuffle, repeat,
seek or source buttons.

- Hover: tooltip with the track label, or "Paused" / "Nothing playing".
- Clicks and wheel events do nothing.

## Install

```bash
omarchy plugin add https://github.com/m7sh/omarchy-mush-media.git --enable
```

`cava` is optional: without it the widget still shows the track title or the
play/pause mark, with a quiet flat spectrum.

## Settings

```bash
omarchy bar set mush.media style title
omarchy bar set mush.media spectrum false
omarchy bar set mush.media titleWidth 160
```

| Key | Default | Meaning |
| --- | --- | --- |
| `style` | `spectrum` | `spectrum`: live Cava bars only. `title`: vinyl + scrolling "Title · Artist" + 3-bar pulse. `compact`: play/pause mark only. `pulse`: continuous audio-reactive horizontal lightning arc modeled on Shibumi Pulse 2 (sparks, crackling arc, bass lightning bursts). The widget is hidden while nothing is playing. |
| `spectrum` | `true` | Run Cava for the `spectrum` and `pulse` styles. |
| `titleWidth` | `120` | Width in pixels of the scrolling track label in the `title` style (40–240). |
| `pulseWidth` | `180` | Width in pixels of the horizontal lightning arc in the `pulse` style when `spanBar` is `false` (60–400). |
| `spanBar` | `true` | In `pulse` style, extend the lightning arc across both open bar gaps (left plugins → workspaces, and workspaces → right plugins). |

On a vertical bar the widget shows the play/pause mark with the pulse stacked
under it.

## How it reads

The plugin's `Service.qml` reads MPRIS directly with
`Quickshell.Services.Mpris` (no dependency on `omarchy.media`): it prefers the
playing non-proxy player with a title or artist, and falls back to paused
players before showing "Nothing playing".

One shared Cava process is started only while the bar widget holds a spectrum
lease and a track is playing. It runs at 60 fps with 24 raw ascii
bars read from the default PipeWire monitor. The gradient takes the active
theme's `cava_theme` when it ships one, otherwise the `blue`, `cyan`, `green`
and `accent` roles from `colors.toml`; both files and `Commons.Color` are
watched so theme switches repaint the spectrum.

Diagnostics are exposed on a separate IPC target:

```bash
omarchy-shell mush.media-spectrum status
omarchy-shell mush.media-spectrum theme
```

## Development

```bash
node --test tests/model.test.js
omarchy plugin validate .
omarchy agent look plugin .
```
