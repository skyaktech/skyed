"""Checks step 7.2: `make download` makes one that works on another Mac, and `make release` a draft with it.

It can't open the app here, because this Mac may have a Skyed of its own. CI opens the download on a Mac that
has never had Skyed, see scripts/try-download.sh.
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
# The certificate is only for real releases, so these tests do without.
UNSIGNED = {name: value for name, value in os.environ.items() if name != "SIGN_AS"}
WORKFLOW = ROOT / ".github/workflows/try-download.yml"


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
        cls.result = run("make", "download", f"VERSION={VERSION}", env=UNSIGNED)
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
                result = subprocess.run([ROOT / "scripts/make-download.sh", version], capture_output=True,
                                        text=True)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertIn("three numbers", result.stderr)


class ReleaseTest(unittest.TestCase):
    """Runs scripts/draft-release.sh in a small repository, with stand-ins for GitHub, Apple and the build."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="skyed-draft-")
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name).resolve()
        self.repository = self.folder / "skyed"
        self.log = self.folder / "log"
        self.log.touch()
        self.environment = {
            "HOME": str(self.folder), "PATH": f"{self.folder}/bin:/usr/bin:/bin", "LOG": str(self.log),
            "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com",
            "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com"}
        self.stand_in(self.folder / "bin/gh",
                      'echo "gh $*" >>"$LOG"; case "$1 $2" in "release view") [ -e "$HOME/exists" ];; '
                      '"auth status") [ ! -e "$HOME/logged-out" ];; esac')
        self.stand_in(self.folder / "bin/xcrun", 'echo "xcrun $*" >>"$LOG"; [ ! -e "$HOME/no-profile" ]')
        self.stand_in(self.repository / "scripts/make-download.sh",
                      'echo "build $1 as $SIGN_AS" >>"$LOG"; [ ! -e "$HOME/broken" ] && '
                      '{ [ ! -e "$HOME/changes" ] || echo new >new.txt; }')
        script = ROOT / "scripts/draft-release.sh"
        (self.repository / "scripts/draft-release.sh").write_text(script.read_text() if script.exists() else "")
        self.git("init", "-q", "-b", "main")
        self.git("init", "-q", "--bare", self.folder / "origin")
        self.git("remote", "add", "origin", self.folder / "origin")
        self.commit()
        self.git("push", "-q", "origin", "main")

    def stand_in(self, path, code):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"#!/bin/bash\n{code}\n")
        path.chmod(0o755)

    def git(self, *command):
        return subprocess.run(["git", *command], cwd=self.repository, env=self.environment, check=True,
                              capture_output=True, text=True).stdout.strip()

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "Test")

    def release(self, version="1.2.3"):
        result = subprocess.run(["bash", "scripts/draft-release.sh", version], cwd=self.repository,
                                env=self.environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        return result, self.log.read_text()

    def assert_refuses(self, reason, version="1.2.3"):
        result, log = self.release(version)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(reason, result.stdout)
        self.assertNotIn("release create", log)

    def test_uploads_a_signed_draft_and_has_ci_try_it(self):
        result, log = self.release()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("build 1.2.3 as Developer ID Application\n", log)
        created = re.search(r"gh release create .*", log)[0]
        for part in ("v1.2.3 app/.build/Skyed-1.2.3.zip", "--draft", f"--target {self.git('rev-parse', 'HEAD')}"):
            self.assertIn(part, created)
        self.assertRegex(log.split(created)[1], r"gh workflow run try-download\.yml .*tag=v1\.2\.3")

    def test_only_releases_what_is_on_main(self):
        self.commit()
        self.assert_refuses("main")

    def test_does_not_release_changes_that_are_not_committed(self):
        (self.repository / "new.txt").write_text("new")
        self.assert_refuses("commit")

    def test_does_not_replace_a_release(self):
        (self.folder / "exists").touch()
        self.assert_refuses("already")

    def test_does_not_use_a_tag_of_another_commit(self):
        """GitHub would keep that tag, and the release would show the wrong source."""
        self.git("push", "-q", "origin", "main:refs/tags/v1.2.3")
        self.assert_refuses("already")

    def test_notices_changes_during_the_build(self):
        (self.folder / "changes").touch()
        self.assert_refuses("during the build")

    def test_needs_github_before_it_builds(self):
        (self.folder / "logged-out").touch()
        self.assert_refuses("gh auth login")
        self.assertNotIn("build", self.log.read_text())

    def test_needs_the_password_for_apple_before_it_builds(self):
        (self.folder / "no-profile").touch()
        self.assert_refuses("CONTRIBUTING.md")
        self.assertNotIn("build", self.log.read_text())

    def test_stops_if_apple_refuses_the_app(self):
        """Runs the real scripts/make-download.sh. Only the build of the app and Apple are stand-ins."""
        self.stand_in(self.repository / "app/build.sh", "mkdir -p .build/download/Skyed.app")
        self.stand_in(self.folder / "bin/xcrun", """echo "xcrun $*" >>"$LOG"
            [ "$2" != submit ] || plutil -create xml1 - | plutil -insert status -string "$ANSWER" -o - - |
              plutil -insert id -string 42 -o - -""")
        script = self.repository / "scripts/make-download.sh"
        script.write_text((ROOT / "scripts/make-download.sh").read_text())
        for answer, status in (("Accepted", 0), ("Invalid", 1), ("In Progress", 1)):
            with self.subTest(answer):
                self.log.write_text("")
                result = subprocess.run([script, "1.2.3"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                        text=True, env={**self.environment, "SIGN_AS": "Test", "ANSWER": answer})
                self.assertEqual(result.returncode, status, result.stdout)
                self.assertEqual("stapler staple" in self.log.read_text(), status == 0)

    def test_uploads_nothing_if_the_download_fails(self):
        (self.folder / "broken").touch()
        self.assert_refuses("")

    def test_a_trial_can_come_from_a_branch(self):
        self.git("checkout", "-q", "-b", "branch")
        self.commit()
        self.assert_refuses("push", "0.0.0")
        self.git("push", "-q", "origin", "branch")
        result, log = self.release("0.0.0")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("release create v0.0.0", log)


class WorkflowTest(unittest.TestCase):
    """Only a real run can show that it works. These catch changes that would break it quietly."""

    def setUp(self):
        self.workflow = WORKFLOW.read_text()

    def test_runs_when_asked_and_for_changes_to_itself(self):
        trigger = re.search(r"^on:\n(.*?)^\S", self.workflow, re.M | re.S)[1]
        self.assertIn("  workflow_dispatch:\n", trigger)
        paths = re.findall(r"^      - (\S+)$", trigger.split("  pull_request:\n    paths:\n")[1], re.M)
        self.assertIn(".github/workflows/try-download.yml", paths)
        for path in paths:
            self.assertTrue((ROOT / path).exists(), path)

    def test_has_no_secrets(self):
        """The certificate stays on the maintainer's Mac."""
        for workflow in (ROOT / ".github/workflows").iterdir():
            self.assertNotIn("secrets.", workflow.read_text(), workflow.name)

    def test_the_download_has_to_be_notarized(self):
        self.assertIn("try-download.sh", self.workflow)
        self.assertIn("Notarized Developer ID", (ROOT / "scripts/try-download.sh").read_text())

    def test_does_not_keep_the_download(self):
        """Everyone can get the files of a run, but only maintainers should get a draft."""
        self.assertRegex(self.workflow, r"path: download\n +if-no-files-found: error\n +retention-days: 1\b")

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
