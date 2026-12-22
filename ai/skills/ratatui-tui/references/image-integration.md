# Ratatui Image Integration

Protocols, terminal support and troubleshooting for `ratatui-image`. The
dependency line, feature flags and working 11.x code are under "Image
Integration" in [SKILL.md](../SKILL.md).

## Protocols

| Protocol | Terminals |
|----------|-----------|
| Kitty | Kitty and compatible terminals; best quality |
| iTerm2 | iTerm2 and compatible terminals |
| Sixel | xterm, foot, mlterm and others |
| Halfblocks | Unicode fallback, works everywhere |

## Choosing a Widget

- **`Image`** draws a `Protocol` that `Picker::new_protocol` already encoded for
  a fixed size. Drawing is cheap. Use it when the area rarely changes.
- **`StatefulImage`** refits to its render area and encodes at render time, which
  blocks. Drive it through `ratatui_image::thread::ThreadProtocol`. Use it when
  the image must follow a resizable area.

## Where the Work Goes

1. Query the terminal once at startup. If the query fails, fall back to
   `Picker::halfblocks()` so the app still starts.
2. Encode outside `draw`. For large images, encode on a worker thread, send the
   result back over a channel, and render a loading line until it arrives.
3. Keep the encoded protocol in app state. Encode again only when the image or
   its area changes, and keep the decoded image if the area can change.

## Terminal Compatibility

| Terminal | Protocol | Notes |
|----------|----------|-------|
| Kitty | Kitty | Native, best quality |
| iTerm2 | iTerm2 | Native support |
| WezTerm | Kitty, Sixel, iTerm2 | Multiple protocols |
| foot | Sixel | Good quality |
| xterm | Sixel | Enable with `-ti vt340` |
| Alacritty | Halfblocks | No native image support |
| macOS Terminal | Halfblocks | No native support |

## Troubleshooting

- **Image not showing**: check that the terminal supports the protocol, the path
  is correct, and the area has a non-zero size.
- **Poor quality**: try a different protocol (Kitty, then Sixel, then
  halfblocks) and check the font size the picker detected.
- **Slow rendering**: something is encoding inside `draw`. Move `new_protocol`
  out of it, or use `ThreadProtocol`. Reducing the resolution first also helps.
- **Artifacts on resize**: encode for the new area and clear the old one before
  drawing.
