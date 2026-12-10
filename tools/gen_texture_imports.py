#!/usr/bin/env python3
"""Write Godot .import presets for PBR textures (VRAM compressed + mipmaps; normal
maps flagged) so the first headless import is already correct for 3D use."""
import glob
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality={hq}
compress/lossy_quality=0.7
compress/normal_map={normal}
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/size_limit=0
detect_3d/compress_to=0
"""


def main():
    n = 0
    for pattern in ("assets/textures/**/*.jpg", "assets/textures/**/*.png", "assets/products/**/*.png",
                    "assets/products/**/*.jpg"):
        for path in glob.glob(os.path.join(ROOT, pattern), recursive=True):
            imp = path + ".import"
            if os.path.exists(imp) and "uid=" in open(imp).read():
                continue  # already imported by Godot; keep its uid
            normal = 1 if ("_nor" in path or "_normal" in path) else 2
            hq = "true" if normal == 1 else "false"
            open(imp, "w").write(TEMPLATE.format(normal=normal, hq=hq))
            n += 1
    print(f"{n} texture import presets written")


if __name__ == "__main__":
    main()
