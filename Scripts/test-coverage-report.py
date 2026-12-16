#!/usr/bin/env python3
"""Exercise the CI gate with a missing C function and a fully covered function."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


class CoverageGateTests(unittest.TestCase):
    def run_gate(self, count):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = "/workspace/Sources/CWPKOpenSSL/WPKOpenSSL.c"
            fixture = {"data": [{
                "files": [{"filename": source, "summary": {
                    "functions": {"covered": int(count > 0), "count": 1},
                    "lines": {"covered": int(count > 0), "count": 1, "percent": 100 if count else 0}}}],
                "functions": [{"name": "wpk_tls_read", "count": count,
                               "filenames": [source], "regions": [[1, 1, 1, 10, count, 0, 0, 0]]}]
            }]}
            input_file = root / "coverage.json"
            input_file.write_text(json.dumps(fixture))
            report = root / "report.md"
            result = subprocess.run(["python3", str(Path(__file__).with_name("coverage-report.py")),
                                     str(input_file), "--label", "fixture", "--output", str(report),
                                     "--require-named-functions"], capture_output=True, text=True)
            return result.returncode, report.read_text()

    def test_uncovered_function_fails_and_remains_visible(self):
        code, report = self.run_gate(0)
        self.assertEqual(code, 1)
        self.assertIn("wpk_tls_read", report)
        self.assertIn("**0/1**", report)

    def test_covered_function_passes(self):
        code, report = self.run_gate(4)
        self.assertEqual(code, 0)
        self.assertIn("**1/1**", report)


if __name__ == "__main__":
    unittest.main()
