#!/usr/bin/env python3
"""Fail if index.html's script looks up an element ID that the file never defines.

Catches a bad merge that drops markup but keeps the code using it.
Run: python3 scripts/check_dom_ids.py
"""
import pathlib
import re
import sys

html = pathlib.Path(__file__).resolve().parent.parent.joinpath("index.html").read_text(encoding="utf-8")
defined = set(re.findall(r'(?<![-\w])id\s*=\s*"([^"$]+)"', html))
defined |= set(re.findall(r'\.id\s*=\s*"([^"]+)"', html))
used = set(re.findall(r'(?<![\w$])\$\(\s*"([^"]+)"\s*\)', html))
used |= set(re.findall(r'getElementById\(\s*"([^"]+)"\s*\)', html))
missing = sorted(used - defined)
if missing:
    sys.exit("index.html uses IDs that do not exist: " + ", ".join(missing))
print(f"ok: {len(used)} IDs looked up, all defined")
