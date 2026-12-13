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
import re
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

    # Visual setup that must be baked into the place, not left to Studio.
    def service_item(class_name):
        for item in root.findall("Item"):
            if item.get("class") == class_name:
                return item
        return None

    def prop(item, kind, name):
        if item is None:
            return None
        node = item.find(f"Properties/{kind}[@name='{name}']")
        return node.text if node is not None else None

    def number(item, name):
        value = prop(item, "float", name)
        try:
            return float(value)
        except (TypeError, ValueError):
            return None

    lighting = service_item("Lighting")
    workspace = service_item("Workspace")
    wants = {
        "Brightness": 2.2,
        "ClockTime": 16.8,
        "ShadowSoftness": 0.35,
        "ExposureCompensation": 0.2,
    }
    bad = []
    for name, expected in wants.items():
        value = number(lighting, name)
        if value is None or abs(value - expected) > 0.001:
            bad.append(f"{name}={value} (want {expected})")
    # Rojo writes Enum.Technology.Future as its numeric token value (4).
    technology = prop(lighting, "token", "Technology")
    if technology not in ("4", "Future"):
        bad.append(f"Technology={technology} (want Future)")
    if prop(lighting, "bool", "GlobalShadows") != "true":
        bad.append("GlobalShadows is not true")

    effect_classes = {
        child.get("class") for child in (lighting.findall("Item") if lighting is not None else [])
    }
    for class_name in ("Atmosphere", "Sky", "BloomEffect", "ColorCorrectionEffect", "SunRaysEffect"):
        if class_name not in effect_classes:
            bad.append(f"missing Lighting.{class_name}")

    # The cinematic rig from the style brief: warm key light, cool fill, haze,
    # bloom only on lamps, gentle grade.
    effect_wants = {
        "Atmosphere": {"Density": 0.3, "Haze": 1.6, "Glare": 0.4},
        "BloomEffect": {"Threshold": 0.9, "Intensity": 0.5},
        "ColorCorrectionEffect": {"Saturation": 1.1, "Contrast": 1.06},
    }
    for class_name, props in effect_wants.items():
        item = None
        if lighting is not None:
            for child in lighting.findall("Item"):
                if child.get("class") == class_name:
                    item = child
                    break
        for name, expected in props.items():
            value = number(item, name)
            if value is None or abs(value - expected) > 0.001:
                bad.append(f"{class_name}.{name}={value} (want {expected})")

    if prop(workspace, "bool", "StreamingEnabled") != "true":
        bad.append("Workspace.StreamingEnabled is not true")

    if bad:
        print("FAIL: lighting / streaming:")
        for entry in bad:
            print("  -", entry)
        ok = False
    else:
        print("lighting: OK (Future, warm key 16.8, haze 1.6, bloom 0.9, grade 1.1/1.06, SunRays)")
        print("streaming: OK (StreamingEnabled = true)")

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

    # Members that do not exist (or are not signals) on their class. These
    # compile fine and only fail at runtime in a live server, which is exactly
    # the class of bug that costs a publish.
    legacy = [
        ("UserInputService.LastInputType (use GetLastInputType())", re.compile(r"\bLastInputType\b(?!Changed)")),
        ("TouchTapIn (use TouchTapInWorld)", re.compile(r"\bTouchTapIn\b(?!World)")),
        ("TouchTapOut", re.compile(r"\bTouchTapOut\b")),
        ("MouseEnter", re.compile(r"\bMouseEnter\b")),
        ("SelectionImageObject", re.compile(r"\bSelectionImageObject\b")),
        (
            "FindFirstChild on a service",
            re.compile(
                r"\b(?:UserInputService|MarketplaceService|GuiService|Players|RunService|TweenService|CollectionService):FindFirstChild"
            ),
        ),
    ]
    hits = []
    for cls, name, text in scripts:
        for line_no, line in enumerate(text.splitlines(), 1):
            for label, pattern in legacy:
                if pattern.search(line):
                    hits.append(f"{name}:{line_no}: {label}")
    if hits:
        print("FAIL: removed or legacy API members found:")
        for hit in hits:
            print("  -", hit)
        ok = False
    else:
        print("legacy API scan: OK (no removed members, no service FindFirstChild)")

    # Phone first HUD: no fixed horizontal size over 400 px, and the safe area
    # flags must be switched on in the HUD ScreenGui.
    width_patterns = [
        re.compile(r"UDim2\.fromOffset\(\s*(\d+)"),
        re.compile(r"UDim2\.new\(\s*0\s*,\s*(\d+)"),
        re.compile(r"UDim2\.new\(\s*1\s*,\s*(-?\d+)"),
    ]
    wide = []
    for cls, name, text in scripts:
        for line_no, line in enumerate(text.splitlines(), 1):
            for pattern in width_patterns:
                match = pattern.search(line)
                if match and abs(int(match.group(1))) > 400:
                    wide.append(f"{name}:{line_no}: fixed width {match.group(1)} px")
    if wide:
        print("FAIL: HUD widths over 400 px:")
        for hit in wide:
            print("  -", hit)
        ok = False
    else:
        print("hud widths: OK (nothing wider than 400 px, scale and lists used)")

    hud_source = "".join(
        text for cls, name, text in scripts if name.endswith("Client/Hud") or name.endswith("Client.Hud")
    )
    safe_checks = {
        "IgnoreGuiInset = false": "IgnoreGuiInset = false" in hud_source,
        "ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets": "ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets"
        in hud_source,
        "ClipToDeviceSafeArea = true": "ClipToDeviceSafeArea = true" in hud_source,
    }
    missing_safe = [key for key, present in safe_checks.items() if not present]
    if missing_safe:
        print("FAIL: safe area not set:")
        for key in missing_safe:
            print("  -", key)
        ok = False
    else:
        print("safe area: OK (inset off, DeviceSafeInsets, clipped to device safe area)")

    # Every ScreenGui the client uses must exist in StarterGui, and the module
    # that builds it must be in the place. This is the bug that makes a HUD
    # silently miss from a published place.
    starter = service_item("StarterGui")
    gui_names = []
    if starter is not None:
        for child in starter.findall("Item"):
            if child.get("class") == "ScreenGui":
                found = prop(child, "string", "Name")
                if found:
                    gui_names.append(found)
    wanted_guis = ["PixelFactoryHUD", "PixelFactoryTutorial"]
    missing_guis = [name for name in wanted_guis if name not in gui_names]
    module_names = {name.rsplit("/", 1)[-1] for cls, name, text in scripts}
    missing_modules = [
        name for name in ("Hud", "Tutorial", "LayoutCheck", "Effects", "Sfx", "PixelIcon", "FactoryLook") if name not in module_names
    ]
    if missing_guis or missing_modules:
        print("FAIL: StarterGui / client modules:")
        for name in missing_guis:
            print(f"  - ScreenGui {name} is not in StarterGui")
        for name in missing_modules:
            print(f"  - module {name} is not in the place")
        ok = False
    else:
        print("starter gui: OK (" + ", ".join(gui_names) + ") + Hud, Tutorial, LayoutCheck, Effects, Sfx, PixelIcon, FactoryLook modules")

    has_layout_printer = any("[PFT Layout] PASS" in text for cls, name, text in scripts)
    if not has_layout_printer:
        print("FAIL: the client layout self-check printer is missing")
        ok = False
    else:
        print("layout self-check: OK ([PFT Layout] printer present)")

    has_effects_printer = any("[PFT Effects]" in text for cls, name, text in scripts)
    if not has_effects_printer:
        print("FAIL: the [PFT Effects] boot printer is missing")
        ok = False
    else:
        print("effects self-check: OK ([PFT Effects] boot line present)")

    has_look_printer = any("[PFT Look]" in text for cls, name, text in scripts)
    has_brick = any("Enum.Material.Brick" in text for cls, name, text in scripts)
    if not has_look_printer or not has_brick:
        print("FAIL: the look pass is missing from the place:")
        if not has_look_printer:
            print("  - [PFT Look] boot printer")
        if not has_brick:
            print("  - textured Brick material")
        ok = False
    else:
        print("look self-check: OK ([PFT Look] boot line present, textured materials in the place)")

    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
