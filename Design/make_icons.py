"""Draws the ClipoMac 'classic paperclip' app icon and menu bar template icon."""
import math, sys, os
import cairocffi as cairo
from PIL import Image

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
PI = math.pi


def clip_path(ctx):
    # Paperclip in a 116-unit design space (same as the chosen sketch)
    ctx.move_to(52, 80)
    ctx.line_to(52, 38)
    ctx.arc(62, 38, 10, PI, 2 * PI)
    ctx.line_to(72, 84)
    ctx.arc(56, 84, 16, 0, PI)
    ctx.line_to(40, 44)


def rounded_rect(ctx, x, y, w, h, r):
    ctx.new_sub_path()
    ctx.arc(x + w - r, y + r, r, -PI / 2, 0)
    ctx.arc(x + w - r, y + h - r, r, 0, PI / 2)
    ctx.arc(x + r, y + h - r, r, PI / 2, PI)
    ctx.arc(x + r, y + r, r, PI, 3 * PI / 2)
    ctx.close_path()


# ---------- App icon, 1024 px (macOS grid: 824 px tile, 100 px margin) ----------
S = 1024
surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
ctx = cairo.Context(surf)
tile, m, r = 824, 100, 185

# soft shadow
for i in range(14, 0, -1):
    ctx.set_source_rgba(0, 0, 0, 0.018)
    rounded_rect(ctx, m - i, m + 10 - i * 0.4, tile + 2 * i, tile + 2 * i, r + i)
    ctx.fill()

# tile with gentle top-to-bottom gradient
grad = cairo.LinearGradient(0, m, 0, m + tile)
grad.add_color_stop_rgb(0, 0x2A / 255, 0x2A / 255, 0x2E / 255)
grad.add_color_stop_rgb(1, 0x0A / 255, 0x0A / 255, 0x0B / 255)
rounded_rect(ctx, m, m, tile, tile, r)
ctx.set_source(grad)
ctx.fill_preserve()
ctx.set_source_rgba(1, 1, 1, 0.14)  # hairline so the tile reads on dark backgrounds
ctx.set_line_width(4)
ctx.stroke()

# paperclip
ctx.save()
k = tile / 116
ctx.translate(m, m)
ctx.scale(k, k)
ctx.translate(61, 55)
ctx.rotate(math.radians(20))
ctx.translate(-58, -58)
clip_path(ctx)
ctx.set_line_width(7)
ctx.set_line_cap(cairo.LINE_CAP_ROUND)
ctx.set_line_join(cairo.LINE_JOIN_ROUND)
ctx.set_source_rgb(1, 1, 1)
ctx.stroke()
ctx.restore()

png = os.path.join(out, "AppIcon-1024.png")
surf.write_to_png(png)

img = Image.open(png).convert("RGBA")
img.save(os.path.join(out, "AppIcon.icns"),
         sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])


# ---------- Menu bar template icon: 18 x 18 pt vector PDF ----------
def draw_glyph(ctx):
    ctx.translate(9, 9)
    ctx.rotate(math.radians(20))
    ctx.scale(0.205, 0.205)
    ctx.translate(-55, -65)   # centre the clip's 116-unit design
    clip_path(ctx)
    ctx.set_line_width(9.6)   # about 2 pt: bold enough to stand out in the menu bar
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.set_line_join(cairo.LINE_JOIN_ROUND)
    ctx.set_source_rgb(0, 0, 0)
    ctx.stroke()


pdf = cairo.PDFSurface(os.path.join(out, "MenuBarIcon.pdf"), 18, 18)
draw_glyph(cairo.Context(pdf))
pdf.finish()

# preview PNG at 8x for checking
prev = cairo.ImageSurface(cairo.FORMAT_ARGB32, 144, 144)
pc = cairo.Context(prev)
pc.set_source_rgb(0.93, 0.93, 0.93); pc.paint()
pc.scale(8, 8)
draw_glyph(pc)
prev.write_to_png(os.path.join(out, "menubar-preview.png"))
print("done")
