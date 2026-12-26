"""Checks the fuzzer: it finds a planted crash and a planted hang, and nothing in Skyed's own code.

Usage: fuzz_test.py FUZZER, the program that `make fuzz` builds.
"""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

FUZZER = sys.argv.pop(1) if len(sys.argv) > 1 else "core/.build/fuzz/release/Fuzz"


class FuzzTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.input = Path(folder.name) / "input"

    def fuzz(self, target, *arguments):
        return subprocess.run([FUZZER, target, str(self.input), *arguments], capture_output=True, text=True,
                              timeout=90)

    def assert_finds(self, target, expected, message):
        result = self.fuzz(target, "60")  # Mostly a few seconds, but it depends on luck and on the Mac.
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(message, result.stderr)
        self.assertEqual(self.input.read_bytes()[:len(expected)], expected)
        again = self.fuzz(target)  # Without a time it repeats the input that it kept.
        self.assertNotEqual(again.returncode, 0, again.stdout)
        self.assertIn(message, again.stderr)

    def test_finds_a_crash_that_needs_four_right_bytes(self):
        self.assert_finds("planted-crash", b"BUG!", "planted")

    def test_finds_a_hang(self):
        self.assert_finds("planted-hang", b"Z", "hang")

    def test_finds_nothing_in_loading_saving_and_find(self):
        for target in ["load", "save", "find"]:
            with self.subTest(target):
                result = self.fuzz(target, "3")
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr[-5000:])
                self.assertRegex(result.stdout, rf"{target}: [1-9]\d* inputs, [1-9]\d* kept")


if __name__ == "__main__":
    unittest.main()
