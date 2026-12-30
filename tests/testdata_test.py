"""Checks step 1.2: `make testdata` makes every sample, and the same bytes on every run."""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "testdata" / "SHA256SUMS"

KB, MB = 1_000, 1_000_000
LANGUAGES = {"json": "json", "javascript": "js", "typescript": "ts", "rust": "rs", "markdown": "md",
             "html": "html", "toml": "toml", "yaml": "yaml",
             "shell": "sh", "python": "py", "css": "css", "swift": "swift"}
SIZES = {f"{lang}-{name}.{ext}": size
         for lang, ext in LANGUAGES.items()
         for name, size in (("100kb", 100 * KB), ("1mb", MB), ("2mb", 2 * MB))}
SIZES.update({f"{lang}-{size}mb.{LANGUAGES[lang]}": size * MB for lang in ("json", "rust") for size in (16, 100)})
SIZES["json-one-line-10mb.json"] = 10 * MB
# Code that each block of a language contains; together they should fill the file.
SNIPPETS = {"json": ['"score": ', '"points": ['], "javascript": ["function total", "class Store", "const pattern"],
            "typescript": ["interface Record", "enum Level", "type Shape"], "markdown": ["## Part", "| Name |", "```rust"],
            "rust": ["pub struct User", "pub enum Event", "pub const LIMIT"], "html": ["<section", "<form", "<script>"],
            "toml": ["[[users]]", "active = true"], "yaml": ["- id: ", "active: true"],
            "shell": ["if [", "printf"], "python": ["def label", "return "],
            "css": [".item", "color:"], "swift": ["struct User", "func label"]}
SMALL = {"line-endings-lf.txt", "line-endings-crlf.txt", "line-endings-cr.txt", "line-endings-mixed.txt",
         "line-endings-unicode.txt", "utf8.txt", "utf8-bom.txt", "utf16-le.txt", "utf16-be.txt",
         "emoji.txt", "empty.txt", "binary.bin"}


def make_testdata(folder, **env):
    subprocess.run(["make", "-s", "testdata", f"TESTDATA={folder}"], cwd=ROOT, check=True, env={**os.environ, **env})


class TestdataTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory(prefix="skyed testdata ")
        cls.addClassCleanup(temp.cleanup)
        cls.folder = Path(temp.name)
        make_testdata(cls.folder)

    def read(self, name):
        return (self.folder / name).read_bytes()

    def assert_matches_manifest(self):
        self.assertEqual((self.folder / "SHA256SUMS").read_text(), MANIFEST.read_text())
        result = subprocess.run(["shasum", "-a", "256", "-c", str(MANIFEST)], cwd=self.folder,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_every_run_makes_identical_files(self):
        self.assert_matches_manifest()
        # Run again over damaged files, with settings that often leak into generated output.
        (self.folder / "utf8.txt").write_bytes(b"damaged")
        (self.folder / "rust-1mb.rs").unlink()
        make_testdata(self.folder, PYTHONHASHSEED="1", TZ="Asia/Tokyo", LC_ALL="C", LANG="C")
        self.assert_matches_manifest()

    def test_makes_every_sample_and_nothing_else(self):
        expected = set(SIZES) | SMALL
        self.assertEqual({path.name for path in self.folder.iterdir()}, expected | {"SHA256SUMS"})
        listed = {line.split("  ", 1)[1] for line in MANIFEST.read_text().splitlines()}
        self.assertEqual(listed, expected)

    def test_sizes_are_exact(self):
        self.assertEqual({name: (self.folder / name).stat().st_size for name in SIZES}, SIZES)

    def test_samples_are_full_of_their_language(self):
        for name, size in SIZES.items():
            if name == "json-one-line-10mb.json":
                continue
            text = self.read(name).decode()
            for snippet in SNIPPETS[name.split("-")[0]]:
                with self.subTest(name, snippet=snippet):
                    self.assertGreater(text.count(snippet), size / 2_000)

    def test_default_folder_is_testdata(self):
        command = subprocess.run(["make", "-n", "testdata"], cwd=ROOT, check=True, capture_output=True, text=True,
                                 env={k: v for k, v in os.environ.items() if k not in ("MAKEFLAGS", "MFLAGS")})
        self.assertIn('make-testdata.py "testdata"', command.stdout)

    def test_json_is_valid(self):
        for name in SIZES:
            if name.endswith(".json") and "100mb" not in name:
                with self.subTest(name):
                    self.assertGreater(len(json.loads(self.read(name))), 100)

    def test_one_line_json_has_no_line_break(self):
        self.assertEqual(len(self.read("json-one-line-10mb.json").decode().splitlines()), 1)

    def test_line_endings(self):
        def count(name):
            data = self.read(name)
            crlf = data.count(b"\r\n")
            return crlf, data.count(b"\r") - crlf, data.count(b"\n") - crlf

        for name, used in (("lf", (0, 0, 1)), ("crlf", (1, 0, 0)), ("cr", (0, 1, 0)), ("mixed", (1, 1, 1))):
            with self.subTest(name):
                self.assertEqual(tuple(int(n > 0) for n in count(f"line-endings-{name}.txt")), used)
        text = self.read("line-endings-unicode.txt").decode()
        for ending in "\v\f\u0085\u2028\u2029":
            self.assertIn(ending, text)

    def test_encodings(self):
        text = self.read("utf8.txt").decode("utf-8")
        self.assertFalse(text.startswith("\ufeff"))
        self.assertTrue(any(ord(c) > 0xFFFF for c in text), "needs a character that takes two UTF-16 units")
        self.assertEqual(self.read("utf8-bom.txt"), b"\xef\xbb\xbf" + text.encode("utf-8"))
        self.assertEqual(self.read("utf16-le.txt"), b"\xff\xfe" + text.encode("utf-16-le"))
        self.assertEqual(self.read("utf16-be.txt"), b"\xfe\xff" + text.encode("utf-16-be"))

    def test_emoji(self):
        text = self.read("emoji.txt").decode()
        parts = {"plain": "\U0001F600", "joined": "\u200d", "skin tone": "\U0001F3FD",
                 "flag": "\U0001F1F7\U0001F1F8", "keycap": "\ufe0f\u20e3"}
        for name, part in parts.items():
            with self.subTest(name):
                self.assertIn(part, text)

    def test_empty_and_binary(self):
        self.assertEqual(self.read("empty.txt"), b"")
        data = self.read("binary.bin")
        self.assertIn(0, data)
        with self.assertRaises(UnicodeDecodeError):
            data.decode("utf-8")

    def test_git_ignores_samples_but_not_the_manifest(self):
        def ignored(name):
            return subprocess.run(["git", "check-ignore", "-q", "--no-index", f"testdata/{name}"], cwd=ROOT).returncode == 0

        self.assertEqual([name for name in sorted(set(SIZES) | SMALL) if not ignored(name)], [])
        self.assertFalse(ignored("SHA256SUMS"))


if __name__ == "__main__":
    unittest.main()
