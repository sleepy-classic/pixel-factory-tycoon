#!/usr/bin/env python3
"""Check a Rojo-built .rbxlx place file.

Checks:
  * file exists and is larger than 100 KB
  * all expected services are present
  * every Script / ModuleScript / LocalScript has a non-empty Source property
  * prints script counts per service

Usage: python3 tools/check-place.py PixelFactoryTycoon.rbxlx
Exit code 0 only when every check passes.
"""

import os
import sys
import xml.etree.ElementTree as ET

EXPECTED_SERVICES = [
    "ReplicatedStorage",
    "ServerScriptService",
    "ServerStorage",
    "StarterPlayer",
    "StarterGui",
    "Workspace",
    "Lighting",
]
SCRIPT_CLASSES = {"Script", "ModuleScript", "LocalScript"}
MIN_SIZE = 100 * 1024


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: check-place.py <place.rbxlx>")
        return 2
    path = sys.argv[1]
    if not os.path.isfile(path):
        print(f"FAIL: {path} does not exist")
        return 1

    size = os.path.getsize(path)
    if size < MIN_SIZE:
        print(f"FAIL: {path} is only {size} bytes (need over {MIN_SIZE})")
        return 1

    tree = ET.parse(path)
    root = tree.getroot()

    services = {}
    scripts = []
    empty = []

    # Walk parent/child using the item tree; referent resolution is not needed.
    def walk(node, chain):
        for item in node.findall("Item"):
            cls = item.get("class")
            name_el = item.find("Properties/string[@name='Name']")
            name = name_el.text if name_el is not None else "?"
            child_chain = chain + [name]
            if len(child_chain) == 1:
                services[name] = cls
            if cls in SCRIPT_CLASSES:
                # Rojo writes Source as <string>; Studio may write ProtectedString.
                source = item.find("Properties/string[@name='Source']")
                if source is None:
                    source = item.find("Properties/ProtectedString[@name='Source']")
                text = source.text if source is not None and source.text else ""
                scripts.append((cls, "/".join(child_chain), text.strip()))
                if not text.strip():
                    empty.append("/".join(child_chain))
            walk(item, child_chain)

    walk(root, [])

    ok = True
    missing = [s for s in EXPECTED_SERVICES if s not in services]
    if missing:
        print("FAIL: missing services:", ", ".join(missing))
        ok = False
    else:
        print("services: OK (" + ", ".join(EXPECTED_SERVICES) + ")")

    print(f"file size: {size} bytes ({size / 1024:.1f} KB)")
    print(f"scripts: {len(scripts)}")
    by_class = {}
    for cls, _, _ in scripts:
        by_class[cls] = by_class.get(cls, 0) + 1
    print("script types: " + ", ".join(f"{k}={v}" for k, v in sorted(by_class.items())))

    if empty:
        print("FAIL: scripts with empty Source:")
        for name in empty:
            print("  -", name)
        ok = False
    else:
        print("all script sources: non-empty")

    # Guard against accidental placeholders in a shipping build.
    for cls, name, text in scripts:
        if "PLACEHOLDER" in text.upper():
            print(f"FAIL: placeholder text found in {name}")
            ok = False

    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
