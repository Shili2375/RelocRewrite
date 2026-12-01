#!/usr/bin/env python3
"""Apply the reviewed PathLab presentation-only UI overlay to a pinned source."""
import argparse
import json
from pathlib import Path
import subprocess

TRANSLATIONS = {
    "en": ["Show place details", "Hide place details", "Expanded", "Collapsed"],
    "zh-Hans": ["展开地点详情", "收起地点详情", "已展开", "已收起"],
    "zh-Hant": ["展開地點詳情", "收起地點詳情", "已展開", "已收起"],
    "ja": ["場所の詳細を表示", "場所の詳細を隠す", "展開済み", "折りたたみ済み"],
    "ko": ["장소 세부 정보 펼치기", "장소 세부 정보 접기", "펼쳐짐", "접힘"],
    "ar": ["إظهار تفاصيل المكان", "إخفاء تفاصيل المكان", "موسّع", "مطوي"],
}
KEYS = ["expand", "collapse", "expanded", "collapsed"]
COPY_LABELS = {"en": "Copy place coordinates", "zh-Hans": "复制地点坐标", "zh-Hant": "複製地點座標", "ja": "場所の座標をコピー", "ko": "장소 좌표 복사", "ar": "نسخ إحداثيات المكان"}
ROUTE_OPTIONS = {"en": "Route options", "zh-Hans": "路线选项", "zh-Hant": "路線選項", "ja": "ルートオプション", "ko": "경로 옵션", "ar": "خيارات المسار"}
ALLOWED_UI = {"Reloc/UI/MapPickerView.swift", "Reloc/UI/RelocTheme.swift", "Reloc/UI/RelocApp.swift", "Reloc/UI/PlacesSheet.swift", "Reloc/UI/ProtocolLogsView.swift", "Reloc/UI/ConfigurationView.swift", "Reloc/UI/FavoriteEditorSheet.swift", "Reloc/UI/AntiSnapbackRulesSheet.swift", "Reloc/UI/JoystickPadView.swift", "Reloc/UI/WebMercatorMapView.swift"}

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--source", type=Path, required=True)
    args = p.parse_args()
    root = args.source.resolve()
    overlay = json.loads((Path(__file__).parent / "map-ui-overlay.json").read_text(encoding="utf-8"))
    git = ["git", "-C", str(root)]
    head = subprocess.check_output(git + ["rev-parse", "HEAD"], text=True).strip()
    if head != overlay["upstream"]:
        raise SystemExit("Unexpected upstream version.")
    subprocess.run(git + ["diff", "--exit-code", "HEAD", "--", "Reloc/Core", "Reloc/UI"], check=True)
    texts = {}
    for op in overlay["operations"]:
        path = op["path"]
        if path not in ALLOWED_UI:
            raise SystemExit("Unexpected code modification: " + path)
        s = texts.get(path)
        if s is None:
            s = (root / path).read_text(encoding="utf-8")
        a = s.index(op["start"]) if op["start"] is not None else 0
        b = s.index(op["end"], a + len(op["start"] or "")) if op["end"] is not None else len(s)
        scope = s[a:b]
        if scope.count(op["old"]) != 1:
            raise SystemExit("UI patch failed to match uniquely: " + op["old"][:80])
        texts[path] = s[:a] + scope.replace(op["old"], op["new"], 1) + s[b:]
    for path, content in texts.items():
        (root / path).write_text(content, encoding="utf-8")
    for lang, translations in TRANSLATIONS.items():
        path = root / "Reloc/Resources" / (lang + ".lproj") / "Localizable.strings"
        if not path.is_file():
            raise SystemExit("Missing localization: " + lang)
        content = path.read_text(encoding="utf-8-sig")
        if "pathlab.panel.expand" in content:
            raise SystemExit("UI overlay already applied.")
        content += "\n/* PathLab place details accessibility */\n"
        for key, value in zip(KEYS, translations):
            content += f'"pathlab.panel.{key}" = "{value}";\n'
        content += f'"pathlab.copy.place" = "{COPY_LABELS[lang]}";\n'
        content += f'"pathlab.route.options" = "{ROUTE_OPTIONS[lang]}";\n'
        path.write_text(content, encoding="utf-8")
    subprocess.run(git + ["diff", "--exit-code", "HEAD", "--", "Reloc/Core"], check=True)
    changed = set(subprocess.check_output(git + ["diff", "--name-only", "HEAD", "--", "Reloc/UI"], text=True).splitlines())
    if changed != ALLOWED_UI:
        raise SystemExit("Unexpected UI changes: " + str(changed))
    print("PathLab map presentation overlay applied; original Core unchanged.")

if __name__ == "__main__":
    main()
