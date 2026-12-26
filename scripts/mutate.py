#!/usr/bin/python3
"""Breaks the loading and saving code on purpose, one small change at a time, to see if a test notices.

Usage: mutate.py [--jobs N] [REGEX]. With REGEX, only the mutations whose name it matches.

Fails if no test notices a change and core/Tests/explained-mutations.txt doesn't say why that is fine,
or if an explanation there isn't needed any more.
"""
import argparse
import os
import queue
import re
import resource
import shutil
import signal
import subprocess
import sys
import tempfile
from collections import Counter, namedtuple
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

CORE = Path(__file__).resolve().parent.parent / "core"
FILES = "Sources/SkyedCore/Files"
EXPLAINED = CORE / "Tests" / "explained-mutations.txt"
TESTS = ["SavingTests.swift", "TextFileTests.swift", "Random.swift"]
SLOW = "testKilledMidSave|testFullDisk"  # Only for what the other tests don't notice.
TOO_LONG = "taking too long"
# Loading and saving need nothing else from `core`, so it builds in seconds.
PACKAGE = """// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "core", platforms: [.macOS("27.0")], targets: [
  .target(name: "SkyedCore"),
  .executableTarget(name: "SaveFixture", dependencies: ["SkyedCore"]),
  .testTarget(name: "SkyedCoreTests", dependencies: ["SkyedCore", "SaveFixture"]),
])
"""

# `before` and `after` are the changed lines; `text` is the whole changed file.
Mutation = namedtuple("Mutation", "name file text before after")

SWAPS = {
    r" == ": [" != "], r" != ": [" == "], r" < ": [" <= ", " >= "], r" > ": [" >= ", " <= "],
    r" <= ": [" < ", " > "], r" >= ": [" > ", " < "], r" && ": [" || "], r" \|\| ": [" && "],
    r" \+ ": [" - "], r" - ": [" + "], r" \* ": [" / "], r" / ": [" * "], r" % ": [" / "],
    r" << ": [" >> "], r" & ": [" | "], r" \+= ": [" -= "], r"\.\.\.": ["..<"], r"\.\.<": ["..."],
    r"(?<![\w)\]])!(?=[\w(\[])": [""], r"\btrue\b": ["false"], r"\bfalse\b": ["true"],
    r"\bmin\(": ["max("], r"\bmax\(": ["min("], r"\bprefix\(": ["suffix("],
    r"\ballSatisfy\b": ["contains"], r"\bcontains\b(?= ?[({])": ["allSatisfy"],
    r"\blittleEndian\b": ["bigEndian"], r"\bbigEndian\b": ["littleEndian"],
    r'"\x01+"': ['""'], r'""': ['"x"'], r"\btry check(?=\()": ["_ = "],
}
NUMBER = re.compile(r"(?<![\w$])(?<!\d\.)(0x[0-9A-Fa-f_]+|0o[0-7]+|\d[\d_]*)(?!\w|\.\d)")
DECLARATION = re.compile(r"(let|var)\b")
NO_ORDER = re.compile(r"(_|case|default|public|private|fileprivate|static|func|init|extension)\b")
NOT_ALONE = re.compile(
    r"(let|var|guard|return|throw|case|default|switch|func|init|import|extension|struct|enum|private"
    r"|fileprivate|public|static|mutating|else|do|catch|@)\b|[^\w_]")


def mask(source):
    """The same text, at the same positions, without what is in comments and strings."""
    def hide(match):
        text = match.group()
        if text[0] == '"':
            return '"' + "\x01" * (len(text) - 2) + '"'
        return re.sub(r"[^\n]", " ", text)
    return re.sub(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', hide, source, flags=re.S)


def end_of(code, start, stops):
    """Where one of `stops` first comes outside brackets, or the bracket around `start` closes."""
    depth = 0
    for at in range(start, len(code)):
        if depth == 0 and any(code.startswith(stop, at) for stop in stops):
            return at
        depth += (code[at] in "([{") - (code[at] in ")]}")
        if depth < 0:
            return at
    return len(code)


def start_of(code, end):
    """Where the expression that ends here starts."""
    start, depth = end, 0
    while start and not (depth == 0 and re.search(r"(= |return |, |: |\n *)$", code[max(0, start - 40):start])):
        depth += (code[start - 1] in ")]}") - (code[start - 1] in "([{")
        if depth < 0:
            break
        start -= 1
    return start


def items(code, start, stops):
    """The start and end of each item in a list with commas."""
    found = []
    while True:
        end = end_of(code, start, [", ", ",\n", *stops])
        if code[start:end].strip():  # Nothing comes after a comma at the end of a list.
            found.append((start, end))
        if end >= len(code) or code[end] != ",":
            return found
        start = end + 1 + len(code[end + 1:]) - len(code[end + 1:].lstrip())


def without_each(found):
    """Leaves out one item at a time, with the comma or `|` next to it."""
    for index, (start, end) in enumerate(found):
        if len(found) > 1:
            yield (start, found[1][0], "") if index == 0 else (found[index - 1][1], end, "")


def edits(code):
    for pattern, replacements in SWAPS.items():
        for match in re.finditer(pattern, code):
            for new in replacements:
                yield match.start(), match.end(), new

    for match in NUMBER.finditer(code):
        digits = match.group().replace("_", "")
        value = int(digits, 0)
        for new in (value + 1, value - 1):
            form = "0x%X" if digits.startswith("0x") else "0o%o" if digits.startswith("0o") else "%d"
            yield match.start(), match.end(), form % new

    # Conditions are always true or always false.
    for match in re.finditer(r"\b(?:if|guard|while|where) +", code):
        for start, end in items(code, match.end(), [" else ", " {", ":", "\n"]):
            if not re.match(r"(let|var|case)\b", code[start:end]):
                yield start, end, "true"
                yield start, end, "false"
    for match in re.finditer(r"\s\? ", code):
        yield start_of(code, match.start()), match.start(), "true"
        yield start_of(code, match.start()), match.start(), "false"

    # Parts of a list are missing.
    for match in re.finditer(r"\[(?=[^\]])", code):
        yield from without_each(items(code, match.end(), ["]"]))
    for match in re.finditer(r"\bcase (?=[^\n]*:)", code):
        yield from without_each(items(code, match.end(), [":"]))
    for match in re.finditer(r"\w+(?: \| \w+)+", code):
        yield from without_each([(match.start() + part.start(), match.start() + part.end())
                                 for part in re.finditer(r"\w+", match.group())])

    # A mask or the value before `??` is missing.
    for match in re.finditer(r"(?<=\w) & (\([^()]*\)|\w+)", code):
        yield match.start(), match.end(), ""
    for match in re.finditer(r" \?\? ", code):
        yield start_of(code, match.start()), match.end(), ""

    # Whole statements are missing, or come after the next one.
    before = None
    for match in re.finditer(r"^ *(?=[\w])", code, re.M):
        start, end = match.end(), end_of(code, match.end(), ["\n"])
        if before and start < before[1]:
            before = None  # This one is inside the one before it.
        if code[end:].lstrip().startswith((".", "?", "else")):
            continue
        if not NOT_ALONE.match(code, start):
            yield start, end, ""
        if NO_ORDER.match(code, start) or code[:end].endswith(","):
            before = None
            continue
        if (before and not code[before[1]:start].strip() and code[before[1]:start].count("\n") == 1
                and not (DECLARATION.match(code, before[0]) and DECLARATION.match(code, start))):
            yield before[0], end, (before, (start, end))
        before = (start, end)


def mutations(file, source):
    code, found, seen = mask(source), [], Counter()
    for start, end, new in sorted(set(edits(code)), key=str):
        if isinstance(new, tuple):  # Two statements to swap.
            (first, first_end), (second, second_end) = new
            new = source[second:second_end] + source[first_end:second] + source[first:first_end]
        first = source.rfind("\n", 0, start) + 1
        last = source.find("\n", end)
        last = len(source) if last == -1 else last
        before = " ".join(source[first:last].split())
        after = " ".join((source[first:start] + new + source[end:last]).split())
        if before == after:
            continue
        name = f"{file}: {before} → {after or 'nothing'}"
        seen[name] += 1
        if seen[name] > 1:
            name += f" ({seen[name]})"
        found.append(Mutation(name, file, source[:start] + new + source[end:], before, after))
    return found


def all_mutations():
    return [mutation for path in sorted((CORE / FILES).glob("*.swift"))
            for mutation in mutations(path.name, path.read_text())]


def explanations():
    """Name -> why it's fine. In the file, the reason is in # lines above one or more names."""
    found, reason, names = {}, "", True
    for line in EXPLAINED.read_text().splitlines() if EXPLAINED.exists() else []:
        if line.startswith("#"):
            reason = line[1:].strip() if names else f"{reason} {line[1:].strip()}"
        elif line.strip():
            found[line.strip()] = reason
        names = not line.startswith("#")
    return found


def problems(names, survived, explained):
    return ([f"No test notices: {name}" for name in names if name in survived and name not in explained]
            + [f"Explained, but not needed: {name}" for name in names
               if name in explained and name not in survived])


def stop(process):
    """Also stops what it started. The tests aren't in its process group."""
    children = {}
    for line in subprocess.check_output(["/bin/ps", "-Ao", "pid=,ppid="], text=True).splitlines():
        pid, parent = map(int, line.split())
        children.setdefault(parent, []).append(pid)
    found = [process.pid]
    for pid in found:
        found += children.get(pid, [])
    # SIGKILL would be too much for `hdiutil`: after that, macOS can't make disk images any more.
    for sign, seconds in ((signal.SIGTERM, 10), (signal.SIGKILL, None)):
        for pid in found:
            try:
                os.kill(pid, sign)
            except ProcessLookupError:
                pass
        try:
            process.communicate(timeout=seconds)
            break
        except subprocess.TimeoutExpired:
            pass


class Worker:
    """A copy of the loading and saving code and its tests."""

    def __init__(self, folder):
        self.core, self.temporary = folder / "core", folder / "tmp"
        self.temporary.mkdir(parents=True)
        (folder / "testdata").symlink_to(CORE.parent / "testdata")
        shutil.copytree(CORE / FILES, self.core / FILES)
        shutil.copytree(CORE / "Sources/SaveFixture", self.core / "Sources/SaveFixture")
        tests = self.core / "Tests/SkyedCoreTests"
        tests.mkdir(parents=True)
        for name in TESTS:
            # A test that crashes leaves its files, so they go where `clean` finds them.
            source = (CORE / "Tests/SkyedCoreTests" / name).read_text()
            (tests / name).write_text(source.replace(
                "FileManager.default.temporaryDirectory", f'URL(filePath: "{self.temporary}")'))
        (self.core / "Package.swift").write_text(PACKAGE)

    def swift(self, *arguments):
        """Runs `swift` and gives back whether it worked, and its output."""
        def limit():  # A broken loop could fill the disk. Builds need larger files.
            if arguments[0] == "test":
                resource.setrlimit(resource.RLIMIT_FSIZE, (1 << 28, 1 << 28))
        process = subprocess.Popen(
            ["swift", *arguments, "--package-path", str(self.core)], stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, errors="replace", preexec_fn=limit)
        try:
            output, _ = process.communicate(timeout=90)
        except subprocess.TimeoutExpired:
            stop(process)
            return False, TOO_LONG
        return process.returncode == 0, output

    def test(self):
        """What noticed: the names of tests, or why there are none. Empty if nothing did."""
        try:
            for choice in ("--skip", "--filter"):
                worked, output = self.swift("test", "--skip-build", choice, SLOW)
                if not worked:
                    failed = re.findall(r"Test Case '-\[\w+\.\w+ (\w+)\]' failed", output)
                    started = re.findall(r"Test Case '-\[\w+\.\w+ (\w+)\]' started", output)
                    return ", ".join(failed) or (
                        output if output == TOO_LONG else f"a crash in {(started or [output[-300:]])[-1]}")
            return ""
        finally:
            self.clean()

    def clean(self):
        """A test that crashed leaves its files, which can be locked, and its disk."""
        for disk in self.temporary.glob("*/disk"):
            if os.path.ismount(disk):
                subprocess.run(["/usr/bin/hdiutil", "detach", "-quiet", "-force", str(disk)])
        for tool in (["/usr/bin/chflags", "-R", "nouchg,nouappnd"], ["/bin/chmod", "-RN"], ["/bin/chmod", "-R", "u+rwX"]):
            subprocess.run([*tool, str(self.temporary)], stderr=subprocess.DEVNULL)
        shutil.rmtree(self.temporary, ignore_errors=True)
        self.temporary.mkdir(exist_ok=True)

    def check_unchanged(self):
        """Without a mutation every test passes, so a failure later means that it was noticed."""
        worked, output = self.swift("build", "--build-tests")
        noticed = self.test() if worked else output
        if noticed:
            raise SystemExit(f"The tests fail without any mutation: {noticed}")

    def run(self, mutation):
        path = self.core / FILES / mutation.file
        original = path.read_text()
        path.write_text(mutation.text)
        try:
            built, output = self.swift("build", "--build-tests")
            if output == TOO_LONG:
                raise SystemExit(f"Building took too long: {mutation.name}")
            noticed = self.test() if built else None
        finally:
            path.write_text(original)
        # These can also fail because of the Mac, so they only count if they pass without the mutation.
        if noticed == TOO_LONG or re.fullmatch(f"(({SLOW})(, )?)+", noticed or ""):
            self.check_unchanged()
        return noticed


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2))
    parser.add_argument("regex", nargs="?", default="")
    options = parser.parse_args()
    chosen = [mutation for mutation in all_mutations() if re.search(options.regex, mutation.name)]

    results, idle = {}, queue.Queue()
    with tempfile.TemporaryDirectory(prefix="mutate-") as folder, ThreadPoolExecutor(options.jobs) as pool:
        workers = [Worker(Path(folder) / str(index)) for index in range(options.jobs)]
        list(pool.map(Worker.check_unchanged, workers))
        for worker in workers:
            idle.put(worker)

        def run(mutation):
            worker = idle.get()
            try:
                noticed = worker.run(mutation)
            finally:
                idle.put(worker)
            results[mutation.name] = noticed
            verdict = ("doesn't compile" if noticed is None else f"caught by {noticed}" if noticed
                       else "NOT CAUGHT")
            print(f"{mutation.name}\n    {verdict}", flush=True)

        try:
            list(pool.map(run, chosen))
        except BaseException:
            pool.shutdown(cancel_futures=True)
            raise

    survived = [name for name, noticed in results.items() if noticed == ""]
    broken = sum(noticed is None for noticed in results.values())
    explained = explanations()
    found = problems(results, survived, explained)
    print(f"\n{len(results)} mutations: {broken} don't compile, "
          f"{len(results) - broken - len(survived)} caught, {len(survived)} not caught, "
          f"{sum(name in explained for name in survived)} of those explained")
    print("\n".join(found), file=sys.stderr)
    sys.exit(bool(found))


if __name__ == "__main__":
    main()
