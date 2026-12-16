#!/usr/bin/env python3
import contextlib
import importlib.util
import io
from pathlib import Path
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("report", Path(__file__).with_name("h2spec-report.py"))
report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report)


class ConformanceGateTests(unittest.TestCase):
    def document(self):
        root = ET.Element("testsuites")
        suite = ET.SubElement(root, "testsuite")
        for index in range(147):
            ET.SubElement(suite, "testcase", package="test", classname=str(index))
        return root

    def check(self, root):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.xml"
            ET.ElementTree(root).write(path)
            with contextlib.redirect_stdout(io.StringIO()):
                report.check(path)

    def test_complete_pass(self):
        self.check(self.document())

    def test_former_exception_is_rejected(self):
        root = self.document()
        case = root.find(".//testcase")
        case.set("package", "http2/5.1")
        case.set("classname", "closed: Sends a HEADERS frame")
        error = ET.SubElement(case, "error")
        error.text = "RST_STREAM Frame (length:4, flags:0x00, stream_id:1)"
        with self.assertRaises(ValueError):
            self.check(root)
        error.text = "Timeout"
        with self.assertRaises(ValueError):
            self.check(root)

    def test_unexpected_failure_rejected(self):
        root = self.document()
        ET.SubElement(root.find(".//testcase"), "failure").text = "unexpected"
        with self.assertRaises(ValueError):
            self.check(root)

    def test_incomplete_or_skipped_run_rejected(self):
        with self.assertRaises(ValueError):
            self.check(ET.Element("testsuites"))
        root = self.document()
        ET.SubElement(root.find(".//testcase"), "skipped")
        with self.assertRaises(ValueError):
            self.check(root)


if __name__ == "__main__":
    unittest.main()
