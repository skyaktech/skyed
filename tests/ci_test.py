"""Checks that CI, which splits `make check` into jobs, still runs all of it."""
import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORKFLOW = (ROOT / ".github/workflows/ci.yml").read_text()


def commands(targets):
    """What `make` would run for these targets."""
    result = subprocess.run(["make", "--dry-run", *targets], cwd=ROOT, check=True, capture_output=True, text=True)
    return set(result.stdout.splitlines())


class CITest(unittest.TestCase):
    def test_the_jobs_run_all_of_make_check(self):
        jobs = [targets.split() for targets in re.findall(r"^ +- targets: (.+)$", WORKFLOW, re.M)]
        self.assertEqual(len(jobs), 4)
        self.assertEqual(set().union(*map(commands, jobs)), commands(["check"]))

    def test_the_last_job_needs_the_others_to_pass(self):
        """The rule that protects `main` only knows this one, and takes a job that was skipped for one that passed."""
        last = WORKFLOW.split("\n  check:")[1]
        self.assertIn("\n    needs: part\n", last)
        self.assertIn("\n    if: always()\n", last)
        self.assertIn('[ "${{ needs.part.result }}" = success ]', last)


if __name__ == "__main__":
    unittest.main()
