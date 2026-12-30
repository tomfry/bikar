#!/usr/bin/env python3
"""Writes Bikar's language files from the code (Bikar/Resources/Languages, its README.md).

    Tools/languages/sync.sh                     builds with the compiler's string extraction, then runs this
    python3 Tools/languages/sync.py <derived>   from a build already made with SWIFT_EMIT_LOC_STRINGS=YES

The Swift compiler writes every string it looks up (SwiftUI literals, `tr(...)`, LocalizedStringResource) to
`.stringsdata` files with its exact key (`%@ passed you`, `Lap %lld`). This collects those from the app (its
screens and logic, Packages/BikarApp) and BikarCore and:

- writes en.lproj/Localizable.strings: every key, its English, and a comment for translators (the `comment:` in the
  code, or one made from where it shows, what kind of text it is and what each placeholder is);
- in the other languages' Localizable.strings, keeps every translation whose key is still used, adds new keys in
  English (to be translated) and drops keys no code uses;
- copies new plural entries from en.lproj/Localizable.stringsdict (written by hand) and the InfoPlist.strings keys to
  the other languages, and drops ones English no longer has.

Keys in Localizable.stringsdict (words that change with a count) are left out of Localizable.strings.
"""
import datetime
import json
import os
import plistlib
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from strings_file import parse, write  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
LANGS = os.path.join(ROOT, "Bikar", "Resources", "Languages")
SOURCES = [os.path.join(ROOT, "Bikar") + os.sep, os.path.join(ROOT, "Packages", "BikarApp", "Sources") + os.sep,
           os.path.join(ROOT, "Packages", "BikarCore", "Sources") + os.sep]

# Where each file's text shows, for the comments.
SCREENS = {
    "SettingsView": "Settings", "DevicesView": "Settings › Bike & sensors", "CreditsView": "Settings › Credits",
    "LanguageSettingsView": "Settings › Language", "HomeView": "the home screen", "KitView": "the Kit page",
    "ProgressViews": "the progress pages (history, trophies)", "RideChooser": "the first screen: what kind of ride today",
    "SoloModePicker": "the home screen: solo ride modes", "InterruptedRideCard": "the home screen: an unfinished ride",
    "FeaturedWorkoutCard": "the home screen: the featured workout", "AppStatusViews": "messages from bikar.app (updates, notices)",
    "MapScreen": "the map screen (choose your map)", "MapPicker": "the map screen", "MapHidingViews": "the map screen: hiding and reporting maps",
    "MapView": "the course map", "StreetView": "the course map: street view", "MapControls": "the course map's controls",
    "CourseMap": "the course map", "MapChart": "the course map", "MapLabels": "the course map's labels",
    "WorkoutMenu": "the workouts page", "WorkoutBuilder": "the workout builder",
    "RideHUD": "the ride screen (its figures and panels)", "RaceHUD": "the ride screen in a race", "RideView": "the ride screen",
    "WorkoutHUD": "the ride screen in a workout", "GearControls": "the ride screen: gears", "ForkPrompt": "the ride screen: a fork in the road",
    "RideSummaryView": "the ride's results", "RewardsViews": "the ride's results: rewards", "WorkoutSummaryViews": "the workout's results",
    "RideTraceChart": "the ride's results: the chart",
    "MultiplayerRideView": "the ride screen when riding with others", "PrivateRacePage": "the private race page",
    "MultiplayerHomeView": "the home screen: riding with others", "MultiplayerSession": "messages while riding with others",
    "RideEngine": "messages during a ride", "AppModel": "messages from the app", "Strava": "Strava", "Spotify": "Spotify",
    "AppStatus": "messages from bikar.app", "CustomMaps": "adding a map file", "MapDownloads": "downloading a map",
    "KokoroVoices": "Settings › Rider voices", "StartupView": "the startup screen", "BikarDialog": "a dialog",
    "Theme": "shared parts of every screen", "PageHeader": "a page's header", "SpotifyMiniPlayer": "the ride screen's Spotify player",
    "Format": "numbers and units across the app", "Language": "Settings › Language",
}


def screen(path):
    stem = os.path.splitext(os.path.basename(path))[0]
    return SCREENS.get(stem, stem)


def literal_at(lines, line, col):
    """The Swift string literal starting at (line, col), 1-based, as (source text, [interpolations], end line, end col)."""
    li, ci = line - 1, col - 1
    if li >= len(lines):
        return None
    text = lines[li]
    if ci >= len(text) or text[ci] != '"':
        # The compiler sometimes points at the call: find the next quote on the line.
        q = text.find('"', ci)
        if q < 0:
            return None
        ci = q
    triple = text.startswith('"""', ci)
    exprs, out = [], []
    i, L = ci + (3 if triple else 1), li
    while L < len(lines):
        s = lines[L]
        while i < len(s):
            c = s[i]
            if c == "\\" and i + 1 < len(s) and s[i + 1] == "(":
                depth, j = 1, i + 2
                while j < len(s) and depth:
                    if s[j] == "(":
                        depth += 1
                    elif s[j] == ")":
                        depth -= 1
                    j += 1
                exprs.append(s[i + 2:j - 1].strip())
                out.append(s[i:j])
                i = j
                continue
            if c == "\\":
                out.append(s[i:i + 2])
                i += 2
                continue
            if triple and s.startswith('"""', i):
                return "".join(out), exprs, L, i + 3
            if not triple and c == '"':
                return "".join(out), exprs, L, i + 1
            out.append(c)
            i += 1
        if not triple:
            return None
        out.append("\n")
        L += 1
        i = 0
    return None


def call_context(lines, line, col):
    """What the literal is passed to: the text just before it on its line."""
    before = lines[line - 1][:col - 1] if line - 1 < len(lines) else ""
    return before.rstrip()


def code_comment(lines, end_line, end_col):
    """A `comment: "…"` argument following the literal, in the same call (up to its closing parenthesis)."""
    depth, L, i = 0, end_line, end_col
    buf = []
    while L < len(lines) and L < end_line + 6:
        s = lines[L]
        while i < len(s):
            c = s[i]
            if c in "([{":
                depth += 1
            elif c in ")]}":
                if depth == 0:
                    text = "".join(buf)
                    m = re.search(r'comment:\s*"((?:[^"\\]|\\.)*)"', text)
                    return m.group(1).replace('\\"', '"') if m else None
                depth -= 1
            buf.append(c)
            i += 1
        buf.append("\n")
        L += 1
        i = 0
    text = "".join(buf)
    m = re.search(r'comment:\s*"((?:[^"\\]|\\.)*)"', text)
    return m.group(1).replace('\\"', '"') if m else None


KINDS = [
    (r"\.navigationTitle\($", "the page's title"),
    (r"\bButton\($", "a button"), (r"BikarDialogButton\($", "a dialog's button"),
    (r"\bLabel\($", "a label beside an icon"), (r"\bToggle\($", "a switch's label"),
    (r"\b(TextField|SecureField)\($", "the hint in an empty text field"), (r"\bSection\($", "a list's heading"),
    (r"\.accessibilityLabel\($", "read aloud by VoiceOver"), (r"\.accessibilityHint\($", "read aloud by VoiceOver"),
    (r"\.alert\($", "an alert's title"), (r"confirmationDialog\($", "a dialog's title"),
    (r"\bLink\($", "a link"), (r"\bNavigationLink\($", "a row that opens a page"), (r"\bPicker\($", "a picker's label"),
    (r"\bLabeledContent\($", "a row's label"),
]


def describe(key, contexts, exprs, files):
    where = []
    for f in files:
        s = screen(f)
        if s not in where:
            where.append(s)
    kind = None
    for ctx in contexts:
        for pat, k in KINDS:
            if re.search(pat, ctx):
                kind = k
                break
        if kind:
            break
    parts = ["Shown in " + ", ".join(where[:3]) + ("…" if len(where) > 3 else "") + "."]
    letters = [c for c in key if c.isalpha()]
    caps = letters and all(c.isupper() for c in letters if c.isascii())
    if kind:
        parts.append(kind[0].upper() + kind[1:] + ".")
    elif caps and len(key) <= 40:
        parts.append("A short label in capitals.")
    if exprs:
        specs = re.findall(r"%(?:\d+\$)?(?:ll|l)?[@dfu]", key)
        names = []
        for n, e in enumerate(exprs):
            spec = specs[n] if n < len(specs) else "%@"
            names.append(f"{spec} is `{e}`" if len(exprs) == 1 else f"placeholder {n + 1} ({spec}) is `{e}`")
        parts.append("; ".join(names) + ".")
    if kind == "read aloud by VoiceOver" or len(key) > 90:
        parts.append("Any length.")
    elif caps or kind in ("a button", "a dialog's button", "the page's title", "a switch's label", "a label beside an icon") or len(key) <= 24:
        parts.append("Keep it about as short as the English.")
    else:
        parts.append("It can wrap onto another line.")
    return " ".join(parts)


def collect(derived):
    found = {}
    order = []
    cache = {}
    for dp, _, fn in os.walk(derived):
        for f in fn:
            if not f.endswith(".stringsdata"):
                continue
            try:
                data = json.load(open(os.path.join(dp, f), encoding="utf-8"))
            except Exception:  # noqa: BLE001
                continue
            src = os.path.realpath(data.get("source", ""))
            if not any(src.startswith(os.path.realpath(s.rstrip(os.sep)) + os.sep) for s in SOURCES):
                continue
            if "/Tests/" in src or "/tools/" in src:
                continue
            if src not in cache:
                try:
                    cache[src] = open(src, encoding="utf-8").read().split("\n")
                except OSError:
                    continue
            lines = cache[src]
            for e in data.get("tables", {}).get("Localizable", []):
                key = e["key"]
                loc = e.get("location", {})
                line, col = loc.get("startingLine", 0), loc.get("startingColumn", 0)
                lit = literal_at(lines, line, col) if line else None
                exprs = lit[1] if lit else []
                cmt = (e.get("comment") or "").strip() or (code_comment(lines, lit[2], lit[3]) if lit else None)
                ctx = call_context(lines, line, col) if line else ""
                rel = os.path.relpath(src, ROOT)
                if key not in found:
                    found[key] = {"comments": [], "contexts": [], "exprs": exprs, "files": [], "first": (rel, line)}
                    order.append(key)
                k = found[key]
                if cmt and cmt not in k["comments"]:
                    k["comments"].append(cmt)
                k["contexts"].append(ctx)
                if rel not in k["files"]:
                    k["files"].append(rel)
                if not k["exprs"] and exprs:
                    k["exprs"] = exprs
    return found


def header_for(code, native, english_name, today):
    if code == "en":
        return ("\n Bikar: English, the source every other language follows.\n"
                " Written by Tools/languages/sync.py from the code: change the words in the code, not here.\n"
                " The key (left of =) is the English; the comment says where it shows and how long it may be.\n"
                " See Bikar/Resources/Languages/README.md.\n")
    return (f"\n Bikar: {english_name} ({native}).\n"
            f" Machine-translated on {today} from the English (en.lproj). Native speakers are welcome to improve it:\n"
            " change the text right of = (never the key on the left), keep every %@ and %lld, and send a pull request.\n"
            " See Bikar/Resources/Languages/README.md.\n")


LANGUAGES = [
    ("en", "English", "English"), ("zh-Hans", "中文（简体）", "Chinese, Simplified"), ("zh-Hant", "中文（繁體）", "Chinese, Traditional"),
    ("hi", "हिन्दी", "Hindi"), ("es", "Español", "Spanish"), ("fr", "Français", "French"), ("ar", "العربية", "Arabic"),
    ("bn", "বাংলা", "Bengali"), ("pt-BR", "Português (Brasil)", "Portuguese, Brazil"), ("ru", "Русский", "Russian"),
    ("ur", "اردو", "Urdu"), ("id", "Bahasa Indonesia", "Indonesian"), ("de", "Deutsch", "German"), ("ja", "日本語", "Japanese"),
    ("mr", "मराठी", "Marathi"), ("te", "తెలుగు", "Telugu"), ("tr", "Türkçe", "Turkish"), ("ta", "தமிழ்", "Tamil"),
    ("vi", "Tiếng Việt", "Vietnamese"), ("ko", "한국어", "Korean"), ("it", "Italiano", "Italian"), ("fa", "فارسی", "Persian"),
    ("th", "ไทย", "Thai"), ("gu", "ગુજરાતી", "Gujarati"), ("pl", "Polski", "Polish"), ("uk", "Українська", "Ukrainian"),
    ("nl", "Nederlands", "Dutch"), ("ms", "Bahasa Melayu", "Malay"), ("sw", "Kiswahili", "Swahili"), ("fil", "Filipino", "Filipino"),
]


def read_strings(path):
    if not os.path.exists(path):
        return None, {}
    header, entries, problems = parse(open(path, encoding="utf-8").read(), path)
    if problems:
        for p in problems:
            print("warning:", p)
    return header, {e["key"]: e for e in entries}


def sync_files(found):
    today = datetime.date.today().isoformat()
    en_dir = os.path.join(LANGS, "en.lproj")
    os.makedirs(en_dir, exist_ok=True)
    plural_path = os.path.join(en_dir, "Localizable.stringsdict")
    en_plural = plistlib.load(open(plural_path, "rb")) if os.path.exists(plural_path) else {}
    if not os.path.exists(plural_path):
        with open(plural_path, "wb") as f:
            plistlib.dump({}, f)

    # English, ordered by file then line.
    keys = [k for k in found if k not in en_plural]
    keys.sort(key=lambda k: (found[k]["first"][0], found[k]["first"][1]))
    en_entries = []
    for k in keys:
        info = found[k]
        comment = " / ".join(info["comments"]) if info["comments"] else describe(k, info["contexts"], info["exprs"], info["files"])
        en_entries.append((comment, k, k))
    write(os.path.join(en_dir, "Localizable.strings"), header_for("en", "English", "English", today), en_entries)
    _, en_info = read_strings(os.path.join(en_dir, "InfoPlist.strings"))

    added = removed = 0
    for code, native, english_name in LANGUAGES:
        if code == "en":
            continue
        d = os.path.join(LANGS, code + ".lproj")
        os.makedirs(d, exist_ok=True)
        # Localizable.strings
        p = os.path.join(d, "Localizable.strings")
        header, old = read_strings(p)
        out = []
        for comment, k, v in en_entries:
            if k in old:
                out.append((comment, k, old[k]["value"]))
            else:
                out.append((comment, k, v))
                added += 1
        removed += len([k for k in old if k not in found or k in en_plural])
        write(p, header or header_for(code, native, english_name, today), out)
        # InfoPlist.strings
        p = os.path.join(d, "InfoPlist.strings")
        iheader, iold = read_strings(p)
        iout = [(e["comment"], k, iold[k]["value"] if k in iold else e["value"]) for k, e in en_info.items()]
        write(p, iheader or header_for(code, native, english_name, today), iout)
        # Localizable.stringsdict
        p = os.path.join(d, "Localizable.stringsdict")
        pold = plistlib.load(open(p, "rb")) if os.path.exists(p) else {}
        pnew = {k: pold.get(k, v) for k, v in en_plural.items()}
        with open(p, "wb") as f:
            plistlib.dump(pnew, f)
    print(f"{len(en_entries)} keys in English (+{len(en_plural)} with plural forms); "
          f"{added} new key(s) added to the other languages in English, {removed} unused key(s) dropped")
    words = sum(len(re.findall(r"[A-Za-z][A-Za-z'’-]*", re.sub(r"%(\d+\$)?(ll|l)?[@dfu]", "", k))) for _, k, _ in en_entries)
    print(f"{words} English words")


def data_keys(found):
    """Keys for English that comes from data rather than code, shown with trData(...): the compiler can't see them."""
    jerseys = os.path.join(ROOT, "Bikar", "Resources", "Kit", "jerseys", "jerseys.json")
    if os.path.exists(jerseys):
        for j in json.load(open(jerseys, encoding="utf-8")).get("jerseys", []):
            name = j.get("name", "")
            if not name or name in found:
                continue
            found[name] = {"comments": ["The Kit page: a jersey design's name (Bikar/Resources/Kit/jerseys/jerseys.json). "
                                        "Sponsors are made up: keep their names as they are, or put them as your language "
                                        "would write a brand's name. Under 24 characters."],
                           "contexts": [], "exprs": [], "files": ["Bikar/Resources/Kit/jerseys/jerseys.json"],
                           "first": ("Bikar/Resources/Kit/jerseys/jerseys.json", 0)}
    # The workouts that come with the app: their names, one-line summaries and steps' labels (the coach's calls in
    # them stay English for now).
    def add(text, comment, path):
        if text and text not in found and "%" not in text:
            rel = os.path.relpath(path, ROOT)
            found[text] = {"comments": [comment], "contexts": [], "exprs": [], "files": [rel], "first": (rel, 0)}

    folder = os.path.join(ROOT, "Packages", "BikarCore", "Sources", "BikarCore", "Resources", "Workouts")
    if os.path.isdir(folder):
        def labels(steps, path):
            for s in steps or []:
                if isinstance(s, dict):
                    add(s.get("label", ""), "The ride screen in a workout: a step's name (Climb, Recover). Under 16 characters.", path)
                    labels(s.get("steps"), path)

        for f in sorted(os.listdir(folder)):
            if not f.endswith(".json"):
                continue
            path = os.path.join(folder, f)
            w = json.load(open(path, encoding="utf-8"))
            add(w.get("name", ""), "The workouts page: a workout's name. Under 24 characters.", path)
            add(w.get("summary", ""), "The workouts page: a workout's one-line summary. × means times (5 × 2 min). Under 48 characters.", path)
            labels(w.get("steps"), path)
    # The training plans that come with the app: their names, summaries, notes and weeks' phases and notes.
    plans = os.path.join(ROOT, "Packages", "BikarCore", "Sources", "BikarCore", "Resources", "Plans")
    if os.path.isdir(plans):
        for f in sorted(os.listdir(plans)):
            if not f.endswith(".json"):
                continue
            path = os.path.join(plans, f)
            p = json.load(open(path, encoding="utf-8"))
            add(p.get("name", ""), "Training plans: a plan's name. Under 28 characters.", path)
            add(p.get("summary", ""), "Training plans: a plan's one-line summary. Under 60 characters.", path)
            add(p.get("note", ""), "Training plans: what a plan is for and how it goes. It wraps.", path)
            for week in p.get("weeks", []) or []:
                add(week.get("phase", ""), "Training plans: a week's phase (Base, Build, Easy), shown in capitals. Under 12 characters.", path)
                add(week.get("note", ""), "Training plans: what a week is for. It wraps.", path)
                for s in week.get("sessions", []) or []:
                    if isinstance(s, dict):
                        add(s.get("note", ""), "Training plans: a note on one session of the week. It wraps.", path)


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    found = collect(sys.argv[1])
    data_keys(found)
    if not found:
        print("no .stringsdata found: build with SWIFT_EMIT_LOC_STRINGS=YES first (Tools/languages/sync.sh)")
        sys.exit(1)
    sync_files(found)


if __name__ == "__main__":
    main()
