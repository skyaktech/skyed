"""Checks scripts/mutate.py: which mutations it makes, and when it fails."""
import os
import subprocess
import sys
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
sys.dont_write_bytecode = True
import mutate  # noqa: E402


def changed(source):
    """Every mutation of `source`, as the text that it puts in place of the changed lines."""
    return {mutation.after for mutation in mutate.mutations("A.swift", source)}


class MutationsTest(unittest.TestCase):
    def assert_makes(self, source, *expected):
        self.assertLessEqual(set(expected), changed(source))

    def test_operators_and_values(self):
        self.assert_makes("x = a == b && c", "x = a != b && c", "x = a == b || c")
        self.assert_makes("x = a < 8", "x = a <= 8", "x = a >= 8", "x = a < 9", "x = a < 7")
        self.assert_makes("x = 0x1F + y", "x = 0x20 + y", "x = 0x1F - y")
        self.assert_makes("x = 0o600", "x = 0o601", "x = 0o577")
        self.assert_makes("x = !a", "x = a")
        self.assert_makes("x = true", "x = false")
        self.assert_makes("x = 0..<n", "x = 0...n")
        self.assert_makes('x = "a b"', 'x = ""')

    def test_parts_of_lists(self):
        self.assert_makes("open(a, B | C | D)", "open(a, C | D)", "open(a, B | D)", "open(a, B | C)")
        self.assert_makes("x = [a, b(1, 2)]", "x = [b(1, 2)]", "x = [a]")
        self.assert_makes("case A, B: c", "case B: c", "case A: c")

    def test_conditions(self):
        self.assert_makes("if a, b {", "if true, b {", "if a, true {", "if false, b {")
        self.assert_makes("guard a else { return }", "guard true else { return }")
        self.assert_makes("x = a ? b : c", "x = true ? b : c", "x = false ? b : c")
        self.assertNotIn("if true {", changed("if let a = b {"))

    def test_masks_and_replacements(self):
        self.assert_makes("x = f(a & (b ? c : d))", "x = f(a)", "x = f(a | (b ? c : d))")
        self.assert_makes("return a(b) ?? c", "return c")

    def test_order(self):
        self.assert_makes("let a = b\n  c(d)\n", "c(d) let a = b")
        self.assert_makes("f()\ng(\n  a)\n", "g( a) f()")
        self.assertNotIn("c if a { b", changed("if a {\n  b\n}\nc\n"))

    def test_statements_and_errors(self):
        self.assert_makes("close(a)", "")
        self.assert_makes("try check(f(a))", "", "_ = (f(a))")
        self.assert_makes("f(\n  a,\n  b)\n", "")
        self.assertNotIn("", changed("let a = b"))

    def test_comments_and_text_stay(self):
        self.assertEqual(changed("// a == 1"), set())
        self.assertEqual(changed('x = "a == 1"'), {'x = ""'} | ({""} & changed("x = y")))

    def test_the_same_line_twice_gives_two_different_mutations(self):
        found = [mutation.name for mutation in mutate.mutations("A.swift", "x = !a\nx = !a\n")]
        self.assertEqual(len(found), len(set(found)))


class StopTest(unittest.TestCase):
    def test_stops_processes_in_other_groups(self):
        process = subprocess.Popen(
            [sys.executable, "-c", "import subprocess as s; c = s.Popen(['/bin/sleep', '99'], start_new_session=True);"
             "print(c.pid, flush=True); c.wait()"], stdout=subprocess.PIPE, text=True)
        child = int(process.stdout.readline())
        mutate.stop(process)
        time.sleep(0.2)
        with self.assertRaises(ProcessLookupError):
            os.kill(child, 0)


class VerdictTest(unittest.TestCase):
    names = ["A.swift: a -> b", "A.swift: a -> c"]

    def test_every_mutation_must_be_caught_or_explained(self):
        self.assertEqual(mutate.problems(self.names, [], {}), [])
        self.assertEqual(mutate.problems(self.names, self.names[:1], {self.names[0]: "why"}), [])
        self.assertIn(self.names[0], mutate.problems(self.names, self.names[:1], {})[0])

    def test_an_explanation_must_be_needed(self):
        self.assertIn(self.names[0], mutate.problems(self.names, [], {self.names[0]: "why"})[0])

    def test_every_explained_mutation_exists(self):
        names = {mutation.name for mutation in mutate.all_mutations()}
        self.assertGreater(len(names), 200)
        self.assertEqual(set(mutate.explanations()) - names, set())
        self.assertTrue(all(mutate.explanations().values()))


if __name__ == "__main__":
    unittest.main()
