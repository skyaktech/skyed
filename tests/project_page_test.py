"""Checks step 7.1: the README is enough to build Skyed, and the app has its icon and licenses.

Runs the README's own commands in a fresh clone, with only the tools that come with macOS and Xcode.
"""
import json
import os
import plistlib
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GITHUB = "https://github.com/skyaktech/skyed.git"
LICENSES = "THIRD-PARTY-LICENSES.txt"


def text(name):
    path = ROOT / name
    return path.read_text() if path.exists() else ""


def section(heading):
    """The part of the README below this heading, up to the next one of the same level."""
    found = re.search(rf"^## {heading}\n(.*?)(?=^## |\Z)", text("README.md"), re.M | re.S)
    return found[1] if found else ""


def commands(heading):
    return re.findall(r"^```sh\n(.*?)^```$", section(heading), re.M | re.S)


def without_line_ends(text):
    return "\n".join(line.rstrip() for line in text.strip().splitlines())


class BuildFromReadmeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory(prefix="skyed-readme-")
        cls.addClassCleanup(folder.cleanup)
        cls.folder = Path(folder.name).resolve()

        # What a clone would have if this were merged. Files that Git ignores are left out.
        origin = cls.folder / "origin"
        listed = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                                cwd=ROOT, check=True, capture_output=True, text=True).stdout
        for name in filter(None, listed.split("\0")):
            if (ROOT / name).is_file():
                (origin / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / name, origin / name)
        for command in (["init", "-q", "-b", "main"], ["add", "-A"],
                        ["-c", "user.name=Test", "-c", "user.email=test@example.com",
                         "-c", "commit.gpgsign=false", "commit", "-q", "-m", "Test"]):
            subprocess.run(["git", *command], cwd=origin, check=True)

        # Git gets the files above instead of the ones on GitHub. Nothing from Homebrew is in the PATH.
        cls.environment = {
            "HOME": os.environ["HOME"], "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": f"url.{origin}.insteadOf",
            "GIT_CONFIG_VALUE_0": GITHUB}
        blocks = commands("Build it")
        cls.build = blocks[0] if blocks else "echo 'The README has no commands to build it.'; exit 1"
        cls.install = blocks[1] if len(blocks) > 1 else ""
        cls.result = cls.run_commands(cls.build, cls.folder)
        cls.app = cls.folder / "skyed/app/.build/Skyed.app"

    @classmethod
    def run_commands(cls, commands, folder):
        return subprocess.run(["/bin/zsh", "-f", "-e", "-c", commands], cwd=folder, env=cls.environment,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def setUp(self):
        self.assertEqual(self.result.returncode, 0, self.result.stdout[-3000:])

    def test_the_commands_build_the_app(self):
        self.assertIn(f"git clone {GITHUB}", self.build)
        self.assertTrue((self.app / "Contents/MacOS/Skyed").is_file())
        subprocess.run(["codesign", "--verify", "--strict", self.app], check=True)

    def test_the_commands_install_the_app_and_the_command(self):
        folders = {"/Applications": self.folder / "Applications", "/usr/local/bin": self.folder / "bin"}
        folders["/Applications"].mkdir()  # Every Mac has this one, but not the other.
        for line in self.install.splitlines():  # Only root can write there, and on some Macs it's missing.
            self.assertEqual(line.startswith("sudo "), "/usr/local/bin" in line, line)
        install = self.install.replace("sudo ", "")
        for real, test in folders.items():
            self.assertIn(real, install)
            install = install.replace(real, str(test))
        result = self.run_commands(install, self.folder / "skyed")
        self.assertEqual(result.returncode, 0, result.stdout)
        command = folders["/usr/local/bin"] / "skyed"
        self.assertEqual(command.resolve(), folders["/Applications"] / "Skyed.app/Contents/Helpers/skyed")
        self.assertIn("usage: skyed", subprocess.run([command, "--help"], check=True, capture_output=True,
                                                     text=True).stdout)

    def test_the_app_has_its_icon(self):
        info = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())
        resources = self.app / "Contents/Resources"
        self.assertTrue((resources / f"{info.get('CFBundleIconFile')}.icns").is_file())
        assets = subprocess.run(["xcrun", "assetutil", "--info", resources / "Assets.car"],
                                check=True, capture_output=True, text=True).stdout
        self.assertIn(info.get("CFBundleIconName"), [asset.get("Name") for asset in json.loads(assets)])

    def test_the_app_has_the_licenses(self):
        for name in ("LICENSE", LICENSES):
            self.assertEqual((self.app / "Contents/Resources" / name).read_text(), text(name))

    def test_every_dependency_has_its_license(self):
        """With its exact version and text, so an update of a dependency can't be forgotten."""
        licenses = without_line_ends(text(LICENSES))
        checkouts = self.folder / "skyed/app/.build/checkouts"
        pins = json.loads(text("app/Package.resolved"))["pins"]
        self.assertGreater(len(pins), 0)
        for pin in pins:
            with self.subTest(pin["identity"]):
                self.assertIn(f"{pin['identity']} {pin['state']['version']}\n", licenses)
                original = (checkouts / pin["location"].split("/")[-1] / "LICENSE").read_text()
                self.assertIn(without_line_ends(original), licenses)
        # Tree-sitter includes a few files of ICU. The rest of ICU's notice is about parts it leaves out.
        icu = (checkouts / "tree-sitter/lib/src/unicode/LICENSE").read_text()
        self.assertIn(without_line_ends(icu.split("2. Chinese/Japanese")[0]), licenses)


class ProjectPageTest(unittest.TestCase):
    def test_the_readme_says_what_a_new_mac_needs(self):
        """The other tests can't notice if this is missing, because this Mac has it all."""
        before = section("Build it").split("```sh")[0]
        for need in ("Apple silicon", "macOS 27", "Xcode 27", "accept its license", "xcode-select -s"):
            self.assertIn(need, before)

    def test_every_limit_is_met(self):
        def number(cell):
            """In ms, MB or %."""
            value, unit = re.fullmatch(r"([\d.]+) ?(ms|s|MB|%)", cell).groups()
            return float(value) * (1000 if unit == "s" else 1)

        def rows(markdown):
            cells = [[cell.strip() for cell in line.strip("|").split("|")]
                     for line in markdown.splitlines() if line.startswith("|")]
            return {row[0]: row[1:] for row in cells if len(row) == 3}

        plan = text("PLAN.md").split("## Speed and memory targets")[1].split("\n**Measured")[0]
        limits = {name: cells[1] for name, cells in rows(plan).items() if cells[1][0].isdigit()}
        self.assertEqual(len(limits), 8)
        measured = rows(section("How fast it is"))
        for name, limit in limits.items():
            with self.subTest(name):
                self.assertIn(name, measured)
                self.assertRegex(measured[name][0], r"^[\d.]+( ms| s| MB|%)$")
                self.assertEqual(measured[name][1], limit)
                self.assertLessEqual(number(measured[name][0]), number(limit))

    def test_the_readme_leads_to_the_other_pages(self):
        for name in ("CONTRIBUTING.md", "LICENSE", LICENSES, "docs/icon.png"):
            self.assertIn(name, text("README.md"))

    def test_links_and_make_targets_exist(self):
        targets = re.findall(r"^([\w-]+):", text("Makefile"), re.M)
        for page in ("README.md", "CONTRIBUTING.md"):
            self.assertTrue(text(page), page)
            for link in re.findall(r"\]\(([^)#]+)|src=\"([^\"]+)", text(page)):
                link = "".join(link)
                if not link.startswith("https://"):
                    self.assertTrue((ROOT / link).exists(), f"{page} links to {link}")
            for target in re.findall(r"^make ([\w-]+)|`make ([\w-]+)", text(page), re.M):
                self.assertIn("".join(target), targets, page)


if __name__ == "__main__":
    unittest.main()
