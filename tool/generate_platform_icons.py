#!/usr/bin/env python3
"""Puts the Alsrori mark where the phone reads it: the iOS app icons and the Android launcher.

The picker in Settings draws `assets/app_icons/<key>.png`; this script lays the very same tiles
into the two platforms, so the tile a member picks is the tile the home screen shows:

  * iOS: the primary `AppIcon` set plus one alternate set per choice, every PNG flattened on the
    white background (Apple rejects an icon with an alpha channel), listed in Info.plist.
  * Android: an adaptive icon whose foreground is the mark on a white background, the legacy
    square and round icons, and one icon per choice for the `activity-alias` entries.

Run from the project root:  python3 tool/generate_platform_icons.py
Needs Pillow. Reads assets/app_icons/*.png, which tool/generate_alternate_icons.py writes.
"""
import json
import os
import shutil

from PIL import Image, ImageDraw

SRC = "assets/app_icons"
IOS_ICONS = "ios/Runner/Assets.xcassets"
ANDROID_RES = "android/app/src/main/res"

# the choices the app offers, in the picker's order, with the names each platform knows them by
VARIANTS = [
    ("base", None, "ic_launcher"),
    ("blue", "AppIconBlue", "ic_launcher_blue"),
    ("violet", "AppIconViolet", "ic_launcher_violet"),
    ("red", "AppIconRed", "ic_launcher_red"),
    ("goldmetal", "AppIconGold", "ic_launcher_gold"),
    ("rosegold", "AppIconRoseGold", "ic_launcher_rosegold"),
    ("silver", "AppIconSilver", "ic_launcher_silver"),
]

WHITE = (255, 255, 255, 255)

# Android's adaptive icon: 108dp canvas, the middle 72dp is what every launcher mask shows
DENSITIES = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
ADAPTIVE_DP = 108
# the wordmark is wide, so it takes 62% of the canvas: inside the round mask, and still reading
MARK_WIDTH_FRACTION = 0.52
# the plain (pre-Android-8) icon: the same 78% the picker tiles use
LEGACY_MARK_FRACTION = 0.78


def tile(key):
    """The picker's own file for this choice: an opaque square with the mark on white."""
    im = Image.open(os.path.join(SRC, f"{key}.png")).convert("RGBA")
    flat = Image.new("RGBA", im.size, WHITE)
    flat.alpha_composite(im)
    return flat


def square(im, size):
    return im.resize((size, size), Image.LANCZOS)


def rounded(im):
    """A circular version of a square icon, for android:roundIcon."""
    size = im.size[0]
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).ellipse([0, 0, size - 1, size - 1], fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(im, (0, 0), mask)
    return out


def ios_sizes():
    """Every PNG the primary set already ships, with the pixel size Contents.json expects."""
    path = os.path.join(IOS_ICONS, "AppIcon.appiconset", "Contents.json")
    with open(path, encoding="utf-8") as fh:
        doc = json.load(fh)
    sizes = {}
    for image in doc["images"]:
        name = image.get("filename")
        expected = image.get("expected-size")
        if name and expected:
            sizes[name] = int(expected)
    return doc, sizes


def write_ios(tiles, doc, sizes):
    """The primary set from the base tile, then one set per choice, all flattened on white.

    An alternate set carries only the sizes iOS asks for — iPhone and iPad, every scale — because
    that is the shape Xcode compiles into the catalog. The primary set keeps every idiom the
    project already shipped (watch and mac included); an alternate that repeats them is dropped by
    actool without a word, which is a silent failure on the phone.
    """
    # the entries Xcode expects in an alternate app icon set, and nothing else
    ios_rows = [
        ("20x20", "2x", 40), ("20x20", "3x", 60),
        ("29x29", "2x", 58), ("29x29", "3x", 87),
        ("40x40", "2x", 80), ("40x40", "3x", 120),
        ("60x60", "2x", 120), ("60x60", "3x", 180),
        ("1024x1024", "1x", 1024),
    ]
    ipad_rows = [
        ("20x20", "1x", 20), ("20x20", "2x", 40),
        ("29x29", "1x", 29), ("29x29", "2x", 58),
        ("40x40", "1x", 40), ("40x40", "2x", 80),
        ("76x76", "1x", 76), ("76x76", "2x", 152),
        ("83.5x83.5", "2x", 167),
    ]

    for key, ios_name, _android in VARIANTS:
        folder_name = "AppIcon" if ios_name is None else ios_name
        folder = os.path.join(IOS_ICONS, f"{folder_name}.appiconset")
        source = tiles[key]
        if ios_name is None:
            # the app's own icon: the same entries the project already declares, rewritten in place
            out_doc = {"images": []}
            for image in doc["images"]:
                row = dict(image)
                name = row.get("filename")
                if name:
                    square(source, sizes[name]).convert("RGB").save(os.path.join(folder, name))
                out_doc["images"].append(row)
            continue

        if os.path.isdir(folder):
            shutil.rmtree(folder)
        os.makedirs(folder)
        rows = []
        for idiom, source_rows in (("iphone", ios_rows), ("ipad", ipad_rows)):
            for size, scale, pixels in source_rows:
                filename = f"{key}_{idiom}_{pixels}.png"
                square(source, pixels).convert("RGB").save(os.path.join(folder, filename))
                rows.append({
                    "filename": filename,
                    "idiom": idiom,
                    "scale": scale,
                    "size": size,
                })
        with open(os.path.join(folder, "Contents.json"), "w", encoding="utf-8") as fh:
            json.dump({"images": rows, "info": {"author": "xcode", "version": 1}}, fh, indent=2)


def foreground(tile_image, size):
    """The mark alone, centred on a transparent canvas the launcher can mask."""
    # the mark's own box: everything in the tile that is not the white background
    diff = Image.new("L", tile_image.size, 0)
    px = tile_image.load()
    dp = diff.load()
    w, h = tile_image.size
    for y in range(0, h, 2):
        for x in range(0, w, 2):
            r, g, b, _a = px[x, y]
            if r < 246 or g < 246 or b < 246:
                dp[x, y] = 255
    box = diff.getbbox()
    if box is None:
        box = (0, 0, w, h)
    # widen the box to the step-2 sampling, then grow it a touch so the shadow survives
    box = (max(0, box[0] - 2), max(0, box[1] - 2), min(w, box[2] + 2), min(h, box[3] + 2))
    mark = tile_image.crop(box)
    scale = (size * MARK_WIDTH_FRACTION) / mark.width
    mark = mark.resize((max(1, int(mark.width * scale)), max(1, int(mark.height * scale))), Image.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.alpha_composite(mark, ((size - mark.width) // 2, (size - mark.height) // 2))
    return canvas


def write_android(tiles):
    for density, factor in DENSITIES.items():
        folder = os.path.join(ANDROID_RES, f"mipmap-{density}")
        os.makedirs(folder, exist_ok=True)
        for key, _ios, resource in VARIANTS:
            source = tiles[key]
            # the legacy icon: a square, and the round one some launchers ask for
            plain = square(source, int(48 * factor))
            plain.save(os.path.join(folder, f"{resource}.webp"), "WEBP", quality=95)
            rounded(plain).save(os.path.join(folder, f"{resource}_round.webp"), "WEBP", quality=95)
            # the adaptive foreground
            foreground(source, int(ADAPTIVE_DP * factor)).save(
                os.path.join(folder, f"{resource}_foreground.webp"), "WEBP", quality=95)

    anydpi = os.path.join(ANDROID_RES, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    for key, _ios, resource in VARIANTS:
        xml = (
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/ic_launcher_background"/>\n'
            f'    <foreground android:drawable="@mipmap/{resource}_foreground"/>\n'
            '</adaptive-icon>\n'
        )
        with open(os.path.join(anydpi, f"{resource}.xml"), "w", encoding="utf-8") as fh:
            fh.write(xml)


PBXPROJ = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                       "ios", "Runner.xcodeproj", "project.pbxproj")
PRIMARY_ICON_SETTING = "\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n"
ALL_ICONS_SETTING = "\t\t\t\tASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;\n"


def keep_every_icon_set_in_the_build():
    """Xcode 14 and later compile only the icon named in ASSETCATALOG_COMPILER_APPICON_NAME.

    Without this setting the alternate icon sets sit in the catalogue and never reach
    Assets.car, so UISupportsAlternateIcons still answers yes while nothing changes.
    """
    if not os.path.exists(PBXPROJ):
        return
    with open(PBXPROJ, encoding="utf-8") as fh:
        text = fh.read()
    if "INCLUDE_ALL_APPICON_ASSETS" in text:
        return
    text = text.replace(PRIMARY_ICON_SETTING, PRIMARY_ICON_SETTING + ALL_ICONS_SETTING)
    with open(PBXPROJ, "w", encoding="utf-8") as fh:
        fh.write(text)


def main():
    tiles = {key: tile(key) for key, _ios, _android in VARIANTS}
    doc, sizes = ios_sizes()
    write_ios(tiles, doc, sizes)
    write_android(tiles)
    keep_every_icon_set_in_the_build()
    print("wrote the iOS icon sets and the Android launcher icons")


if __name__ == "__main__":
    main()
