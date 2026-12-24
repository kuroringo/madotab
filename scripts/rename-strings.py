#!/usr/bin/env python3
"""Show the app as MadoTab without editing upstream strings, so merges from upstream stay clean."""
import glob, json, os, plistlib, subprocess, sys

OLD, NEW = "DockDoor", "MadoTab"
# These talk about the original project and must keep its name.
KEEP = {"Support DockDoor", "DockDoor is open source on GitHub"}

resources = os.path.join(sys.argv[1], "Contents/Resources")
with open(sys.argv[2], "rb") as f:
    keys = [k for k in json.load(f)["strings"] if OLD in k and k not in KEEP]

# English has no strings file of its own upstream: the key is the text.
english = resources + "/en.lproj/Localizable.strings"
if not os.path.exists(english):
    os.makedirs(os.path.dirname(english), exist_ok=True)
    with open(english, "wb") as f:
        plistlib.dump({}, f)

changed = 0
for path in glob.glob(resources + "/*.lproj/Localizable.strings"):
    # Compiled .strings files can be UTF-16, which plistlib cannot read directly.
    table = plistlib.loads(subprocess.check_output(["plutil", "-convert", "binary1", "-o", "-", path]))
    if path.endswith("/en.lproj/Localizable.strings"):
        for key in keys:
            table.setdefault(key, key)  # English normally falls back to the key itself
    for key, value in table.items():
        if key not in KEEP and isinstance(value, str) and OLD in value:
            table[key] = value.replace(OLD, NEW)
            changed += 1
    with open(path, "wb") as f:
        plistlib.dump(table, f, fmt=plistlib.FMT_BINARY)
print(f"renamed {changed} strings")
if not changed:
    sys.exit("no strings renamed: did the resource format change?")
