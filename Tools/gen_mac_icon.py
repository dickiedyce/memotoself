#!/usr/bin/env python3
"""Generate a macOS .icns app icon from the 1024px master."""
import os, subprocess
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MASTER = "/tmp/icon_1024.png"
ICONSET = os.path.join(ROOT, "macOS", "Assets.xcassets", "AppIcon.appiconset")
os.makedirs(ICONSET, exist_ok=True)

# macOS iconset sizes
sizes = [16, 32, 64, 128, 256, 512, 1024]
base = Image.open(MASTER).convert("RGBA")  # keep alpha (rounded corners are transparent)
for s in sizes:
    for scale in (1, 2):
        px = s * scale
        if px > 1024:
            continue
        fn = f"icon_{s}x{s}{'@2x' if scale==2 else ''}.png"
        base.resize((px, px), Image.LANCZOS).save(os.path.join(ICONSET, fn), "PNG")

# Build .icns via iconutil
icns_out = os.path.join(ROOT, "macOS", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.icns")
r = subprocess.run(["iconutil", "-c", "icns", ICONSET, "-o", icns_out], capture_output=True, text=True)
print("iconutil:", r.returncode, r.stderr.strip()[:200])
print("wrote", icns_out if os.path.exists(icns_out) else "FAILED")
