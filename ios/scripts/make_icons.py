#!/usr/bin/env python3
"""Draws the app icon (light, dark, tinted) and the launch mark from the web app's D monogram, at full
resolution, and writes the asset catalogs. Run from ios/: python3 scripts/make_icons.py"""
import json, os
from PIL import Image, ImageDraw, ImageFont

SS = 4  # supersampling for smooth edges
FOREST = (0x26, 0x47, 0x29)
NIGHT = (0x13, 0x17, 0x11)
BIRCH = (0xF2, 0xEE, 0xE3)
CAMPFIRE = (0xD9, 0x9A, 0x3A)
FONT_CANDIDATES = [
    "/usr/share/fonts/truetype/liberation/LiberationSerif-BoldItalic.ttf",
    "/usr/share/fonts/truetype/freefont/FreeSerifBoldItalic.ttf",
]
FONT = next(p for p in FONT_CANDIDATES if os.path.exists(p))


def mark(size, bg, ring, accent, letter, ring_scale=1.0):
    """The monogram on a square canvas. bg=None leaves it transparent."""
    S = size * SS
    img = Image.new("RGBA", (S, S), (*bg, 255) if bg else (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = S / 2
    r_outer = S * 0.355 * ring_scale
    w_outer = S * 0.016 * ring_scale
    r_inner = S * 0.315 * ring_scale
    w_inner = S * 0.004 * ring_scale
    d.ellipse([c - r_outer, c - r_outer, c + r_outer, c + r_outer], outline=ring, width=round(w_outer))
    # the thin inner ring is fainter: blended with the background, or translucent when there is none
    inner = tuple(round(a * 0.6 + b * 0.4) for a, b in zip(ring, bg)) if bg else (*ring, 150)
    d.ellipse([c - r_inner, c - r_inner, c + r_inner, c + r_inner], outline=inner, width=max(1, round(w_inner)))
    # diamonds on the ring, top and bottom
    k = S * 0.017 * ring_scale
    for y in (c - r_outer + w_outer / 2, c + r_outer - w_outer / 2):
        d.polygon([(c, y - k * 1.5), (c + k, y), (c, y + k * 1.5), (c - k, y)], fill=accent)
    # the D
    font = ImageFont.truetype(FONT, round(S * 0.40 * ring_scale))
    box = d.textbbox((0, 0), "D", font=font)
    tw, th = box[2] - box[0], box[3] - box[1]
    d.text((c - tw / 2 - box[0], c - th / 2 - box[1] - S * 0.03 * ring_scale), "D", font=font, fill=letter)
    # underline
    uw, uh, uy = S * 0.125 * ring_scale, S * 0.011 * ring_scale, c + S * 0.19 * ring_scale
    d.rounded_rectangle([c - uw, uy - uh / 2, c + uw, uy + uh / 2], radius=uh / 2, fill=accent)
    return img.resize((size, size), Image.LANCZOS)


def write_json(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")


def color_set(path, light, dark=None):
    def comp(rgb):
        return {"color-space": "srgb", "components": {"red": f"0x{rgb[0]:02X}", "green": f"0x{rgb[1]:02X}", "blue": f"0x{rgb[2]:02X}", "alpha": "1.000"}}
    colors = [{"idiom": "universal", "color": comp(light)}]
    if dark:
        colors.append({"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}], "color": comp(dark)})
    write_json(os.path.join(path, "Contents.json"), {"colors": colors, "info": {"author": "xcode", "version": 1}})


INFO = {"author": "xcode", "version": 1}
app = "DoneLikeDinner/Resources/Assets.xcassets"
widget = "DinnerWidgets/Assets.xcassets"
write_json(f"{app}/Contents.json", {"info": INFO})
write_json(f"{widget}/Contents.json", {"info": INFO})

icon_dir = f"{app}/AppIcon.appiconset"
os.makedirs(icon_dir, exist_ok=True)
mark(1024, FOREST, BIRCH, CAMPFIRE, BIRCH).convert("RGB").save(f"{icon_dir}/AppIcon.png")
mark(1024, NIGHT, BIRCH, CAMPFIRE, BIRCH).convert("RGB").save(f"{icon_dir}/AppIcon-Dark.png")
tinted = mark(1024, (0, 0, 0), (255, 255, 255), (200, 200, 200), (255, 255, 255)).convert("L")
tinted.save(f"{icon_dir}/AppIcon-Tinted.png")
write_json(f"{icon_dir}/Contents.json", {"images": [
    {"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
    {"filename": "AppIcon-Dark.png", "idiom": "universal", "platform": "ios", "size": "1024x1024",
     "appearances": [{"appearance": "luminosity", "value": "dark"}]},
    {"filename": "AppIcon-Tinted.png", "idiom": "universal", "platform": "ios", "size": "1024x1024",
     "appearances": [{"appearance": "luminosity", "value": "tinted"}]},
], "info": INFO})

launch_dir = f"{app}/LaunchMark.imageset"
os.makedirs(launch_dir, exist_ok=True)
imgs = []
for scale in (1, 2, 3):
    name = f"LaunchMark@{scale}x.png" if scale > 1 else "LaunchMark.png"
    mark(160 * scale, None, BIRCH, CAMPFIRE, BIRCH, ring_scale=1.35).save(f"{launch_dir}/{name}")
    imgs.append({"filename": name, "idiom": "universal", "scale": f"{scale}x"})
write_json(f"{launch_dir}/Contents.json", {"images": imgs, "info": INFO})

color_set(f"{app}/AccentColor.colorset", (0x26, 0x47, 0x29), (0xA8, 0xCF, 0x9E))
color_set(f"{app}/LaunchBackground.colorset", FOREST, NIGHT)
color_set(f"{widget}/AccentColor.colorset", CAMPFIRE)
color_set(f"{widget}/WidgetBackground.colorset", FOREST)

# Marketing copies for the website and App Store Connect.
os.makedirs("../docs/app-store", exist_ok=True)
mark(1024, FOREST, BIRCH, CAMPFIRE, BIRCH).convert("RGB").save("../docs/app-store/icon-1024.png")
print("icons written")
