#!/usr/bin/env python3
"""Regenerates every CoinBree brand asset from the definitions in this file.

Needs: fonttools (pip install fonttools), ImageMagick (magick) and Chrome or
Chromium to rasterise the SVGs (set CHROME to the binary if it is elsewhere).

    python3 branding/build.py            # writes branding/svg and branding/png
    python3 branding/build.py --install  # also writes the launcher icons into
                                         # android/ ios/ macos/ windows/
"""
import os
import subprocess
import sys
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
SVG, PNG = HERE / "svg", HERE / "png"
CHROME = os.environ.get(
    "CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")

# Palette. branding/README.md documents these; keep the two in step.
INK = "#0B2F3A"         # text, dark surfaces
TEAL = "#0E9C9A"        # primary
TEAL_BRIGHT = "#3DDBC8"  # primary on dark surfaces
GOLD = "#FFC233"        # the coin, accents
GOLD_DEEP = "#F29A0B"
PAPER = "#F6FBFA"       # light surface
WHITE = "#FFFFFF"

DEFS = f"""<defs>
<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
<stop offset="0" stop-color="#12A6A1"/><stop offset="1" stop-color="#09465A"/></linearGradient>
<linearGradient id="night" x1="0" y1="0" x2="1" y2="1">
<stop offset="0" stop-color="#0E5364"/><stop offset="1" stop-color="{INK}"/></linearGradient>
<linearGradient id="gold" x1="0" y1="0" x2="1" y2="1">
<stop offset="0" stop-color="#FFD966"/><stop offset=".55" stop-color="{GOLD}"/>
<stop offset="1" stop-color="{GOLD_DEEP}"/></linearGradient>
</defs>"""

# The mark is drawn on a 1024 grid: a breeze line that curls around a coin,
# with two shorter gusts. MARK_BOX is its painted bounding box (x0, y0, x1, y1).
MARK_BOX = (122, 172, 848, 922)
MARK_LINES = ("M150 640H600A220 220 0 1 0 380 420",
              "M250 770H690a62 62 0 1 1-62 62",
              "M150 510H290")


def mark(line, mono=False):
    lines = "".join(f'<path d="{d}"/>' for d in MARK_LINES)
    coin = (f'<circle cx="600" cy="420" r="140" fill="{line}"/>' if mono else
            '<circle cx="600" cy="420" r="140" fill="url(#gold)"/>'
            '<circle cx="600" cy="420" r="96" fill="none" stroke="#C97A00" '
            'stroke-opacity=".5" stroke-width="13"/>'
            '<path d="M531 351A98 98 0 0 1 600 322" fill="none" stroke="#FFF" '
            'stroke-opacity=".75" stroke-width="13" stroke-linecap="round"/>')
    return (f'<g fill="none" stroke="{line}" stroke-width="56" '
            f'stroke-linecap="round">{lines}</g>{coin}')


def place_mark(line, x, y, height, mono=False):
    """The mark scaled so its painted box is `height` tall, top-left at x, y."""
    x0, y0, _, y1 = MARK_BOX
    k = height / (y1 - y0)
    return (f'<g transform="translate({x - x0 * k:.2f} {y - y0 * k:.2f}) '
            f'scale({k:.5f})">{mark(line, mono)}</g>')


def mark_width(height):
    x0, y0, x1, y1 = MARK_BOX
    return height * (x1 - x0) / (y1 - y0)


def centred_mark(line, size, mono=False, canvas=1024):
    """The mark `size` px tall, centred on a square canvas."""
    return place_mark(line, (canvas - mark_width(size)) / 2,
                      (canvas - size) / 2, size, mono)


_fonts = {}


def text(s, x, y, size, fill, weight=800, anchor="start"):
    """Text as outlined paths (no font needed to view). Returns (svg, width)."""
    if weight not in _fonts:
        f = instantiateVariableFont(
            TTFont(HERE / "fonts" / "Nunito.ttf"), {"wght": weight})
        _fonts[weight] = (f.getGlyphSet(), f.getBestCmap(),
                          f["head"].unitsPerEm)
    glyphs, cmap, upm = _fonts[weight]
    k, pen_x, parts = size / upm, 0, []
    for ch in s:
        name = cmap[ord(ch)]
        pen = SVGPathPen(glyphs)
        glyphs[name].draw(pen)
        if pen.getCommands():
            parts.append(f'<path transform="translate({pen_x} 0)" '
                         f'd="{pen.getCommands()}"/>')
        pen_x += glyphs[name].width
    width = pen_x * k
    x -= {"start": 0, "middle": width / 2, "end": width}[anchor]
    return (f'<g fill="{fill}" transform="translate({x:.2f} {y:.2f}) '
            f'scale({k:.5f} {-k:.5f})">{"".join(parts)}</g>', width)


def wordmark(x, y, size, coin_colour, bree_colour):
    a, wa = text("Coin", x, y, size, coin_colour)
    b, wb = text("Bree", x + wa, y, size, bree_colour)
    return a + b, wa + wb


def svg(name, w, h, body):
    (SVG / f"{name}.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
        f'viewBox="0 0 {w} {h}">{DEFS}{body}</svg>\n')
    return name, w, h


def icon_art(size=1024, mark_size=650):
    """Square icon artwork: the white mark on the teal gradient."""
    k = size / 1024
    return (f'<g transform="scale({k:.5f})">'
            '<rect width="1024" height="1024" fill="url(#bg)"/>'
            f'{centred_mark(WHITE, mark_size)}</g>')


def logo(name, coin_colour, bree_colour, line, bg=None):
    """Horizontal lockup: mark, then wordmark."""
    h, pad, mh, size = 320, 40, 240, 150
    wm, ww = wordmark(pad + mark_width(mh) + 36, 213, size,
                      coin_colour, bree_colour)
    w = round(pad * 2 + mark_width(mh) + 36 + ww)
    back = f'<rect width="{w}" height="{h}" fill="{bg}"/>' if bg else ""
    return svg(name, w, h, back + place_mark(line, pad, pad, mh) + wm)


def banner(name, w, h):
    """Mark, wordmark and tagline, centred on the night gradient."""
    mh, size = h * 0.44, h * 0.21
    gap = h * 0.07
    _, ww = wordmark(0, 0, size, WHITE, TEAL_BRIGHT)
    x = (w - (mark_width(mh) + gap + ww)) / 2
    tx = x + mark_width(mh) + gap
    wm, _ = wordmark(tx, h * 0.50, size, WHITE, TEAL_BRIGHT)
    tag, _ = text("Money tracking that's a breeze.", tx + size * 0.03,
                  h * 0.615, h * 0.062, "#D5EEEA", weight=600)
    sub, _ = text("No ads.  No servers.  Just your devices.", tx + size * 0.03,
                  h * 0.71, h * 0.043, TEAL_BRIGHT, weight=700)
    decor = (f'<g fill="none" stroke="#FFF" stroke-opacity=".035" '
             f'stroke-width="{h * 0.11:.0f}" stroke-linecap="round">'
             f'<path d="M{-h * .1:.0f} {h * .17:.0f}H{w * .62:.0f}'
             f'a{h * .16:.0f} {h * .16:.0f} 0 1 0 {-h * .16:.0f} {-h * .16:.0f}"/>'
             f'<path d="M{w * .45:.0f} {h * .9:.0f}H{w * 1.1:.0f}"/></g>')
    return svg(name, w, h,
               f'<rect width="{w}" height="{h}" fill="url(#night)"/>{decor}'
               f'{place_mark(WHITE, x, (h - mh) / 2, mh)}{wm}{tag}{sub}')


def build_svgs():
    out = []
    # App icons.
    out.append(svg("icon", 1024, 1024, icon_art()))  # full bleed: iOS, stores
    out.append(svg(  # rounded with margin: macOS, Windows, Linux, docs
        "icon-rounded", 1024, 1024,
        '<clipPath id="r"><rect x="100" y="100" width="824" height="824" '
        'rx="185"/></clipPath><g clip-path="url(#r)">'
        f'<g transform="translate(100 100)">{icon_art(824)}</g></g>'))
    # Android adaptive layers: 108dp canvas, art inside the 66dp safe circle.
    out.append(svg("icon-android-background", 1024, 1024,
                   '<rect width="1024" height="1024" fill="url(#bg)"/>'))
    out.append(svg("icon-android-foreground", 1024, 1024,
                   centred_mark(WHITE, 430)))
    out.append(svg("icon-android-monochrome", 1024, 1024,
                   centred_mark(WHITE, 430, mono=True)))
    # Mark on its own, tightly cropped.
    x0, y0, x1, y1 = MARK_BOX
    mw, mh = x1 - x0, y1 - y0
    for name, line, mono in (("mark", TEAL, False), ("mark-white", WHITE, False),
                             ("mark-mono-ink", INK, True)):
        out.append(svg(name, mw, mh,
                       f'<g transform="translate({-x0} {-y0})">'
                       f'{mark(line, mono)}</g>'))
    # Wordmark and lockups.
    for name, c1, c2 in (("wordmark", INK, TEAL),
                         ("wordmark-white", WHITE, TEAL_BRIGHT)):
        wm, ww = wordmark(20, 150, 180, c1, c2)
        out.append(svg(name, round(ww + 40), 210, wm))
    out.append(logo("logo", INK, TEAL, TEAL))
    out.append(logo("logo-white", WHITE, TEAL_BRIGHT, WHITE))
    out.append(logo("logo-on-night", WHITE, TEAL_BRIGHT, WHITE, "url(#night)"))
    wm, ww = wordmark(0, 0, 150, INK, TEAL)
    w = round(ww + 120)
    wm, _ = wordmark((w - ww) / 2, 560, 150, INK, TEAL)
    out.append(svg("logo-stacked", w, 640,
                   place_mark(TEAL, (w - mark_width(360)) / 2, 40, 360) + wm))
    # Banners.
    out.append(banner("banner-social-1200x630", 1200, 630))   # Open Graph, X
    out.append(banner("banner-github-1280x640", 1280, 640))   # repo preview
    out.append(banner("banner-play-1024x500", 1024, 500))     # Play feature
    out.append(banner("banner-readme-1600x480", 1600, 480))   # README header
    return out


def render(name, w, h):
    """Rasterises svg/<name>.svg at its natural size into png/<name>.png."""
    png = PNG / f"{name}.png"
    # ponytail: Chrome's window is taller than its viewport, so ask for extra
    # height and crop. Swap for rsvg-convert if it is ever installed.
    subprocess.run(
        [CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars",
         "--force-device-scale-factor=1",
         "--default-background-color=00000000",
         f"--window-size={w},{h + 200}", f"--screenshot={png}",
         (SVG / f"{name}.svg").as_uri()],
        check=True, capture_output=True, timeout=120)
    magick(png, "-crop", f"{w}x{h}+0+0", "+repage", png)
    return png


def magick(*args):
    subprocess.run(["magick", *map(str, args)], check=True)


def resize(src, dst, size, opaque=False):
    extra = ["-background", "white", "-alpha", "remove", "-alpha", "off"] \
        if opaque else []
    magick(src, "-resize", f"{size}x{size}", *extra, dst)


def pixel_size(path):
    out = subprocess.run(["magick", "identify", "-format", "%w", str(path)],
                         check=True, capture_output=True, text=True).stdout
    return int(out)


def install():
    """Writes launcher icons into the platform folders."""
    full, rounded = PNG / "icon.png", PNG / "icon-rounded.png"
    # iOS and macOS: overwrite each existing slot at the size it already has.
    for folder, src, opaque in (
            ("ios/Runner/Assets.xcassets/AppIcon.appiconset", full, True),
            ("macos/Runner/Assets.xcassets/AppIcon.appiconset", rounded, False)):
        for slot in sorted((ROOT / folder).glob("*.png")):
            resize(src, slot, pixel_size(slot), opaque)
    # Android: legacy icons plus the three adaptive layers at 108dp.
    res = ROOT / "android/app/src/main/res"
    for density, scale in (("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2),
                           ("xxhdpi", 3), ("xxxhdpi", 4)):
        folder = res / f"mipmap-{density}"
        resize(rounded, folder / "ic_launcher.png", round(48 * scale))
        for layer in ("background", "foreground", "monochrome"):
            resize(PNG / f"icon-android-{layer}.png",
                   folder / f"ic_launcher_{layer}.png", round(108 * scale))
    adaptive = res / "mipmap-anydpi-v26"
    adaptive.mkdir(exist_ok=True)
    (adaptive / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@mipmap/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
        '</adaptive-icon>\n')
    # Windows: one .ico holding every size the shell asks for.
    magick(rounded, "-define", "icon:auto-resize=256,128,64,48,32,24,16",
           ROOT / "windows/runner/resources/app_icon.ico")
    # Linux has no icon slot in the Flutter template; packaging picks up
    # branding/png/icon-rounded-512.png (see docs/03-roadmap.md).


def main():
    SVG.mkdir(exist_ok=True)
    PNG.mkdir(exist_ok=True)
    for name, w, h in build_svgs():
        render(name, w, h)
        print(f"{name}: {w}x{h}")
    for size in (512, 256, 128, 64, 48, 32, 16):
        resize(PNG / "icon-rounded.png", PNG / f"icon-rounded-{size}.png", size)
    resize(PNG / "icon.png", PNG / "icon-512.png", 512, opaque=True)
    magick(PNG / "icon.png", "-background", "white", "-alpha", "remove",
           "-alpha", "off", PNG / "icon.png")
    if "--install" in sys.argv:
        install()
        print("launcher icons installed")


if __name__ == "__main__":
    main()
