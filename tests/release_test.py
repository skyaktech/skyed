"""Checks step 7.2: `make release` makes a download that works on another Mac.

It can't open the app here, because this Mac may have a Skyed of its own. The release workflow opens the
download on a Mac that has never had Skyed, see scripts/try-download.sh.
"""
import os
import plistlib
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION = "12.34.56"  # Not one that Info.plist could have already.
# The certificate and the key for Apple are only for real releases, so these tests do without.
UNSIGNED = {name: value for name, value in os.environ.items() if name not in ("SIGN_AS", "NOTARY_KEY")}
WORKFLOW = ROOT / ".github/workflows/release.yml"


def run(*command, **options):
    return subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                          **options)


class DownloadTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory(prefix="skyed-release-")
        cls.addClassCleanup(folder.cleanup)
        cls.zip = ROOT / f"app/.build/Skyed-{VERSION}.zip"
        cls.zip.unlink(missing_ok=True)
        cls.addClassCleanup(cls.zip.unlink, missing_ok=True)
        cls.result = run("make", "release", f"VERSION={VERSION}", env=UNSIGNED)
        # Finder and Homebrew use different tools to unpack it. The app has to survive both.
        cls.apps = []
        for name, command in (("ditto", ["ditto", "-x", "-k"]), ("unzip", ["unzip", "-q"])):
            target = Path(folder.name).resolve() / name
            target.mkdir()
            if cls.zip.exists():
                run(*command, cls.zip, *([target] if name == "ditto" else ["-d", target]), check=True)
            cls.apps.append(target / "Skyed.app")

    def setUp(self):
        self.assertEqual(self.result.returncode, 0, self.result.stdout[-3000:])

    def test_the_zip_has_only_the_app(self):
        for app in self.apps:
            self.assertEqual([path.name for path in app.parent.iterdir()], ["Skyed.app"])
            self.assertEqual([path for path in app.rglob("._*")], [])

    def test_the_app_has_the_version_of_the_release(self):
        for app in self.apps:
            info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
            self.assertEqual(info["CFBundleShortVersionString"], VERSION)
            self.assertEqual(info["CFBundleVersion"], VERSION)

    def test_it_leaves_the_app_of_make_app_alone(self):
        """The README installs that one, so it must not get the version of this test."""
        info = ROOT / "app/.build/Skyed.app/Contents/Info.plist"
        if info.exists():
            self.assertNotEqual(plistlib.loads(info.read_bytes())["CFBundleShortVersionString"], VERSION)

    def test_the_signature_is_valid(self):
        """If it isn't, macOS calls the app damaged, and there is no way to open it anyway."""
        for app in self.apps:
            result = run("codesign", "--verify", "--deep", "--strict", app)
            self.assertEqual(result.returncode, 0, result.stdout)

    def test_the_app_can_be_notarized(self):
        """Apple only accepts programs with the hardened runtime."""
        for name in ("MacOS/Skyed", "Helpers/skyed"):
            details = run("codesign", "--display", "--verbose", self.apps[0] / "Contents" / name).stdout
            self.assertRegex(details, r"flags=\S*\bruntime\b", name)

    def test_it_needs_nothing_that_only_a_developer_has(self):
        for name in ("MacOS/Skyed", "Helpers/skyed"):
            program = self.apps[0] / "Contents" / name
            self.assertEqual(run("lipo", "-archs", program).stdout.strip(), "arm64")
            libraries = re.findall(r"^\t(\S+)", run("otool", "-L", program).stdout, re.M)
            self.assertGreater(len(libraries), 0)
            for library in libraries:
                self.assertRegex(library, r"^(/usr/lib/|/System/Library/)", name)

    def test_the_command_runs(self):
        for app in self.apps:
            self.assertIn("usage: skyed", run(app / "Contents/Helpers/skyed", "--help").stdout)


class VersionTest(unittest.TestCase):
    def test_only_accepts_three_numbers(self):
        for version in ("", "v1.2.3", "1.2", "1.2.3-beta", "1.2.3.4", "1.2.3/x", "1.2.3\n4"):
            with self.subTest(version):
                result = subprocess.run([ROOT / "scripts/make-release.sh", version], capture_output=True,
                                        text=True)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertIn("three numbers", result.stderr)


class SigningTest(unittest.TestCase):
    def test_does_not_sign_without_notarizing(self):
        """macOS blocks that as much as an app without a certificate, but it would look finished."""
        result = subprocess.run([ROOT / "scripts/make-release.sh", VERSION], capture_output=True, text=True,
                                env={**UNSIGNED, "SIGN_AS": "Nobody"})
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("NOTARY_KEY", result.stderr)


class WorkflowTest(unittest.TestCase):
    """Only a real tag can show that it works. These catch changes that would break it quietly."""

    def setUp(self):
        self.workflow = WORKFLOW.read_text()

    def job(self, name):
        return re.search(rf"^  {name}:.*?\n(.*?)(?=^  \w|\Z)", self.workflow.split("\njobs:\n")[1], re.M | re.S)[1]

    def test_runs_for_version_tags_and_for_changes_to_itself(self):
        trigger = re.search(r"^on:\n(.*?)^\S", self.workflow, re.M | re.S)[1]
        self.assertRegex(trigger, r'(?m)^  push:\n    tags: \["v\*"\]$')
        paths = re.findall(r"^      - (\S+)$", trigger.split("  pull_request:\n    paths:\n")[1], re.M)
        self.assertIn(".github/workflows/release.yml", paths)
        for path in paths:
            self.assertTrue((ROOT / path).exists(), path)

    def test_the_draft_waits_until_the_download_opened(self):
        self.assertIn("needs: build\n", self.job("open"))
        self.assertIn("try-download.sh", self.job("open"))
        self.assertIn("needs: open\n", self.job("draft"))
        self.assertRegex(self.job("draft"), r"gh release create .*--draft")

    def test_the_draft_has_the_version_of_the_tag(self):
        """Any other zip has a different name, so the draft fails instead of having the wrong one."""
        self.assertIn('version=${GITHUB_REF_NAME#v}', self.job("build"))
        self.assertIn('"download/Skyed-${GITHUB_REF_NAME#v}.zip"', self.job("draft"))

    def test_only_a_tag_makes_a_draft(self):
        self.assertIn("if: github.ref_type == 'tag'\n", self.job("draft"))
        self.assertEqual(self.workflow.count("contents: write"), 1)
        self.assertIn("contents: write", self.job("draft"))

    def test_the_download_has_to_be_notarized(self):
        self.assertIn("SIGN_AS: Developer ID Application\n", self.job("build"))
        self.assertIn("Notarized Developer ID", (ROOT / "scripts/try-download.sh").read_text())

    def test_actions_are_pinned_to_a_commit(self):
        actions = re.findall(r"uses: (\S+)", self.workflow)
        self.assertGreater(len(actions), 0)
        for action in actions:
            self.assertRegex(action, r"@[0-9a-f]{40}$")


class InstructionsTest(unittest.TestCase):
    def test_they_need_no_detour_through_the_settings(self):
        """Apple checks every release, so nobody should learn to click past a warning."""
        for name in ("README.md", ".github/release-notes.md"):
            text = (ROOT / name).read_text()
            for needed in ("Applications", "click Open"):
                self.assertIn(needed, text, name)
            for obsolete in ("Open Anyway", "System Settings"):
                self.assertNotIn(obsolete, text, name)


if __name__ == "__main__":
    unittest.main()
