#!/usr/bin/env python3
"""Checks that every localizable string in the Swift sources has a translation.

The source language is English: string literals in SwiftUI views, `LocalizedStringKey(...)` and
`String(localized: ...)` are the keys. Every other language has a `Resources/<lang>.lproj/Localizable.strings`
file. This script lists keys that are missing from such a file and keys that no longer occur in the code.

Usage: scripts/check-localizations.py [--list]
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = sorted((ROOT / "Sources").rglob("*.swift"))

# Call sites whose first string literal is a localization key.
CALLS = re.compile(
    r'(?:\b(?:Text|Button|Label|Section|Menu|CommandMenu|Window|TextField|Toggle|Picker|LocalizedStringKey)\(\s*'
    r'|\.(?:help|alert|navigationTitle|navigationSubtitle)\(\s*'
    r'|\bString\(localized:\s*'
    r'|\bprompt:\s*)"'
)
# Second branch of `cond ? LocalizedStringKey("A") : "B"`: "B" is a key as well.
TERNARY = re.compile(r'\bLocalizedStringKey\("(?:[^"\\]|\\.)*"\)\s*:\s*"')


def read_literal(src: str, i: int) -> tuple[str, int]:
    """Reads the Swift string literal whose opening quote is at src[i - 1]. Returns (key, index after literal).

    Interpolations become placeholders: `%lld` for integer-looking expressions, otherwise `%@`.
    """
    out = []
    while True:
        c = src[i]
        if c == '"':
            return "".join(out), i + 1
        if c != "\\":
            out.append(c)
            i += 1
            continue
        n = src[i + 1]
        if n == "(":
            depth, j = 1, i + 2
            while depth:
                ch = src[j]
                if ch == '"':
                    _, j = read_literal(src, j + 1)
                    continue
                depth += {"(": 1, ")": -1}.get(ch, 0)
                j += 1
            expr = src[i + 2:j - 1].strip()
            out.append("%lld" if re.search(r'(count|^named$|^Int\()', expr) else "%@")
            i = j
        elif n == "u":
            end = src.index("}", i)
            out.append(chr(int(src[i + 3:end], 16)))
            i = end + 1
        else:
            out.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\"}.get(n, n))
            i += 2


def source_keys() -> dict[str, str]:
    keys = {}
    for path in SOURCES:
        src = path.read_text()
        for m in [*CALLS.finditer(src), *TERNARY.finditer(src)]:
            key, _ = read_literal(src, m.end())
            if re.search(r"[A-Za-z]{2}", key):          # skip "1×", "", symbols
                line = src.count("\n", 0, m.start()) + 1
                keys.setdefault(key, f"{path.relative_to(ROOT)}:{line}")
    return keys


def strings_file(path: pathlib.Path) -> dict[str, str]:
    text = path.read_text(encoding="utf-8")
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    pair = re.compile(r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
    unescape = lambda s: re.sub(r'\\(.)', lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), s)
    return {unescape(k): unescape(v) for k, v in pair.findall(text)}


def specifiers(s: str) -> list[str]:
    return sorted(re.findall(r"%(?:\d\$)?(?:lld|@|ld|d|lf|f)", s))


def main() -> int:
    keys = source_keys()
    if "--list" in sys.argv:
        for k, where in keys.items():
            print(f"{where}\t{k!r}")
        return 0
    problems = 0
    for path in sorted(ROOT.glob("Resources/*.lproj/Localizable.strings")):
        lang = path.parent.stem
        if lang == "en":
            continue
        table = strings_file(path)
        for k, where in keys.items():
            if k not in table:
                print(f"{lang}: missing translation for {k!r} ({where})")
                problems += 1
            elif specifiers(k) != specifiers(table[k].replace("%1$", "%").replace("%2$", "%")):
                print(f"{lang}: placeholders differ for {k!r}")
                problems += 1
        for k in table:
            if k not in keys and re.search(r"[A-Za-z]{2}", k):     # "0.75×" etc. are not scanned
                print(f"{lang}: unused key {k!r}")
                problems += 1
        print(f"{lang}: {len(table)} translations, {len(keys)} keys in the code")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
