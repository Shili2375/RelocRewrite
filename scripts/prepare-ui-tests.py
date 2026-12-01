#!/usr/bin/env python3
"""Add a simulator-only test target to a temporary upstream checkout."""
from pathlib import Path
import sys
import shutil

root = Path(sys.argv[1])
project = root / "project.yml"
data = project.read_text(encoding="utf-8")
assert "PathLabUITests:" not in data
test_dir = root / "PathLabUITests"
test_dir.mkdir()
shutil.copyfile(Path(__file__).parent.parent / "tests/PathLabLayoutTests.swift", test_dir / "PathLabLayoutTests.swift")
data = data.replace("    EXCLUDED_ARCHS[sdk=iphonesimulator*]: x86_64\n", "")
data += """
  PathLabUITests:
    type: bundle.ui-testing
    platform: iOS
    sources:
      - PathLabUITests
    dependencies:
      - target: Reloc
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: dev.pathlab.ui-tests
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: Reloc
schemes:
  PathLabUIValidation:
    build:
      targets:
        Reloc: all
        PathLabUITests: [test]
    test:
      targets:
        - PathLabUITests
      gatherCoverageData: false
"""
project.write_text(data, encoding="utf-8")
