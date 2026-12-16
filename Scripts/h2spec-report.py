#!/usr/bin/env python3
"""Require a complete, passing strict h2spec 2.6.0 report."""
import sys
import xml.etree.ElementTree as ET


def check(path):
    cases = ET.parse(path).getroot().findall(".//testcase")
    if len(cases) != 147 or any(case.find("skipped") is not None for case in cases):
        raise ValueError("Expected all 147 strict h2spec cases without skips")
    for case in cases:
        errors = case.findall("error") + case.findall("failure")
        for error in errors:
            key = (case.get("package"), case.get("classname"))
            raise ValueError(f"Conformance failure: {key}: {error.text}")
    print("h2spec: 147/147 passed; no exceptions or skips")


if __name__ == "__main__":
    check(sys.argv[1])
