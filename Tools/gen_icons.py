#!/usr/bin/env python3
"""Generate AppIcon asset catalogs (iOS + watchOS) from a 1024px master icon."""
import os, subprocess, sys
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MASTER = "/tmp/icon_1024.png"

def render(src, out, size):
    im = Image.open(src).convert("RGB")
    im = im.resize((size, size), Image.LANCZOS)
    im.save(out, "PNG")

def write_contents_json(path, images, extra_props=None):
    import json
    props = extra_props or {}
    data = {"images": images, "info": {"author": "xcode", "version": 1}}
    if props:
        data["properties"] = props
    with open(path, "w") as f:
        json.dump(data, f, indent=2)

# ---- iOS AppIcon (single 1024 marketing + legacy size set) -----------------
def build_ios():
    base = os.path.join(ROOT, "iOS", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(base, exist_ok=True)
    sizes = [
        ("iphone", 20, [2, 3]),
        ("iphone", 29, [2, 3]),
        ("iphone", 40, [2, 3]),
        ("iphone", 60, [2, 3]),
        ("ipad", 20, [1, 2]),
        ("ipad", 29, [1, 2]),
        ("ipad", 40, [1, 2]),
        ("ipad", 76, [1, 2]),
        ("ipad", 83.5, [2]),
    ]
    images = []
    for idiom, pt, scales in sizes:
        for scale in scales:
            px = int(pt * scale)
            fn = f"{idiom}-{pt}x{scale}.png"
            render(MASTER, os.path.join(base, fn), px)
            images.append({
                "filename": fn,
                "idiom": idiom,
                "scale": f"{scale}x",
                "size": f"{pt}x{pt}",
            })
    # marketing 1024 (app store)
    render(MASTER, os.path.join(base, "ios-marketing-1024.png"), 1024)
    images.append({"filename": "ios-marketing-1024.png", "idiom": "ios-marketing", "scale": "1x", "size": "1024x1024"})
    write_contents_json(os.path.join(base, "Contents.json"), images)

# ---- watchOS AppIcon -------------------------------------------------------
def build_watch():
    base = os.path.join(ROOT, "watchOS", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(base, exist_ok=True)
    # watchOS 1024 marketing is the only required one for modern watchOS
    render(MASTER, os.path.join(base, "watch-marketing-1024.png"), 1024)
    images = [
        {"filename": "watch-marketing-1024.png", "idiom": "watch-marketing", "scale": "1x", "size": "1024x1024"},
        {"idiom": "universal", "platform": "watchos", "size": "1024x1024"},
    ]
    # Also emit common watch icon sizes for the watch companion app
    watch_sizes = [
        (24, [2]), (27.5, [2]), (29, [2, 3]), (33, [2]), (40, [2]), (44, [2]), (46, [2]), (50, [2]), (51, [2]), (54, [2]),
    ]
    for pt, scales in watch_sizes:
        for scale in scales:
            px = int(pt * scale)
            fn = f"watch-{pt}x{scale}.png"
            render(MASTER, os.path.join(base, fn), px)
            images.append({"filename": fn, "idiom": "watch", "role": "appLauncher", "scale": f"{scale}x", "size": f"{pt}x{pt}"})
    write_contents_json(os.path.join(base, "Contents.json"), images)

build_ios()
build_watch()
print("icons generated")
