"""Reading and writing Apple .strings files, and the placeholders in them (shared by sync.py and check.py).

A .strings file is a list of entries, each an optional /* comment */ and "key" = "value"; with C-style escapes
(\\" \\\\ \\n \\t \\uXXXX). Plain Python, nothing to install.
"""
import re

HEADER_END = "*/"


class StringsError(Exception):
    def __init__(self, path, line, message):
        super().__init__(f"{path}:{line}: {message}")
        self.path, self.line, self.message = path, line, message


def parse(text, path="<strings>"):
    """Returns (header, entries, problems): the first comment if it's a file header, and a list of
    dicts {key, value, comment, line}. Problems are syntax errors (the file is malformed) as StringsError."""
    i, n, line = 0, len(text), 1
    entries, problems = [], []
    pending_comment = None
    header = None
    first = True

    def err(msg):
        problems.append(StringsError(path, line, msg))

    def skip_ws():
        nonlocal i, line
        while i < n and text[i] in " \t\r\n\ufeff":
            if text[i] == "\n":
                line += 1
            i += 1

    def read_string():
        nonlocal i, line
        # at the opening quote
        assert text[i] == '"'
        i += 1
        out = []
        while i < n:
            c = text[i]
            if c == '"':
                i += 1
                return "".join(out)
            if c == "\n":
                line += 1
            if c == "\\":
                i += 1
                if i >= n:
                    break
                e = text[i]
                if e == "n": out.append("\n")
                elif e == "t": out.append("\t")
                elif e == "r": out.append("\r")
                elif e == '"': out.append('"')
                elif e == "\\": out.append("\\")
                elif e == "'": out.append("'")
                elif e in "uU":
                    hexs = text[i + 1:i + 5]
                    if not re.fullmatch(r"[0-9a-fA-F]{4}", hexs):
                        err("a \\u escape needs four hex digits")
                    else:
                        out.append(chr(int(hexs, 16)))
                        i += 4
                elif e == "\n":
                    line += 1
                    out.append("\n")
                else:
                    err(f"unknown escape \\{e}")
                    out.append(e)
                i += 1
                continue
            out.append(c)
            i += 1
        err("a string isn't closed with \"")
        return "".join(out)

    while True:
        skip_ws()
        if i >= n:
            break
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            if end < 0:
                err("a comment isn't closed with */")
                break
            body = text[i + 2:end]
            line += body.count("\n")
            i = end + 2
            if first and not entries and header is None and pending_comment is None and "\n" in body.strip("\n"):
                header = body
            else:
                pending_comment = body.strip()
            first = False
            continue
        if text.startswith("//", i):
            end = text.find("\n", i)
            i = n if end < 0 else end
            continue
        first = False
        if text[i] != '"':
            err(f"expected a \"key\", found {text[i]!r}")
            # skip to the next line to carry on
            end = text.find("\n", i)
            i = n if end < 0 else end
            continue
        start_line = line
        key = read_string()
        skip_ws()
        if i < n and text[i] == ";":
            # "key"; is allowed by Apple (value = key) but we want explicit values
            err(f"\"{key}\" has no value (expected = \"…\";)")
            i += 1
            pending_comment = None
            continue
        if i >= n or text[i] != "=":
            err(f"expected = after \"{key}\"")
            end = text.find("\n", i)
            i = n if end < 0 else end
            pending_comment = None
            continue
        i += 1
        skip_ws()
        if i >= n or text[i] != '"':
            err(f"expected a \"value\" after \"{key}\" =")
            end = text.find("\n", i)
            i = n if end < 0 else end
            pending_comment = None
            continue
        value = read_string()
        skip_ws()
        if i >= n or text[i] != ";":
            err(f"expected ; after the value of \"{key}\"")
        else:
            i += 1
        entries.append({"key": key, "value": value, "comment": pending_comment, "line": start_line})
        pending_comment = None
    return header, entries, problems


def escape(s):
    return (s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t").replace("\r", "\\r"))


def write(path, header, entries):
    """entries: list of (comment, key, value)."""
    out = []
    if header:
        out.append("/*" + header + "*/\n")
    for comment, key, value in entries:
        out.append("\n")
        if comment:
            out.append("/* " + comment.replace("*/", "* /") + " */\n")
        out.append(f'"{escape(key)}" = "{escape(value)}";\n')
    with open(path, "w", encoding="utf-8") as f:
        f.write("".join(out))


# A space is a printf flag too, but never in Bikar's strings, and allowing it would read "5% of" as a placeholder.
SPEC = re.compile(r"%(?:(\d+)\$)?[-+#0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfFeEgGcCsSpaA])|%%|%#@(\w+)@")


def kind(conv, length):
    if conv == "@":
        return "object"
    if conv in "dDiuUxXoOc":
        return "integer"
    if conv in "fFeEgGaA":
        return "number"
    if conv in "sS":
        return "cstring"
    return conv


def placeholders(s):
    """{position: kind} for the format specifiers in s, numbering unnumbered ones in order. %% isn't one.
    Returns (dict, problems)."""
    found, problems, nxt = {}, [], 1
    for m in SPEC.finditer(s):
        if m.group(0) == "%%":
            continue
        if m.group(4):  # %#@var@ (stringsdict)
            found.setdefault(f"@{m.group(4)}", "variable")
            continue
        pos = int(m.group(1)) if m.group(1) else nxt
        if not m.group(1):
            nxt += 1
        k = kind(m.group(3), m.group(2))
        if pos in found and found[pos] != k:
            problems.append(f"placeholder {pos} is used as both {found[pos]} and {k}")
        found[pos] = k
    return found, problems
