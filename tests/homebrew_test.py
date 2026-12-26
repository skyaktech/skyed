"""Checks step 7.3: Skyed can be installed with Homebrew, from Skyak Tech's own tap.

It doesn't run Homebrew here, because this Mac may have a Skyed of its own. CI installs Skyed with it on a Mac
that has never had Skyed, see scripts/try-homebrew.sh.
"""
import hashlib
import plistlib
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORKFLOWS = ROOT / ".github/workflows"
INSTALL = "brew install skyaktech/tap/skyed"


def text(name):
    path = ROOT / name
    return path.read_text() if path.exists() else ""


def make_cask(*arguments):
    return subprocess.run(["bash", ROOT / "scripts/make-cask.sh", *arguments], stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True)


class CaskTest(unittest.TestCase):
    """The cask is the file that tells Homebrew how to install Skyed."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="skyed-cask-")
        self.addCleanup(folder.cleanup)
        self.zip = Path(folder.name) / "some.zip"
        self.zip.write_bytes(b"not really a zip")
        result = make_cask("12.34.56", self.zip)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.cask = result.stdout

    def test_is_valid_ruby(self):
        result = subprocess.run(["/usr/bin/ruby", "-c"], input=self.cask, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_names_the_version_and_its_exact_download(self):
        self.assertIn('version "12.34.56"\n', self.cask)
        self.assertIn(f'sha256 "{hashlib.sha256(self.zip.read_bytes()).hexdigest()}"\n', self.cask)

    def test_downloads_what_make_release_uploads(self):
        url = re.search(r'^  url "(.*)"$', self.cask, re.M)[1].replace("#{version}", "12.34.56")
        self.assertEqual(
            url, "https://github.com/skyaktech/skyed/releases/download/v12.34.56/Skyed-12.34.56.zip")
        self.assertIn("tag=v$version\nzip=app/.build/Skyed-$version.zip\n", text("scripts/draft-release.sh"))

    def test_can_use_another_address_for_a_trial(self):
        cask = make_cask("12.34.56", self.zip, "file:///some.zip").stdout
        self.assertIn('url "file:///some.zip"\n', cask)
        self.assertEqual(re.sub("url .*", "", cask), re.sub("url .*", "", self.cask))

    def test_only_installs_where_skyed_runs(self):
        info = plistlib.loads((ROOT / "app/Info.plist").read_bytes())
        self.assertEqual(info["LSMinimumSystemVersion"], "27.0")
        self.assertIn("depends_on macos: :golden_gate\n", self.cask)  # Homebrew's name for macOS 27.
        self.assertIn("depends_on arch: :arm64\n", self.cask)

    def test_installs_the_app_and_the_command(self):
        self.assertIn('app "Skyed.app"\n', self.cask)
        self.assertIn('binary "#{appdir}/Skyed.app/Contents/Helpers/skyed"\n', self.cask)
        self.assertIn('"$app/Contents/Helpers/skyed"', text("app/build.sh"))

    def test_asks_skyed_to_quit_but_never_forces_it(self):
        """Skyed then asks about unsaved text. A signal would end it without that question."""
        identifier = plistlib.loads((ROOT / "app/Info.plist").read_bytes())["CFBundleIdentifier"]
        self.assertIn(f'uninstall quit: "{identifier}"\n', self.cask)
        self.assertNotIn("signal", self.cask)

    def test_only_deletes_skyeds_own_settings(self):
        self.assertIn('zap trash: "~/Library/Preferences/tech.skyak.skyed.plist"\n', self.cask)

    def test_only_accepts_three_numbers(self):
        for version in ("", "v1.2.3", "1.2", "1.2.3-beta", '1.2.3"', "1.2.3\n4"):
            with self.subTest(version):
                result = make_cask(version, self.zip)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertEqual(result.stdout, "")
                self.assertIn("three numbers", result.stderr)

    def test_needs_the_zip(self):
        result = make_cask("1.2.3", self.zip.with_name("missing.zip"))
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")


class TapTest(unittest.TestCase):
    """Runs scripts/update-tap.sh with a tap on this Mac, and stand-ins for GitHub."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="skyed-tap-")
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name).resolve()
        self.log = self.folder / "log"
        self.log.touch()
        self.environment = {
            "HOME": str(self.folder), "PATH": f"{self.folder}/bin:/usr/bin:/bin", "LOG": str(self.log),
            "TMPDIR": str(self.folder / "tmp"),
            "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com",
            "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com"}
        (self.folder / "tmp").mkdir()
        (self.folder / "bin").mkdir()
        # GitHub has the zips in the folder "published", and the tap.
        (self.folder / "published").mkdir()
        self.stand_in("curl", """echo "curl $*" >>"$LOG"
            while [ $# -gt 1 ]; do [ "$1" != -o ] || out=$2; shift; done
            cp "$HOME/published/$(basename "$1")" "$out" 2>/dev/null || exit 22""")
        self.stand_in("gh", """echo "gh $*" >>"$LOG"
            case "$1 $2" in
              "auth status") [ ! -e "$HOME/logged-out" ];;
              "repo clone") [ "$3" = skyaktech/homebrew-tap ] && git clone -q "$HOME/tap" "$4";;
            esac""")
        self.git("init", "-q", "--bare", "-b", "main", self.folder / "tap")
        self.git("clone", "-q", self.folder / "tap", self.folder / "work")
        (self.folder / "work/README.md").write_text("A tap\n")
        self.git("-C", self.folder / "work", "add", "-A")
        self.git("-C", self.folder / "work", "commit", "-q", "-m", "Test")
        self.git("-C", self.folder / "work", "push", "-q", "origin", "HEAD:main")

    def stand_in(self, name, code):
        path = self.folder / "bin" / name
        path.write_text(f"#!/bin/bash\n{code}\n")
        path.chmod(0o755)

    def git(self, *command):
        return subprocess.run(["git", *command], env=self.environment, check=True, capture_output=True,
                              text=True).stdout

    def publish(self, version):
        path = self.folder / f"published/Skyed-{version}.zip"
        path.write_text(f"Skyed {version}")
        return path

    def update(self, version):
        result = subprocess.run(["bash", ROOT / "scripts/update-tap.sh", version], env=self.environment,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.assertEqual(list((self.folder / "tmp").iterdir()), [], "It leaves files behind.")
        return result

    def tap(self, *command):
        return self.git("-C", self.folder / "tap", *command)

    def commits(self):
        return self.tap("log", "--format=%s", "main").splitlines()

    def assert_refuses(self, reason, version="1.2.3"):
        result = self.update(version)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(reason, result.stdout)
        self.assertEqual(self.commits(), ["Test"])
        self.assertNotIn("workflow run", self.log.read_text())

    def test_puts_a_published_version_in_the_tap_and_has_ci_install_it(self):
        zip = self.publish("1.2.3")
        result = self.update("1.2.3")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.commits(), ["skyed 1.2.3", "Test"])
        self.assertEqual(self.tap("show", "main:Casks/skyed.rb"), make_cask("1.2.3", zip).stdout)
        self.assertEqual(self.tap("show", "main:README.md"), "A tap\n")
        log = self.log.read_text()
        self.assertIn("https://github.com/skyaktech/skyed/releases/download/v1.2.3/Skyed-1.2.3.zip", log)
        self.assertRegex(log, r"gh workflow run try-homebrew\.yml .*--repo skyaktech/skyed .*version=1\.2\.3")

    def test_replaces_the_version_before(self):
        for version in ("1.2.3", "1.2.4"):
            self.publish(version)
            self.assertEqual(self.update(version).returncode, 0)
        self.assertEqual(self.commits(), ["skyed 1.2.4", "skyed 1.2.3", "Test"])
        self.assertIn('version "1.2.4"', self.tap("show", "main:Casks/skyed.rb"))

    def test_can_run_twice(self):
        """For example, because CI couldn't start the first time."""
        self.publish("1.2.3")
        for _ in range(2):
            result = self.update("1.2.3")
            self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.commits(), ["skyed 1.2.3", "Test"])
        self.assertEqual(self.log.read_text().count("workflow run"), 2)

    def test_refuses_a_version_that_nobody_can_download(self):
        """A draft too, because it looks the same from outside."""
        self.assert_refuses("published")

    def test_refuses_the_version_for_trials(self):
        self.publish("0.0.0")
        self.assert_refuses("trying", "0.0.0")

    def test_refuses_what_is_not_a_version(self):
        self.publish("1.2")
        self.assert_refuses("three numbers", "1.2")

    def test_needs_github(self):
        self.publish("1.2.3")
        (self.folder / "logged-out").touch()
        self.assert_refuses("gh auth login")

    def test_says_how_to_make_the_tap(self):
        self.publish("1.2.3")
        self.stand_in("gh", '[ "$1 $2" != "repo clone" ]')
        self.assert_refuses("CONTRIBUTING.md")


class TrialTest(unittest.TestCase):
    """Only a real run can show that it works. These catch changes that would break it quietly."""

    def test_only_runs_in_ci(self):
        result = subprocess.run(["bash", ROOT / "scripts/try-homebrew.sh", "/nowhere"], capture_output=True,
                                text=True, env={"PATH": "/usr/bin:/bin"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("only runs on GitHub Actions", result.stderr)

    def test_ci_tries_drafts_and_the_real_tap(self):
        for name, command in (("try-download.yml", "./scripts/try-homebrew.sh screenshots download/Skyed-*.zip"),
                              ("try-homebrew.yml", './scripts/try-homebrew.sh screenshots "$VERSION"')):
            self.assertRegex((WORKFLOWS / name).read_text() if (WORKFLOWS / name).exists() else "",
                             rf"(?m)^ +- run: {re.escape(command)}$")

    def test_homebrew_checks_the_cask(self):
        self.assertRegex(text(".github/workflows/try-download.yml"),
                         r"make-cask\.sh 1\.2\.3 README\.md >Casks/skyed\.rb\n +- run: brew style Casks/skyed\.rb\n")

    def test_ci_tries_changes_to_the_cask(self):
        paths = re.findall(r"^      - (\S+)$", text(".github/workflows/try-download.yml"), re.M)
        for path in ("scripts/clean-mac.sh", "scripts/make-cask.sh", "scripts/try-homebrew.sh"):
            self.assertIn(path, paths)
            self.assertTrue((ROOT / path).exists(), path)

    def test_actions_are_pinned_to_a_commit(self):
        actions = re.findall(r"uses: (\S+)", text(".github/workflows/try-homebrew.yml"))
        self.assertGreater(len(actions), 0)
        for action in actions:
            self.assertRegex(action, r"@[0-9a-f]{40}$")


class InstructionsTest(unittest.TestCase):
    def test_the_readme_has_the_command_that_ci_runs(self):
        self.assertIn(f"```sh\n{INSTALL}\n```", text("README.md"))
        self.assertIn("grep -m 1 '^brew install ' README.md", text("scripts/try-homebrew.sh"))

    def test_the_release_notes_have_it_too(self):
        self.assertIn(INSTALL, text(".github/release-notes.md"))

    def test_maintainers_know_how_to_update_the_tap(self):
        guide = text("CONTRIBUTING.md")
        self.assertIn("make tap VERSION=1.2.3", guide)
        self.assertIn("gh repo create skyaktech/homebrew-tap --public", guide)
        self.assertRegex(text("Makefile"), r'(?m)^tap:\n\t\./scripts/update-tap\.sh "\$\(VERSION\)"$')


if __name__ == "__main__":
    unittest.main()
