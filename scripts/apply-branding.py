#!/usr/bin/env python3
"""Apply PathLab display branding to the pinned Reloc source.
Only touches project metadata, localized display strings and app icon.
Does not modify Swift/Objective-C code, protocol identities or credentials.
"""
from pathlib import Path
import argparse
import hashlib
import re
import shutil
import struct
import subprocess

UPSTREAM = "31d43fbf108f0202c2188f699c5fa0e3b0a8bd67"
NAME = "PathLab"
LOCALIZED_BRAND_KEYS = {
    "settings.background_mode.footer",
    "settings.shortcuts.footer",
    "pip.header",
    "pip.step3.enable.subtitle",
    "intent.error.permission_denied",
    "intent.error.route_not_found",
}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--icon", type=Path, required=True)
    args = parser.parse_args()
    root = args.source.resolve()
    icon = args.icon.resolve()
    revision = subprocess.check_output(["git", "-C", str(root), "rev-parse", "HEAD"], text=True).strip()
    if revision != UPSTREAM:
        raise SystemExit("Unexpected upstream revision; review branding before updating.")
    project = root / "project.yml"
    text = project.read_text(encoding="utf-8")
    expected = "        CFBundleDisplayName: Reloc"
    if text.count(expected) != 1:
        raise SystemExit("Expected upstream display name not found.")
    text = text.replace(expected, f"        CFBundleDisplayName: {NAME}")
    text = text.replace("keep Reloc ", f"keep {NAME} ")
    project.write_text(text, encoding="utf-8")
    resources = root / "Reloc/Resources"
    locales = sorted(resources.glob("*.lproj/InfoPlist.strings"))
    if not locales:
        raise SystemExit("Missing localized InfoPlist files.")
    for file in locales:
        text = file.read_text(encoding="utf-8-sig")
        text = text.replace("Reloc", NAME)
        display = f'"CFBundleDisplayName" = "{NAME}";'
        text, count = re.subn(r'(?m)^\s*"CFBundleDisplayName"\s*=.*?;\s*$', display, text)
        if not count:
            text = display + "\n" + text
        file.write_text(text, encoding="utf-8")
        strings = file.with_name("Localizable.strings")
        if strings.is_file():
            lines = strings.read_text(encoding="utf-8-sig").splitlines(keepends=True)
            for i, line in enumerate(lines):
                match = re.match(r'\s*"([^"]+)"\s*=', line)
                if match and match.group(1) in LOCALIZED_BRAND_KEYS:
                    key, sep, value = line.partition("=")
                    lines[i] = key + sep + value.replace("Reloc", NAME)
            strings.write_text("".join(lines), encoding="utf-8")
    data = icon.read_bytes()
    if len(data) < 33 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise SystemExit("Replacement icon must be a PNG.")
    if struct.unpack(">II", data[16:24]) != (1024, 1024):
        raise SystemExit("Replacement icon must be 1024 x 1024.")
    destination = resources / "Assets.xcassets/AppIcon.appiconset/AppIcon.png"
    if destination.read_bytes() == data:
        raise SystemExit("Replacement icon is identical to upstream.")
    shutil.copyfile(icon, destination)
    assert destination.read_bytes() == data
    subprocess.run(["git", "-C", str(root), "diff", "--exit-code", "HEAD", "--", "Reloc/Core", "Reloc/UI"], check=True)
    print(f"Brand: {NAME}; locales: {len(locales)}; icon SHA-256: {hashlib.sha256(data).hexdigest()}")
    print("Original Core and UI code unchanged.")

if __name__ == "__main__":
    main()
