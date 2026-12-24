"""Draws the Finder window background for the ClipoMac .dmg (640x400 + @2x)."""
import sys, os
import cairocffi as cairo

out = sys.argv[1] if len(sys.argv) > 1 else "."
W, H = 640, 400
FONT = "DM Sans"


def text(ctx, s, size, y, rgb, weight=cairo.FONT_WEIGHT_NORMAL):
    ctx.select_font_face(FONT, cairo.FONT_SLANT_NORMAL, weight)
    ctx.set_font_size(size)
    ext = ctx.text_extents(s)
    x_bearing, _, width = ext[0], ext[1], ext[2]
    ctx.move_to((W - width) / 2 - x_bearing, y)
    ctx.set_source_rgb(*rgb)
    ctx.show_text(s)


for scale, name in [(1, "dmg-background.png"), (2, "dmg-background@2x.png")]:
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W * scale, H * scale)
    ctx = cairo.Context(surf)
    ctx.scale(scale, scale)

    g = cairo.LinearGradient(0, 0, 0, H)
    g.add_color_stop_rgb(0, 0.975, 0.975, 0.98)
    g.add_color_stop_rgb(1, 0.91, 0.91, 0.93)
    ctx.set_source(g)
    ctx.paint()

    text(ctx, "Double-click to install", 24, 78, (0.11, 0.11, 0.12), cairo.FONT_WEIGHT_BOLD)
    text(ctx, "The setup assistant will guide you through the rest.", 13, 104, (0.43, 0.43, 0.45))

    # soft spotlight behind where the app icon sits (centre 320,200)
    rg = cairo.RadialGradient(320, 205, 10, 320, 205, 120)
    rg.add_color_stop_rgba(0, 1, 1, 1, 0.9)
    rg.add_color_stop_rgba(1, 1, 1, 1, 0)
    ctx.set_source(rg)
    ctx.arc(320, 205, 120, 0, 6.2832)
    ctx.fill()

    ctx.set_source_rgba(0, 0, 0, 0.08)
    ctx.rectangle(40, 338, W - 80, 1)
    ctx.fill()
    text(ctx, "ClipoMac  ·  Developed by Mahmudul Mashrafe", 11, 364, (0.5, 0.5, 0.52))

    surf.write_to_png(os.path.join(out, name))
print("ok")
