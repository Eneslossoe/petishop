#!/usr/bin/env python3
"""Attach the material-remap post-import script to every Blender-generated .glb
(assets/models/{store,fixtures,products,props}). Run after the Blender builders;
the next Godot import picks it up. Existing uids are preserved."""
import glob
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = 'import_script/path="res://addons/petishop_pipeline/post_import_remap.gd"'
DIRS = ("store", "fixtures", "products", "props", "city")


def main():
    n = 0
    for d in DIRS:
        for glb in glob.glob(os.path.join(ROOT, "assets", "models", d, "**", "*.glb"), recursive=True):
            imp = glb + ".import"
            if os.path.exists(imp):
                s = open(imp).read()
                if SCRIPT in s:
                    continue
                s = re.sub(r'import_script/path="[^"]*"', SCRIPT, s) if "import_script/path" in s else \
                    s.replace("[params]\n", "[params]\n\n" + SCRIPT + "\n", 1)
                # force reimport: drop the imported md5 so Godot refreshes it
                for md5 in glob.glob(os.path.join(ROOT, ".godot", "imported", os.path.basename(glb) + "-*.md5")):
                    os.remove(md5)
            else:
                s = '[remap]\n\nimporter="scene"\nresource_type="PackedScene"\n\n[params]\n\n' + SCRIPT + "\n"
            open(imp, "w").write(s)
            n += 1
    print(f"{n} model import files updated")


if __name__ == "__main__":
    main()
