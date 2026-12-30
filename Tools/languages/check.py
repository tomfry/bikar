#!/usr/bin/env python3
"""Checks Bikar's language files (Bikar/Resources/Languages, its README.md) against the English.

    python3 Tools/languages/check.py            every language
    python3 Tools/languages/check.py ja de      just these

Errors (the exit status is 1 if there are any): a file that's malformed, a key twice, a key English has that the
language lacks or one it has that English doesn't, an empty translation, placeholders (%@, %lld, %1$@) that don't
match the English, or spaces at the start or end that the English has and the translation hasn't (or the other way). Warnings: translations still the same as the English (untranslated). BikarCoreTests'
LanguageFilesTests runs the same checks.
"""
import os
import plistlib
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from strings_file import parse, placeholders  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
LANGS = os.path.join(ROOT, "Bikar", "Resources", "Languages")
TABLES = ["Localizable.strings", "InfoPlist.strings"]


def is_letterless(s):
    return not any(c.isalpha() for c in s)


def load_strings(path):
    with open(path, "rb") as f:
        raw = f.read()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        return None, [f"{path}: isn't UTF-8"]
    header, entries, problems = parse(text, path)
    errors = [str(p) for p in problems]
    seen = {}
    for e in entries:
        if e["key"] in seen:
            errors.append(f"{path}:{e['line']}: \"{e['key']}\" is here twice (also line {seen[e['key']]})")
        seen[e["key"]] = e["line"]
    return {e["key"]: e for e in entries}, errors


def load_stringsdict(path):
    try:
        with open(path, "rb") as f:
            d = plistlib.load(f)
    except Exception as ex:  # noqa: BLE001
        return None, [f"{path}: malformed ({ex})"]
    if not isinstance(d, dict):
        return None, [f"{path}: should be a dictionary of keys"]
    errors = []
    for key, entry in d.items():
        if not isinstance(entry, dict) or "NSStringLocalizedFormatKey" not in entry:
            errors.append(f"{path}: \"{key}\" needs an NSStringLocalizedFormatKey")
            continue
        for var, rule in entry.items():
            if var == "NSStringLocalizedFormatKey":
                continue
            if not isinstance(rule, dict) or "other" not in rule:
                errors.append(f"{path}: \"{key}\" → {var} needs an \"other\" form")
                continue
            for form, text in rule.items():
                if form in ("NSStringFormatSpecTypeKey", "NSStringFormatValueTypeKey"):
                    continue
                if form not in ("zero", "one", "two", "few", "many", "other"):
                    errors.append(f"{path}: \"{key}\" → {var} has a form \"{form}\" (zero, one, two, few, many, other)")
                elif not isinstance(text, str) or not text.strip():
                    errors.append(f"{path}: \"{key}\" → {var} → {form} is empty")
    return d, errors


def edges(s):
    """The whitespace a string starts and ends with: a translation keeps the English's, since it's joined to text
    beside it ("%@ · %@ kg · " is followed by the W/kg)."""
    lead = s[:len(s) - len(s.lstrip())]
    trail = s[len(s.rstrip()):] if s.strip() else ""
    return lead, trail


def compare_placeholders(where, english, translated):
    e, _ = placeholders(english)
    t, problems = placeholders(translated)
    errs = [f"{where}: {p}" for p in problems]
    if e != t:
        def show(d):
            return ", ".join(f"{k}:{v}" for k, v in sorted(d.items(), key=lambda kv: str(kv[0]))) or "none"
        errs.append(f"{where}: placeholders don't match the English (English {show(e)}; here {show(t)})")
    return errs


def check(codes=None):
    errors, warnings, summary = [], [], []
    en_dir = os.path.join(LANGS, "en.lproj")
    english = {}
    for table in TABLES:
        p = os.path.join(en_dir, table)
        if not os.path.exists(p):
            errors.append(f"{p}: missing")
            continue
        d, errs = load_strings(p)
        errors += errs
        english[table] = d or {}
        for k, e in (d or {}).items():
            if not e["value"].strip():
                errors.append(f"{p}:{e['line']}: \"{k}\" is empty")
    en_plural, errs = load_stringsdict(os.path.join(en_dir, "Localizable.stringsdict"))
    errors += errs
    en_plural = en_plural or {}

    folders = sorted(f[:-6] for f in os.listdir(LANGS) if f.endswith(".lproj"))
    for code in folders:
        if code == "en" or (codes and code not in codes):
            continue
        d_dir = os.path.join(LANGS, code + ".lproj")
        same = total = 0
        for table in TABLES:
            p = os.path.join(d_dir, table)
            if not os.path.exists(p):
                errors.append(f"{p}: missing")
                continue
            d, errs = load_strings(p)
            errors += errs
            if d is None:
                continue
            en = english.get(table, {})
            for k in en:
                if k not in d:
                    errors.append(f"{p}: lacks \"{k}\"")
            for k, e in d.items():
                where = f"{p}:{e['line']}: \"{k}\""
                if k not in en:
                    errors.append(f"{where} isn't in English (a key that's gone, or a typo in the key)")
                    continue
                if not e["value"].strip():
                    errors.append(f"{where} is empty")
                    continue
                errors += compare_placeholders(where, en[k]["value"], e["value"])
                if edges(e["value"]) != edges(en[k]["value"]):
                    errors.append(f"{where}: keep the English's spaces at the start and end "
                                  f"(English {edges(en[k]['value'])!r}, here {edges(e['value'])!r}): they join it to the text beside it")
                total += 1
                if e["value"] == en[k]["value"] and not is_letterless(e["value"]):
                    same += 1
        p = os.path.join(d_dir, "Localizable.stringsdict")
        if os.path.exists(p):
            d, errs = load_stringsdict(p)
            errors += errs
            for k in en_plural:
                if d is not None and k not in d:
                    errors.append(f"{p}: lacks \"{k}\"")
            for k, entry in (d or {}).items():
                if k not in en_plural:
                    errors.append(f"{p}: \"{k}\" isn't in English")
                    continue
                if not isinstance(entry, dict):
                    continue
                en_entry = en_plural[k]
                for var, rule in entry.items():
                    if var == "NSStringLocalizedFormatKey" or not isinstance(rule, dict):
                        continue
                    en_other = en_entry.get(var, {}).get("other", "") if isinstance(en_entry.get(var), dict) else ""
                    e_ph, _ = placeholders(en_other)
                    for form, text in rule.items():
                        if form in ("NSStringFormatSpecTypeKey", "NSStringFormatValueTypeKey") or not isinstance(text, str):
                            continue
                        t_ph, _ = placeholders(text)
                        extra = {pos: kd for pos, kd in t_ph.items() if e_ph.get(pos) != kd}
                        if extra:
                            errors.append(f"{p}: \"{k}\" → {var} → {form}: placeholders the English doesn't have ({extra})")
        elif en_plural:
            errors.append(f"{p}: missing")
        if total:
            summary.append((code, same, total))
            if same:
                warnings.append(f"{code}: {same} of {total} strings are still the same as the English (untranslated)")
    for code in (codes or []):
        if code not in folders:
            errors.append(f"no folder {code}.lproj")
    return errors, warnings, summary


def main():
    codes = sys.argv[1:] or None
    errors, warnings, _ = check(codes)
    for w in warnings:
        print("warning:", w)
    for e in errors:
        print("error:", e)
    print(f"{len(errors)} error(s), {len(warnings)} warning(s)")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
