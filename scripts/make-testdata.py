#!/usr/bin/python3
"""Makes the sample files in testdata/, with the same bytes on every run and every Mac.

Usage: make-testdata.py FOLDER

Nothing here may depend on the time, the locale, the file system or Python's `random` module.
SHA256SUMS lists what was made. It is in Git, so a change to any sample shows up in the diff.
Sizes are decimal, as in Finder: 1 MB is 1,000,000 bytes.
"""
import hashlib
import json
import sys
from pathlib import Path

KB, MB = 1_000, 1_000_000

WORDS = "amber basil cedar delta ember fjord grove haven indigo jasper kernel lumen maple north olive pixel".split()
NAMES = ["Ada", "Björn", "Chloé", "Đorđe", "Elif", "Søren", "Zoë", "Мила"]

# Per language: extension, start of file, blocks to repeat, start and end of the padding line, end of file.
# In a block, @n is its number, @v a varying number, @w a word and @s a name.
LANGUAGES = {
    "json": ("json", "[\n", ["""\
  {
    "id": @n,
    "name": "@s",
    "active": true,
    "score": @v.25,
    "tags": ["@w", "sample"],
    "address": {
      "street": "@v @w street",
      "note": "quote \\" slash \\\\ tab \\t unicode \\u00e9"
    }
  },
""", """\
  {
    "id": @n,
    "name": "@s",
    "active": false,
    "score": -@v,
    "parent": null,
    "points": [
      1,
      @v,
      2.5e-3
    ]
  },
"""], '  "', '"\n', "]\n"),
    "javascript": ("js", '"use strict";\n\n', ["""\
// Adds up the @w items for @s.
function total@n(items, limit = @v) {
  let sum = 0;
  for (const item of items) {
    if (item.price > limit || item.name === "@w") continue;
    sum += item.price * 1.5;
  }
  return `total: ${sum} of ${items.length}`;
}

""", """\
/* Block comment about @w. */
class Store@n {
  #count = @v;
  static kind = '@w';

  async load(url) {
    const response = await fetch(url, { method: "GET" });
    this.#count += 1;
    return response.ok ? response.json() : null;
  }
}

""", """\
const pattern@n = /^@w-(\\d+)$/gi;
const options@n = { name: "@s", size: 0xff, on: true, run: (x) => x ** 2 };

"""], "// ", "\n", ""),
    "typescript": ("ts", "export {};\n\n", ["""\
/** A @w record, first written by @s. */
interface Record@n<T> {
  readonly id: number;
  name?: string;
  values: Array<T | null>;
}

""", """\
enum Level@n { Low = 1, High = @v }

function pick@n<T extends { id: number }>(items: T[], id = @v): T | undefined {
  // Looks for the @w item.
  return items.find((item): boolean => item.id === id);
}

""", """\
type Shape@n = { kind: "@w"; size: number } | { kind: "other" };

class Box@n {
  constructor(private readonly shape: Shape@n, public label: string = `@s ${@v}`) {}

  get size(): number {
    return this.shape.kind === "@w" ? this.shape.size : 0;
  }
}

"""], "// ", "\n", ""),
    "rust": ("rs", "#![allow(dead_code)]\n\n", ["""\
/// A @w user, first written by @s.
#[derive(Debug, Clone, PartialEq)]
pub struct User@n<'a> {
    pub id: u64,
    pub name: &'a str,
    pub scores: Vec<f32>,
}

impl<'a> User@n<'a> {
    pub fn best(&self) -> Option<f32> {
        // Anything under @v doesn't count.
        self.scores.iter().copied().filter(|s| *s > @v.0).reduce(f32::max)
    }
}

""", """\
pub enum Event@n {
    Key(char),
    Move { x: i32, y: i32 },
    Quit,
}

pub fn handle@n(event: Event@n) -> String {
    match event {
        Event@n::Key('\\n') => "@w\\tnew line".to_string(),
        Event@n::Key(c) => format!("key {c}"),
        Event@n::Move { x, y } if x > @v => format!("{}", x - y),
        _ => String::from(r#"raw "@w" text"#),
    }
}

""", """\
/* Block comment about @w. */
pub const LIMIT@n: usize = 0xff + @v;

"""], "// ", "\n", ""),
    "markdown": ("md", "# Sample\n\n", ["""\
## Part @n: @w

Written by **@s** in *@w* style, with `code`, a [link](https://example.com/@n) and ~~old text~~.

- First @w item
- [ ] Open task
  1. Nested item @v

""", """\
### Table @n

| Name | Value |
|---|---:|
| @w | @v |
| @s | 12 |

> A quote about @w.

""", """\
```rust
fn part_@n() -> u32 { @v }
```

---

"""], "Padding: ", "\n", ""),
    "html": ("html", """\
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Sample</title>
  <style>
    body { margin: 0; color: #333; }
  </style>
</head>
<body>
""", ["""\
  <section id="part-@n" class="@w">
    <h2>Part @n &amp; @w</h2>
    <p>Written by <strong>@s</strong>, see <a href="https://example.com/?a=@v&amp;b=2">the @w page</a>.</p>
    <img src="@w.png" alt="" width=@v>
  </section>
""", """\
  <!-- A form about @w. -->
  <form action="/send/@n" method="post">
    <input type="text" name="@w" value='@s' disabled>
    <button style="color: red">Send</button><br>
  </form>
""", """\
  <script>
    const part@n = { word: "@w", value: @v };
    if (part@n.value < 10) { console.log("small"); }
  </script>
"""], "  <!-- ", " -->\n", "</body>\n</html>\n"),
    "toml": ("toml", "", ["""\
[[users]]
id = @n
name = "@s"
active = true # @w account
score = @v.25
tags = ["@w", "sample"]

"""], "# ", "\n", ""),
    "yaml": ("yaml", "users:\n", ["""\
  - id: @n
    name: "@s"
    active: true # @w account
    score: @v.25
    tags: [@w, sample]
"""], "# ", "\n", ""),
    "shell": ("sh", "#!/bin/sh\n", ["""\
# Print the @w entry for @s.
show_@n() {
  if [ "$1" -gt @v ]; then
    printf '%s: %s\\n' "@s" "$1"
  fi
}

"""], "# ", "\n", ""),
    "python": ("py", "", ["""\
# A label for the @w group.
def label_@n(name="@s", score=@v):
    if score > 0:
        return f"{name}: {score}"
    return None

"""], "# ", "\n", ""),
    "css": ("css", "", ["""\
/* @w theme */
.item-@n::before {
  content: "@s";
  color: #369;
  margin: 0 @vpx;
}

"""], "/* ", " */\n", ""),
    "swift": ("swift", "", ["""\
// A @w account.
struct User@n {
    let name = "@s"
    func label(score: Int = @v) -> String {
        return "\\(name): \\(score)"
    }
}

"""], "// ", "\n", ""),
}

ENCODING_TEXT = (
    "Plain text\n"
    "Accents: é à ü ñ ø č ć ž š đ\n"
    "Separate accent: e\u0301\n"
    "Кириллица, Ελληνικά, 日本語, 한국어, العربية, עברית\n"
    "Takes two UTF-16 units: 😀 𝄞 𠮷\n"
)

EMOJI_TEXT = (
    "Plain: \U0001F600 \U0001F680 \U0001F389\n"
    "Emoji style: \u2764\ufe0f, text style: \u2764\ufe0e\n"
    "Skin tone: \U0001F44D\U0001F3FD\n"
    "Joined family: \U0001F468\u200d\U0001F469\u200d\U0001F467\u200d\U0001F466\n"
    "Joined with skin tone: \U0001F469\U0001F3FD\u200d\U0001F4BB\n"
    "Flags: \U0001F1F7\U0001F1F8\U0001F1EF\U0001F1F5\n"
    "Subdivision flag: \U0001F3F4\U000E0067\U000E0062\U000E0073\U000E0063\U000E0074\U000E007F\n"
    "Keycap: 1\ufe0f\u20e3\n"
    "Between letters: a\U0001F600b\U0001F468\u200d\U0001F469\u200d\U0001F467c\n"
)


def block(blocks, number):
    mixed = number * 2654435761 % 2**32  # Spreads the values out; the constant is Knuth's.
    return (blocks[number % len(blocks)]
            .replace("@n", str(number))
            .replace("@v", str(mixed >> 22))
            .replace("@w", WORDS[(mixed >> 8) % len(WORDS)])
            .replace("@s", NAMES[(mixed >> 16) % len(NAMES)]))


def fill(size, start, make_block, pad_start, pad_end, end):
    """Yields whole blocks, then one line of padding, so the file is valid and exactly `size` bytes."""
    start, pad_start, pad_end, end = (text.encode() for text in (start, pad_start, pad_end, end))
    left = size - sum(map(len, (start, pad_start, pad_end, end)))
    yield start
    number = 1
    while len(data := make_block(number).encode()) <= left:
        yield data
        left -= len(data)
        number += 1
    yield pad_start + b"x" * left + pad_end + end


def language_sample(language, size):
    _, start, blocks, pad_start, pad_end, end = LANGUAGES[language]
    return fill(size, start, lambda number: block(blocks, number), pad_start, pad_end, end)


def one_line_json(size):
    def compact(number):
        item = json.loads(block(LANGUAGES["json"][2], number).rstrip(",\n"))
        return json.dumps(item, ensure_ascii=False, separators=(",", ":")) + ","

    return fill(size, "[", compact, '"', '"', "]")


def samples():
    """Yields each file's name and its content, in pieces."""
    for language, (extension, *_) in LANGUAGES.items():
        sizes = [("100kb", 100 * KB), ("1mb", MB), ("2mb", 2 * MB)]
        if language in ("json", "rust"):
            sizes += [("16mb", 16 * MB), ("100mb", 100 * MB)]
        for name, size in sizes:
            yield f"{language}-{name}.{extension}", language_sample(language, size)
    yield "json-one-line-10mb.json", one_line_json(10 * MB)

    endings = {"lf": ["\n"], "crlf": ["\r\n"], "cr": ["\r"], "mixed": ["\n", "\r\n", "\r"],
               "unicode": ["\n", "\v", "\f", "\u0085", "\u2028", "\u2029"]}
    for name, used in endings.items():
        text = "".join(f"Line {i + 1}{used[i % len(used)]}" for i in range(12))
        yield f"line-endings-{name}.txt", [text.encode()]

    yield "utf8.txt", [ENCODING_TEXT.encode()]
    yield "utf8-bom.txt", [b"\xef\xbb\xbf", ENCODING_TEXT.encode()]
    yield "utf16-le.txt", [b"\xff\xfe", ENCODING_TEXT.encode("utf-16-le")]
    yield "utf16-be.txt", [b"\xfe\xff", ENCODING_TEXT.encode("utf-16-be")]
    yield "emoji.txt", [EMOJI_TEXT.encode()]
    yield "empty.txt", []
    yield "binary.bin", [bytes(range(256)) * 16]


def main():
    if len(sys.argv) != 2:
        sys.exit("Usage: make-testdata.py FOLDER")
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    sums = {}
    for name, pieces in samples():
        digest = hashlib.sha256()
        with open(folder / name, "wb") as file:
            for piece in pieces:
                file.write(piece)
                digest.update(piece)
        sums[name] = digest.hexdigest()
    manifest = "".join(f"{sums[name]}  {name}\n" for name in sorted(sums))
    (folder / "SHA256SUMS").write_bytes(manifest.encode())


if __name__ == "__main__":
    main()
