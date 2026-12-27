-- Halo's clean font (docs/HALO.md, "Fonts"). ASCII only. Never uploaded:
-- the phone sends it ahead of the glyphs it draws (FONT, glaz.halo.lua),
-- so it costs Halo's file system nothing, and glaz.halo.lua loads it.
-- Given the glyphs as scripts/halo_font.py lays them out and the display,
-- returns the font as glaz.halo.lua's fonts are: h, its height; w(s), how
-- wide s is in px; draw(s, x, y, color). nil for glyphs of another
-- version.
--
-- Each glyph is { advance, bits }, bits '' for a blank one, drawn with
-- display.bitmap() and a palette of the text's colour: at 2 bits a pixel
-- its four greys (0, 1/3, 2/3, all of it), at 1 bit itself.
return function(blob, disp)
  local version, h, bits, first, count, pos = string.unpack('BBBBB', blob)
  if version ~= 1 then return nil end
  local glyphs, fmt, palettes = {}, bits == 2 and 4 or 2, {}
  for c = first, first + count - 1 do
    local adv, n
    adv, n, pos = string.unpack('BB', blob, pos)
    glyphs[c] = { adv, string.sub(blob, pos, pos + n - 1) }
    pos = pos + n
  end
  local F = { h = h }

  function F.w(s)
    local x = 0
    for i = 1, #s do
      local g = glyphs[string.byte(s, i)]
      x = x + (g and g[1] or 0)
    end
    return x
  end

  function F.draw(s, x, y, color)
    local pal = palettes[color]
    if not pal then
      local function part(k)
        return (color >> 16) * k // 3 << 16
               | (color >> 8 & 0xFF) * k // 3 << 8 | (color & 0xFF) * k // 3
      end
      pal = { palette_data = fmt == 4
              and string.pack('>I3I3I3I3', 0, part(1), part(2), color)
              or string.pack('>I3I3', 0, color) }
      palettes[color] = pal
    end
    for i = 1, #s do
      local g = glyphs[string.byte(s, i)]
      if g then
        if g[2] ~= '' then pcall(disp.bitmap, x, y, g[1], fmt, 0, g[2], pal) end
        x = x + g[1]
      end
    end
  end

  return F
end
