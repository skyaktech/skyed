"""Checks scripts/check-coverage.py: 100% of the lines in Files/, 90% of the rest of `core`."""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = "core/Sources/SkyedCore"


def check(files):
    """Runs the script on a report with these files: path from the repository -> (lines, covered)."""
    listed = [{"filename": str(ROOT / path), "summary": {"lines": {"count": count, "covered": covered}}}
              for path, (count, covered) in files.items()]
    with tempfile.NamedTemporaryFile("w", suffix=".json") as report:
        json.dump({"data": [{"files": listed}]}, report)
        report.flush()
        return subprocess.run(["/usr/bin/python3", str(ROOT / "scripts/check-coverage.py"), report.name],
                              capture_output=True, text=True)


class CoverageTest(unittest.TestCase):
    def assert_passes(self, files):
        result = check(files)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def assert_fails(self, files, message):
        result = check(files)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(message, result.stderr)

    def test_loading_and_saving_need_every_line(self):
        self.assert_passes({f"{SOURCES}/Files/A.swift": (1000, 1000)})
        self.assert_fails({f"{SOURCES}/Files/A.swift": (1000, 999)}, "Files/")

    def test_the_rest_needs_90_percent_in_total(self):
        files = {f"{SOURCES}/Files/A.swift": (10, 10), f"{SOURCES}/B.swift": (50, 50)}
        self.assert_passes({**files, f"{SOURCES}/Find/C.swift": (50, 40)})
        self.assert_fails({**files, f"{SOURCES}/Find/C.swift": (50, 39)}, "rest of core")

    def test_tests_do_not_count(self):
        self.assert_passes({f"{SOURCES}/Files/A.swift": (10, 10), "core/Tests/SkyedCoreTests/T.swift": (10, 0)})

    def test_a_report_without_loading_and_saving_fails(self):
        self.assert_fails({}, "Files/")
        self.assert_fails({f"{SOURCES}/B.swift": (10, 10)}, "Files/")


if __name__ == "__main__":
    unittest.main()
