"""Fault injection confined to the caller's temporary UCM tree."""
# SPDX-License-Identifier: CC0-1.0
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
old = "If.codec_default"
if text.count(old) != 1:
    raise SystemExit("expected exactly one stock codec_default anchor")
path.write_text(text.replace(old, "If.px13_test_missing_anchor", 1))
