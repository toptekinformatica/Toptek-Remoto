from PIL import Image, ImageOps, ImageDraw
from pathlib import Path

source = Image.open("res/toptek-mobile-icon.png").convert("RGBA")
out = Path("toptek-icon-preview")
out.mkdir(exist_ok=True)
def padded(size, fraction):
    canvas = Image.new("RGBA", (size,size), (0,0,0,255))
    art = ImageOps.contain(source, (round(size*fraction),round(size*fraction)), Image.Resampling.LANCZOS)
    canvas.alpha_composite(art, ((size-art.width)//2,(size-art.height)//2))
    return canvas
foreground = padded(1080, .42)
foreground.save(out/"launcher-foreground.png")
splash = padded(1152, .52)
splash.save(out/"splash.png")
# Android adaptive icon viewport: central 72 of 108 units.
visible = foreground.crop((180,180,900,900))
mask = Image.new("L", visible.size)
ImageDraw.Draw(mask).ellipse((0,0,719,719),fill=255)
visible.putalpha(mask)
visible.save(out/"launcher-circle-preview.png")
mask = Image.new("L", splash.size)
ImageDraw.Draw(mask).ellipse((192,192,959,959),fill=255)
splash.putalpha(mask)
splash.save(out/"splash-circle-preview.png")
