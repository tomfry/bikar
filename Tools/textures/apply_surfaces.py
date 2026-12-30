#!/usr/bin/env python3
"""Names the surfaces of Bikar's own models, so materials.json can texture them (docs/textures.md, "Naming surfaces").

Most of Bikar's scenery is one `plain` material in vertex colours, baked from code (BikarTests/SceneBake.swift,
VillageExport, BridgeBake, Tools/models/city_*.py and the like), so a hand-made `usemtl` edit is lost
the next time a bake runs. The renames live in rules files instead, `Tools/textures/surfaces-<group>.json`, and this
tool applies them: each face that a model's rule matches (by its colour, its part, the way it faces, the shape of the
piece it's part of) takes the rule's material. Only `usemtl` lines change: an existing one renamed, or a new one
inserted where the material changes. The vertices, the faces, their order and every other line stay exactly as they
were. A rules file may also give the materials its names take (`$materials`), which the tool writes into the library's
materials.json. Running it twice changes nothing.

Many of Bikar's models and materials have been worked on by hand since their rules were written, and those files are the
truth. So name the models you've just baked (`--only`): writing every model at once would undo that work, and needs `--all`.

    python3 -I Tools/textures/apply_surfaces.py --only scene-well    apply the rules to the models named
    python3 -I Tools/textures/apply_surfaces.py --check         say which files the rules would change (exit 1 if any)
    python3 -I Tools/textures/apply_surfaces.py --explain scene-well    each part's colours and what they become
    python3 -I Tools/textures/apply_surfaces.py --explain london:tower-bridge
    python3 -I Tools/textures/apply_surfaces.py surfaces-world.json --models <dir> --only scene-well

The rules format is in docs/textures.md. Plain Python, nothing to install.
"""
import argparse
import colorsys
import fnmatch
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
BASE_MODELS = os.path.join(REPO, "Content", "Base", "models")
MAPS = os.path.join(REPO, "Content", "Maps")

# A model's versions, which take the same names unless a file says otherwise (`$versions`): a projected material's
# `own` colour shows on its lighter versions too.
VERSIONS = ("", ".hi", ".far", ".mid", ".distant")
# The materials the bakes write for faces a rule may rename, when a rule doesn't say.
DEFAULT_SOURCES = ("plain", "drape")
# AGENTS.md: names the game draws its own way (the name, or the name, a hyphen and a word) and the tints.
LOOKS = {"sway", "leaves", "windows", "water", "falls", "halo", "flutter", "board", "light", "drape", "screen", "lamplight"}
# The looks a face may be renamed within: a plain face takes a plain name, a drape one drape-<word>, a sway one
# sway-<word> (a palm's trunk swaying as its fronds do).
RENAMED = ("plain", "drape", "sway")
TINTS = {"kit", "accent", "skin", "hair", "clothes", "paint", "shorts", "socks"}
NAME = re.compile(r"^[A-Za-z0-9_.-]{1,64}$")
# A rules file's key: a model's name, or a pack's (`london:tower-bridge`), either with `*` and `?` for several.
MODEL_KEY = re.compile(r"^(?:([a-z0-9-]{1,40}):)?([A-Za-z0-9_.*?-]{1,64})$")
SHAPES = ("post", "beam", "slab", "panel", "block")
FACINGS = ("up", "down", "side", "x", "z")
WHEN_KEYS = {"material", "part", "model", "colour", "facing", "normal", "shape", "along", "size", "at", "span", "not", "ratio"}
FILE_KEYS = {"$about", "$colours", "$sets", "$versions", "$colour", "$materials"}
# materials.json's fields in ModelMaterials.encoded's order.
FIELDS = ["texture", "color", "roughness", "glow", "doubleSided", "build", "project", "normal", "tile", "grain", "rotate",
          "contrast", "own", "bump"]


class RulesError(Exception):
    pass


def look(name):
    """How the game draws a material's faces, by its name (ModelMaterials.look): `plain`, or one of LOOKS."""
    head, _, rest = name.partition("-")
    if head in LOOKS and (name == head or rest):
        return head
    return "plain"


def is_tint(name):
    head, _, rest = name.partition("-")
    return name in TINTS or (head in TINTS and bool(rest))


# MARK: - Rules


def hexrgb(text):
    if not isinstance(text, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}", text):
        raise RulesError(f"not a colour: {text!r} (\"#rrggbb\")")
    return tuple(int(text[i:i + 2], 16) / 255 for i in (1, 3, 5))


def span(value, what, lo=None, hi=None):
    if not (isinstance(value, list) and len(value) == 2 and all(isinstance(v, (int, float)) for v in value)):
        raise RulesError(f"{what}: [least, most], got {value!r}")
    a, b = float(value[0]), float(value[1])
    for v in (a, b):
        if (lo is not None and v < lo) or (hi is not None and v > hi):
            raise RulesError(f"{what}: {v} is outside {lo}–{hi}")
    return a, b


def inside(v, r):
    return r[0] - 1e-6 <= v <= r[1] + 1e-6


class Colour:
    """A test on a face's vertex colour (sRGB, 0–1, as the OBJ writes it)."""

    def __init__(self, spec, named, what):
        self.tests = []
        specs = spec if isinstance(spec, list) else [spec]
        if not specs:
            raise RulesError(f"{what}: an empty list of colours")
        for s in specs:
            if isinstance(s, str) and s.startswith("#"):
                self.tests.append(("hex", [hexrgb(s)], 0.02))
            elif isinstance(s, str):
                if s not in named:
                    raise RulesError(f"{what}: no colour named {s!r} in \"$colours\"")
                self.tests.extend(named[s].tests)
            elif isinstance(s, dict):
                self.tests.extend(Colour.parse(s, what))
            else:
                raise RulesError(f"{what}: a colour is a name, \"#rrggbb\" or an object, got {s!r}")

    @staticmethod
    def parse(s, what):
        known = {"rgb", "hsv", "hex", "tolerance", "luma"}
        if set(s) - known:
            raise RulesError(f"{what}: unknown {sorted(set(s) - known)} (rgb, hsv, luma, hex, tolerance)")
        out = []
        if "rgb" in s:
            r = s["rgb"]
            if not (isinstance(r, dict) and set(r) <= {"min", "max"}):
                raise RulesError(f"{what}: \"rgb\" is {{\"min\": [r, g, b], \"max\": [r, g, b]}}")
            lo = r.get("min", [0, 0, 0])
            hi = r.get("max", [1, 1, 1])
            for v in (lo, hi):
                if not (isinstance(v, list) and len(v) == 3 and all(isinstance(x, (int, float)) and 0 <= x <= 1 for x in v)):
                    raise RulesError(f"{what}: \"rgb\" min and max are three numbers 0–1, got {v!r}")
            out.append(("rgb", tuple(lo), tuple(hi)))
        if "hsv" in s:
            h = s["hsv"]
            if not (isinstance(h, dict) and h and set(h) <= {"h", "s", "v"}):
                raise RulesError(f"{what}: \"hsv\" is {{\"h\": [deg, deg], \"s\": [0–1, 0–1], \"v\": [0–1, 0–1]}}")
            hh = span(h["h"], f"{what} hsv.h", 0, 360) if "h" in h else None
            ss = span(h["s"], f"{what} hsv.s", 0, 1) if "s" in h else None
            vv = span(h["v"], f"{what} hsv.v", 0, 1) if "v" in h else None
            out.append(("hsv", hh, ss, vv))
        if "luma" in s:
            out.append(("luma", span(s["luma"], f"{what} luma", 0, 1)))
        if "hex" in s:
            hexes = s["hex"] if isinstance(s["hex"], list) else [s["hex"]]
            tol = s.get("tolerance", 0.02)
            if not (isinstance(tol, (int, float)) and 0 <= tol <= 1):
                raise RulesError(f"{what}: \"tolerance\" is 0–1, got {tol!r}")
            out.append(("hex", [hexrgb(x) for x in hexes], float(tol)))
        elif "tolerance" in s:
            raise RulesError(f"{what}: \"tolerance\" goes with \"hex\"")
        if not out:
            raise RulesError(f"{what}: a colour object needs rgb, hsv, luma or hex")
        if len(out) > 1:
            # Several tests in one object must all hold.
            return [("all", out)]
        return out

    @staticmethod
    def holds(test, c):
        kind = test[0]
        if kind == "all":
            return all(Colour.holds(t, c) for t in test[1])
        if kind == "rgb":
            return all(test[1][i] - 1e-6 <= c[i] <= test[2][i] + 1e-6 for i in range(3))
        if kind == "hex":
            return any(max(abs(c[i] - h[i]) for i in range(3)) <= test[2] + 1e-6 for h in test[1])
        if kind == "luma":
            # Rec. 709's weights on the colour as written.
            return inside(0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2], test[1])
        h, s, v = colorsys.rgb_to_hsv(*c)
        h *= 360
        hh, ss, vv = test[1], test[2], test[3]
        if ss and not inside(s, ss):
            return False
        if vv and not inside(v, vv):
            return False
        if hh:
            lo, hi = hh
            ok = (lo <= h <= hi) if lo <= hi else (h >= lo or h <= hi)
            if not ok:
                return False
        return True

    def __call__(self, c):
        return c is not None and any(Colour.holds(t, c) for t in self.tests)


def names(value, what):
    vs = value if isinstance(value, list) else [value]
    if not vs or not all(isinstance(v, str) for v in vs):
        raise RulesError(f"{what}: a name or a list of names, got {value!r}")
    return vs


class When:
    """A rule's test on a face: every key it gives must hold."""

    def __init__(self, spec, named, what):
        if not isinstance(spec, dict):
            raise RulesError(f"{what}: \"when\" is an object")
        unknown = set(spec) - WHEN_KEYS
        if unknown:
            raise RulesError(f"{what}: unknown {sorted(unknown)} in \"when\" ({', '.join(sorted(WHEN_KEYS))})")
        self.materials = names(spec["material"], f"{what} material") if "material" in spec else None
        self.parts = names(spec["part"], f"{what} part") if "part" in spec else None
        self.models = names(spec["model"], f"{what} model") if "model" in spec else None
        self.colour = Colour(spec["colour"], named, f"{what} colour") if "colour" in spec else None
        self.facing = names(spec["facing"], f"{what} facing") if "facing" in spec else None
        if self.facing and set(self.facing) - set(FACINGS):
            raise RulesError(f"{what}: facing is one of {', '.join(FACINGS)}, got {self.facing}")
        self.shape = names(spec["shape"], f"{what} shape") if "shape" in spec else None
        if self.shape and set(self.shape) - set(SHAPES):
            raise RulesError(f"{what}: shape is one of {', '.join(SHAPES)}, got {self.shape}")
        self.along = names(spec["along"], f"{what} along") if "along" in spec else None
        if self.along and set(self.along) - {"x", "y", "z"}:
            raise RulesError(f"{what}: along is x, y or z, got {self.along}")
        self.ratio = spec.get("ratio", 3)
        if not (isinstance(self.ratio, (int, float)) and 1 <= self.ratio <= 100):
            raise RulesError(f"{what}: ratio is 1–100, got {self.ratio!r}")
        self.size = self.box(spec.get("size"), f"{what} size")
        self.at = self.box(spec.get("at"), f"{what} at")
        self.normal = self.box(spec.get("normal"), f"{what} normal", -1, 1)
        self.span = span(spec["span"], f"{what} span", 0) if "span" in spec else None
        if "not" in spec and isinstance(spec["not"], dict) and "material" in spec["not"]:
            raise RulesError(f"{what}: \"not\" tests the face, not its material")
        self.negated = When(spec["not"], named, f"{what} not") if "not" in spec else None

    @staticmethod
    def box(spec, what, lo=None, hi=None):
        if spec is None:
            return None
        if not (isinstance(spec, dict) and spec and set(spec) <= {"x", "y", "z"}):
            raise RulesError(f"{what}: {{\"x\": [least, most], \"y\": …, \"z\": …}}")
        return {k: span(v, f"{what}.{k}", lo, hi) for k, v in spec.items()}

    def sources(self):
        return self.materials if self.materials is not None else list(DEFAULT_SOURCES)

    def holds(self, face, material, target):
        # A face keeps its look: a plain face takes a plain name, a drape face (on the ground) a drape one, a swaying
        # face a sway one. A rule that keeps (target None) takes any.
        if material not in self.sources() or (target is not None and look(material) != look(target)):
            return False
        return self.holds_rest(face)

    def holds_rest(self, face):
        if self.parts is not None and not any(fnmatch.fnmatchcase(face.part, p) for p in self.parts):
            return False
        if self.models is not None and not any(fnmatch.fnmatchcase(face.model, p) for p in self.models):
            return False
        if self.colour is not None and not self.colour(face.colour):
            return False
        if self.facing is not None:
            f = face.facing
            if not any(w == f or (w == "side" and f in ("x", "z")) for w in self.facing):
                return False
        if self.shape is not None and face.piece.shape(self.ratio) not in self.shape:
            return False
        if self.along is not None and face.piece.along not in self.along:
            return False
        if self.size is not None:
            ext = face.piece.extent
            for k, r in self.size.items():
                if not inside(ext["xyz".index(k)], r):
                    return False
        if self.at is not None:
            for k, r in self.at.items():
                if not inside(face.centre["xyz".index(k)], r):
                    return False
        if self.normal is not None:
            for k, r in self.normal.items():
                if not inside(face.outward["xyz".index(k)], r):
                    return False
        if self.span is not None and not inside(face.span, self.span):
            return False
        if self.negated is not None and self.negated.holds_rest(face):
            return False
        return True


class Rule:
    def __init__(self, when, material, what):
        self.when = when
        self.material = material
        self.what = what


class Book:
    """One rules file: its keys' rules (in its order, sets inlined), how it reads a face's colour, which of a model's
    versions it names, and the materials it gives."""

    def __init__(self, path):
        self.path = path
        self.name = os.path.basename(path)
        self.keys = []          # [(library, pattern, [Rule])], in the file's order
        self.versions = VERSIONS
        self.mean = False
        self.materials = {}     # {library: {key: fields}}


def load_rules(paths):
    """Every rules file as a Book."""
    books = []
    for path in paths:
        try:
            with open(path, encoding="utf-8") as f:
                doc = json.load(f)
        except (OSError, ValueError) as e:
            raise RulesError(f"{path}: {e}")
        if not isinstance(doc, dict):
            raise RulesError(f"{path}: the file is an object of models")
        book = Book(path)
        fname = book.name
        named = {}
        for key, spec in (doc.get("$colours") or {}).items():
            named[key] = Colour(spec, named, f"{fname} $colours.{key}")
        sets = doc.get("$sets") or {}
        if not isinstance(sets, dict):
            raise RulesError(f"{fname}: \"$sets\" is an object of lists of rules")
        if "$versions" in doc:
            vs = doc["$versions"]
            if not (isinstance(vs, list) and vs and all(v in VERSIONS for v in vs)):
                raise RulesError(f"{fname}: \"$versions\" is a list of {', '.join(repr(v) for v in VERSIONS)}")
            book.versions = tuple(vs)
        if "$colour" in doc:
            if doc["$colour"] not in ("first", "mean"):
                raise RulesError(f"{fname}: \"$colour\" is \"first\" (a face's first corner's) or \"mean\" (its corners')")
            book.mean = doc["$colour"] == "mean"
        if "$materials" in doc:
            book.materials = parse_materials(doc["$materials"], fname)

        def expand(rules, what, seen):
            if not isinstance(rules, list):
                raise RulesError(f"{what}: a list of rules")
            out = []
            for i, r in enumerate(rules):
                w = f"{what}[{i}]"
                if not isinstance(r, dict):
                    raise RulesError(f"{w}: a rule is an object")
                if "use" in r:
                    if set(r) != {"use"}:
                        raise RulesError(f"{w}: \"use\" stands alone")
                    name = r["use"]
                    if name not in sets:
                        raise RulesError(f"{w}: no set named {name!r} in \"$sets\"")
                    if name in seen:
                        raise RulesError(f"{w}: set {name!r} uses itself")
                    out.extend(expand(sets[name], f"{fname} $sets.{name}", seen | {name}))
                    continue
                if set(r) - {"when", "material", "keep", "note"}:
                    raise RulesError(f"{w}: unknown {sorted(set(r) - {'when', 'material', 'keep', 'note'})} (when, material, keep, note)")
                if "keep" in r:
                    if r["keep"] is not True or "material" in r:
                        raise RulesError(f"{w}: \"keep\": true stands instead of \"material\"")
                    out.append(Rule(When(r.get("when", {}), named, w), None, w))
                    continue
                m = r.get("material")
                if not (isinstance(m, str) and NAME.match(m)):
                    raise RulesError(f"{w}: \"material\" is 1–64 of A–Z a–z 0–9 _ - ., got {m!r}")
                if is_tint(m):
                    raise RulesError(f"{w}: {m!r} is a tint (coloured per copy by its name): give the tint's own material a texture instead")
                if look(m) not in RENAMED or m in LOOKS or m.partition("-")[0] in ("glow", "build"):
                    raise RulesError(f"{w}: {m!r} is a name the game draws its own way: a surface's name is a plain "
                                     "one (stone, timber-post), or drape-<word> or sway-<word> for faces that lie on the "
                                     "ground or sway")
                out.append(Rule(When(r.get("when", {}), named, w), m, w))
            return out

        for key, rules in doc.items():
            if key.startswith("$"):
                if key not in FILE_KEYS:
                    raise RulesError(f"{fname}: unknown {key!r} ({', '.join(sorted(FILE_KEYS))})")
                continue
            m = MODEL_KEY.match(key)
            if not m:
                raise RulesError(f"{fname}: {key!r} isn't a model's name (or a pack's, `london:tower-bridge`; `*` and `?` "
                                 "for several)")
            library = m.group(1) or "base"
            expanded = expand(rules, f"{fname} {key}", frozenset())
            check_model_rules(key, expanded)
            book.keys.append((library, m.group(2), expanded))
        books.append(book)
    return books


def check_model_rules(model, rules):
    """Rules that can't feed themselves: a rule's material is never a material another rule takes, so a second run
    finds nothing new to rename (the tool's idempotence)."""
    targets = {r.material for r in rules if r.material}
    for r in rules:
        for src in r.when.sources():
            hit = [t for t in targets if t == src]
            if hit:
                raise RulesError(f"{r.what}: takes {src!r}, which a rule of {model} makes ({', '.join(sorted(hit))}): "
                                 "rules rename the bake's materials, never their own")
            if not NAME.match(src) or is_tint(src) or look(src) not in RENAMED or src.partition("-")[0] == "glow":
                raise RulesError(f"{r.what}: takes {src!r}: a rule takes plain, drape and sway faces by their exact names "
                                 "(tints, glowing faces and the game's other looks keep their names)")


def model_rules(books, library, name):
    """A model's rules: its own key's first, then each pattern's that matches it, in its file's order. Every key that
    names a model is in one file. Returns (book, rules), or (None, [])."""
    found = None
    for book in books:
        exact, patterns = [], []
        for lib, pattern, rules in book.keys:
            if lib != library or not fnmatch.fnmatchcase(name, pattern):
                continue
            (exact if pattern == name else patterns).append(rules)
        if not exact and not patterns:
            continue
        if found is not None:
            raise RulesError(f"{ref(library, name)} has rules in {found[0].name} and {book.name}: a model is in one file")
        found = (book, [r for rules in exact + patterns for r in rules])
    return found or (None, [])


def ref(library, name):
    return name if library == "base" else f"{library}:{name}"


# MARK: - Materials


def parse_materials(spec, fname):
    """`$materials`: {library: {"<model or pattern>/<material>" or "<material>": fields}}; `surface` is Bikar's own
    picture and its normal map (base:<name>.png, base:<name>-n.png) laid on in the model's frame."""
    if not isinstance(spec, dict):
        raise RulesError(f"{fname}: \"$materials\" is {{library: {{name: fields}}}}")
    out = {}
    for library, entries in spec.items():
        if not (isinstance(library, str) and re.fullmatch(r"[a-z0-9-]{1,40}", library) and isinstance(entries, dict)):
            raise RulesError(f"{fname}: $materials.{library}: a library's name and its materials")
        for key, fields in entries.items():
            if not (isinstance(fields, dict) and set(fields) <= set(FIELDS) | {"surface"}):
                raise RulesError(f"{fname}: $materials.{library}.{key}: fields of {', '.join(FIELDS)} and surface")
            model, _, material = key.rpartition("/")
            if not NAME.match(material) or (model and not re.fullmatch(r"[A-Za-z0-9_.*?-]{1,64}", model)):
                raise RulesError(f"{fname}: $materials.{library}.{key}: \"<model>/<material>\" or \"<material>\"")
        out[library] = entries
    return out


def number(x):
    """A number as ModelMaterials.encoded writes it (JSONValue.canonicalNumber, to 3 places)."""
    x = round(float(x) * 1000) / 1000
    if x == int(x):
        return str(int(x))
    return repr(x)


def encode(fields):
    """One material's fields, in ModelMaterials.encoded's order and layout."""
    out = []
    for k in FIELDS:
        if k not in fields:
            continue
        v = fields[k]
        if k in ("texture", "normal", "project", "grain"):
            if k == "grain" and v == "y":
                continue
            out.append(f'"{k}": "{v}"')
        elif k == "color":
            out.append(f'"color": "{v.lower()}"')
        elif k in ("doubleSided", "own"):
            if v:
                out.append(f'"{k}": true')
        elif k == "build":
            out.append('"build": { "wall": "%s", "roof": "%s", "seed": %s }' % (v["wall"], v["roof"], number(v.get("seed", 0))))
        elif k == "tile":
            if isinstance(v, list) and v[0] != v[1]:
                out.append(f'"tile": [{number(v[0])}, {number(v[1])}]')
            else:
                out.append(f'"tile": {number(v[0] if isinstance(v, list) else v)}')
        elif k == "glow":
            if v > 0:
                out.append(f'"glow": {number(v)}')
        elif k == "rotate":
            if v != 0:
                out.append(f'"rotate": {number(v)}')
        elif k in ("contrast", "bump"):
            if v != 1 and (k != "bump" or "normal" in fields):
                out.append(f'"{k}": {number(v)}')
        else:
            out.append(f'"{k}": {number(v)}')
    return "{ " + ", ".join(out) + " }" if out else "{ }"


def materials_text(path, entries, models):
    """The materials.json at `path` with `entries` merged in (a pattern's, one entry for each of `models` it matches;
    each entry's other fields kept), as text in the file's own layout: every other line stays as it is."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    current = json.loads(text)["materials"]
    lines = {}
    for ln in text.split("\n"):
        t = ln.strip()
        if ln.startswith('    "') and '": {' in t:
            lines[t[1:t.index('"', 1)]] = ln.rstrip(",")
    for key, spec in entries.items():
        model, _, material = key.rpartition("/")
        if model:
            matched = sorted(m for m in models if fnmatch.fnmatchcase(m, model))
            if not matched:
                raise RulesError(f"{os.path.relpath(path, REPO)}: {key}: no such model")
            fulls = [f"{m}/{material}" for m in matched]
        else:
            fulls = [key]
        for full in fulls:
            fields = dict(current.get(full, {}))
            given = dict(spec)
            if "surface" in given:
                s = given.pop("surface")
                fields["texture"] = f"base:{s}.png"
                fields["normal"] = f"base:{s}-n.png"
                fields["project"] = "box"
            fields.update(given)
            lines[full] = f'    "{full}": {encode(fields)}'
    body = ",\n".join(lines[k] for k in sorted(lines))
    return '{\n  "materials": {\n' + body + "\n  }\n}\n"


# MARK: - The OBJ


class Piece:
    """Faces of one part and one colour joined at their corners: a post, a rail, a slab."""

    def __init__(self):
        self.lo = [1e18] * 3
        self.hi = [-1e18] * 3

    def add(self, p):
        for k in range(3):
            self.lo[k] = min(self.lo[k], p[k])
            self.hi[k] = max(self.hi[k], p[k])

    def finish(self):
        self.extent = [max(0.0, self.hi[k] - self.lo[k]) for k in range(3)]
        self.along = "xyz"[max(range(3), key=lambda k: (self.extent[k], -k))]
        self._shapes = {}

    def shape(self, ratio):
        if ratio in self._shapes:
            return self._shapes[ratio]
        dx, dy, dz = self.extent
        wide, narrow = max(dx, dz), min(dx, dz)
        if dy >= ratio * wide and dy > 0:
            s = "post"
        elif wide >= ratio * max(dy, narrow) and wide > 0:
            s = "beam"
        elif dy * ratio <= narrow:
            s = "slab"
        elif narrow * ratio <= min(dy, wide):
            s = "panel"
        else:
            s = "block"
        self._shapes[ratio] = s
        return s


class Face:
    __slots__ = ("line", "material", "part", "model", "colour", "facing", "normal", "outward", "centre", "span", "piece",
                 "corners", "key")


def parse(text, mean=False, model=""):
    """The file's lines, and its faces in order with what the rules read of them. A face's colour is its first
    corner's, or with `mean` its corners' mean."""
    lines = text.split("\n")
    verts = []
    faces = []
    part, pivot, mat = "", (0.0, 0.0, 0.0), ""
    for i, ln in enumerate(lines):
        t = ln.split("#", 1)[0].split()
        if not t:
            if part and ln.strip().startswith("# pivot"):
                p = ln.split()
                try:
                    pivot = (float(p[2]), float(p[3]), float(p[4]))
                except (IndexError, ValueError):
                    pass
            continue
        if t[0] == "v":
            nums = [float(x) for x in t[1:7]]
            verts.append((tuple(nums[:3]), tuple(nums[3:6]) if len(nums) >= 6 else None))
        elif t[0] == "o":
            part, pivot = (t[1] if len(t) > 1 else ""), (0.0, 0.0, 0.0)
        elif t[0] == "usemtl":
            mat = t[1] if len(t) > 1 else ""
        elif t[0] == "f":
            idx = []
            for c in t[1:]:
                n = int(c.split("/")[0])
                idx.append(n - 1 if n > 0 else len(verts) + n)
            f = Face()
            f.line = i
            f.material = mat
            f.part = part
            f.model = model
            ps = [verts[j][0] for j in idx]
            cs = [verts[j][1] for j in idx]
            if mean:
                f.colour = tuple(sum(c[k] for c in cs) / len(cs) for k in range(3)) if all(c is not None for c in cs) else None
            else:
                # Its first corner's colour: a bake shades some faces corner by corner (a log's cut end, a well's wall
                # darkening to its rim), and each face of a run starts on the same kind of corner.
                f.colour = cs[0]
            f.corners = ps
            f.centre = tuple(sum(p[k] for p in ps) / len(ps) + pivot[k] for k in range(3))
            f.span = max(sum((a[k] - b[k]) ** 2 for k in range(3)) ** 0.5 for a, b in zip(ps, ps[1:] + ps[:1]))
            # Newell's normal, by the corners' winding.
            nx = ny = nz = 0.0
            for a, b in zip(ps, ps[1:] + ps[:1]):
                nx += (a[1] - b[1]) * (a[2] + b[2])
                ny += (a[2] - b[2]) * (a[0] + b[0])
                nz += (a[0] - b[0]) * (a[1] + b[1])
            f.normal = (nx, ny, nz)
            f.key = (part, tuple(round(c * 255) for c in f.colour) if f.colour else None)
            faces.append(f)
    pieces(faces)
    facings(faces)
    return lines, faces


def facings(faces):
    """Each face's outward normal and its side: the axis that normal is nearest (as BoxProjection picks a side), up or
    down for y. Bikar's bakes mostly wind their faces clockwise (AGENTS.md asks for counter-clockwise), and some mix the
    two (London's bridges), so the winding is read piece by piece: a piece whose faces enclose a volume (their signed
    volume about the piece's middle, a twentieth of its box or more) is wound as that volume's sign says; any other
    takes the model's, read from its closed pieces (whether most of their faces' normals point out of the piece or into
    it)."""
    out = inward = 0
    by = {}
    for f in faces:
        by.setdefault(id(f.piece), []).append(f)
    own = {}
    for key, fs in by.items():
        pc = fs[0].piece
        mid = [(pc.lo[k] + pc.hi[k]) / 2 for k in range(3)]
        volume = 0.0
        for f in fs:
            a = [f.corners[0][k] - mid[k] for k in range(3)]
            for j in range(1, len(f.corners) - 1):
                b = [f.corners[j][k] - mid[k] for k in range(3)]
                c = [f.corners[j + 1][k] - mid[k] for k in range(3)]
                volume += (a[0] * (b[1] * c[2] - b[2] * c[1]) - a[1] * (b[0] * c[2] - b[2] * c[0])
                           + a[2] * (b[0] * c[1] - b[1] * c[0])) / 6
        box = pc.extent[0] * pc.extent[1] * pc.extent[2]
        if len(fs) >= 4 and box > 0 and abs(volume) >= 0.05 * box:
            own[key] = 1.0 if volume > 0 else -1.0
        if len(fs) < 4:
            continue
        for f in fs:
            fc = [sum(p[k] for p in f.corners) / len(f.corners) for k in range(3)]
            d = sum(f.normal[k] * (fc[k] - mid[k]) for k in range(3))
            if d > 1e-12:
                out += 1
            elif d < -1e-12:
                inward += 1
    model = -1.0 if inward > out else 1.0
    for f in faces:
        sign = own.get(id(f.piece), model)
        nx, ny, nz = (sign * c for c in f.normal)
        length = (nx * nx + ny * ny + nz * nz) ** 0.5 or 1.0
        f.outward = (nx / length, ny / length, nz / length)
        ax = max((abs(nx), "x"), (abs(ny), "y"), (abs(nz), "z"))[1]
        f.facing = ("up" if ny > 0 else "down") if ax == "y" else ax


def pieces(faces):
    """Joins each part's faces of one colour that share a corner (to the millimetre) into pieces."""
    parent = list(range(len(faces)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    seen = {}
    for i, f in enumerate(faces):
        for p in f.corners:
            k = (f.key, round(p[0] * 1000), round(p[1] * 1000), round(p[2] * 1000))
            j = seen.setdefault(k, i)
            if j != i:
                a, b = root(i), root(j)
                if a != b:
                    parent[a] = b
    made = {}
    for i, f in enumerate(faces):
        r = root(i)
        pc = made.get(r)
        if pc is None:
            pc = made[r] = Piece()
        for p in f.corners:
            pc.add(p)
        f.piece = pc
    for pc in made.values():
        pc.finish()


def renamed(faces, rules):
    """Each face's material after the rules (the first that matches; none, or one that says `keep`, keeps its own)."""
    out = []
    for f in faces:
        new = f.material
        for r in rules:
            if r.when.holds(f, f.material, r.material):
                new = r.material or f.material
                break
        out.append(new)
    return out


def rewrite(text, rules, mean=False, model=""):
    """The file with its faces renamed: only `usemtl` lines change. Returns (text, {(from, to): faces})."""
    lines, faces = parse(text, mean, model)
    new = renamed(faces, rules)
    changes = {}
    for f, m in zip(faces, new):
        if m != f.material:
            changes[(f.material, m)] = changes.get((f.material, m), 0) + 1
    if not changes:
        return text, changes
    eol = "\r" if lines and lines[0].endswith("\r") else ""
    by_line = {f.line: m for f, m in zip(faces, new)}
    out = []
    current = None          # the material in effect in what's written
    pending = None          # an existing usemtl line's index in `out`, waiting for its first face
    for i, ln in enumerate(lines):
        t = ln.split("#", 1)[0].split()
        if t and t[0] == "usemtl":
            out.append(ln)
            pending = len(out) - 1
            current = t[1] if len(t) > 1 else ""
            continue
        if i in by_line:
            m = by_line[i]
            if pending is not None:
                if m != current:
                    # The usemtl line before these faces names their new material.
                    head = out[pending][: len(out[pending]) - len(out[pending].lstrip())]
                    out[pending] = f"{head}usemtl {m}{eol}"
                    current = m
                pending = None
            elif m != current:
                out.append(f"usemtl {m}{eol}")
                current = m
        out.append(ln)
    return "\n".join(out), changes


# MARK: - Files


def model_files(models_dir):
    """{model name: [(version, file)]} for every .obj under the folder (a model and its lighter versions)."""
    found = {}
    for path in sorted(glob.glob(os.path.join(models_dir, "**", "*.obj"), recursive=True)):
        base = os.path.basename(path)[:-4]
        name, version = base, ""
        for v in VERSIONS[1:]:
            if base.endswith(v):
                name, version = base[: -len(v)], v
                break
        found.setdefault(name, []).append((version, path))
    return found


class Libraries:
    """Bikar's models by library: its own (`base`, Base/models) and each pack's (Maps/<pack>/models), with each one's
    materials.json."""

    def __init__(self, models, maps, materials=None):
        self.dirs = {"base": models}
        self.materials = {"base": materials or os.path.join(os.path.dirname(os.path.abspath(models)), "materials.json")}
        if maps and os.path.isdir(maps):
            for pack in sorted(os.listdir(maps)):
                d = os.path.join(maps, pack, "models")
                if os.path.isdir(d):
                    self.dirs[pack] = d
                    self.materials[pack] = os.path.join(maps, pack, "materials.json")
        self._files = {}

    def files(self, library):
        if library not in self._files:
            self._files[library] = model_files(self.dirs[library]) if library in self.dirs else {}
        return self._files[library]

    def split(self, text):
        library, _, name = text.rpartition(":")
        return library or "base", name


def shared_names(materials_path):
    """materials.json's plain names (without a model) that change a face's colour or light (a `color`, a `glow`, a
    `build`), which a renamed face would take unless model/name is given; and its model/name keys."""
    try:
        with open(materials_path, encoding="utf-8") as f:
            mats = json.load(f).get("materials", {})
    except (OSError, ValueError):
        return set(), set()
    coloured = {k for k, m in mats.items() if "/" not in k and isinstance(m, dict) and ({"color", "glow", "build"} & set(m))}
    return coloured, {k for k in mats if "/" in k}


def explain(files, rules, book):
    mean = book.mean if book else False
    for version, path in files:
        with open(path, encoding="utf-8") as f:
            text = f.read()
        lines, faces = parse(text, mean)
        new = renamed(faces, rules) if book is None or version in book.versions else [f.material for f in faces]
        print(f"{os.path.relpath(path, REPO)}")
        groups = {}
        for f, m in zip(faces, new):
            g = groups.setdefault((f.part, f.material, f.key[1], m), [0, set(), set()])
            g[0] += 1
            g[1].add(id(f.piece))
            g[2].add((f.piece.shape(3), f.piece.along, tuple(round(e, 2) for e in f.piece.extent)))
        for (part, mat, rgb, m), (n, ids, shapes) in groups.items():
            colour = "#%02x%02x%02x" % rgb if rgb else "none"
            if rgb:
                h, s, v = colorsys.rgb_to_hsv(*(c / 255 for c in rgb))
                luma = (0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]) / 255
                hsv = f"h{h * 360:3.0f} s{s:.2f} v{v:.2f} l{luma:.2f}"
            else:
                hsv = ""
            arrow = f" -> {m}" if m != mat else ""
            kinds = sorted({f"{s}/{a}" for s, a, _ in shapes})
            biggest = max(shapes, key=lambda s: s[2][0] * s[2][1] + s[2][1] * s[2][2] + s[2][0] * s[2][2])[2]
            print(f"  {part or '(root)':14} {mat:12} {colour} {hsv:24} {n:4} faces {len(ids):3} pieces "
                  f"{','.join(kinds):28} largest {list(biggest)}{arrow}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("rules", nargs="*", help="rules files (default: Tools/textures/surfaces-*.json)")
    ap.add_argument("--models", default=BASE_MODELS, help="Bikar's own models' folder (default: Base/models)")
    ap.add_argument("--maps", default=None, help="the packs' folder, each with models/ and materials.json (default: "
                                                 "Content/Maps, or none with --models)")
    ap.add_argument("--materials", default=None, help="Bikar's own materials.json (default: beside --models)")
    ap.add_argument("--only", nargs="+", metavar="MODEL", help="just these models (`scene-well`, `london:tower-bridge`)")
    ap.add_argument("--all", action="store_true", help="write every model the rules name, over any later work by hand")
    ap.add_argument("--check", action="store_true", help="write nothing; exit 1 if any file isn't as the rules make it")
    ap.add_argument("--explain", metavar="MODEL", help="list a model's parts and colours, and what each becomes")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args(argv)

    if args.models == BASE_MODELS and not (args.only or args.all or args.check or args.explain):
        print("error: name the models with --only (or --all, which undoes later work by hand on them)", file=sys.stderr)
        return 2

    paths = args.rules or sorted(glob.glob(os.path.join(HERE, "surfaces-*.json")))
    paths = [p if os.path.exists(p) else os.path.join(HERE, p) for p in paths]
    maps = args.maps if args.maps is not None else (MAPS if args.models == BASE_MODELS else None)
    libs = Libraries(args.models, maps, args.materials)
    try:
        books = load_rules(paths)
    except RulesError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2

    if args.explain:
        library, name = libs.split(args.explain)
        files = libs.files(library).get(name)
        if not files:
            print(f"error: no model {args.explain!r}", file=sys.stderr)
            return 2
        try:
            book, rules = model_rules(books, library, name)
        except RulesError as e:
            print(f"error: {e}", file=sys.stderr)
            return 2
        explain(files, rules, book)
        return 0

    # The models the rules name: each key's, or a pattern's every match.
    wanted = []
    for book in books:
        for library, pattern, _ in book.keys:
            names = sorted(n for n in libs.files(library) if fnmatch.fnmatchcase(n, pattern))
            if not names:
                print(f"error: {book.name}: no model for {ref(library, pattern)}", file=sys.stderr)
                return 2
            for n in names:
                if (library, n) not in wanted:
                    wanted.append((library, n))
    if args.only:
        only = [libs.split(o) for o in args.only]
        missing = [ref(*o) for o in only if o not in wanted]
        if missing:
            print(f"error: no rules for {', '.join(missing)}", file=sys.stderr)
            return 2
        wanted = [w for w in wanted if w in only]
    stale = []
    warnings = {}
    for library, name in wanted:
        try:
            book, rules = model_rules(books, library, name)
        except RulesError as e:
            print(f"error: {e}", file=sys.stderr)
            return 2
        if library not in warnings:
            warnings[library] = shared_names(libs.materials[library])
        plain_names, own_names = warnings[library]
        made = set()
        for version, path in libs.files(library)[name]:
            if version not in book.versions:
                continue
            with open(path, encoding="utf-8", newline="") as f:
                text = f.read()
            out, changes = rewrite(text, rules, book.mean, name)
            # What the rules name in this file, whether renamed now or before.
            _, faces = parse(out)
            made |= {f.material for f in faces} & {r.material for r in rules if r.material}
            if out == text:
                continue
            stale.append(path)
            if not args.quiet:
                what = ", ".join(f"{n} {a}->{b}" for (a, b), n in sorted(changes.items()))
                print(f"{'would change' if args.check else 'changed'} {os.path.relpath(path, REPO)}: {what}")
            if not args.check:
                with open(path, "w", encoding="utf-8", newline="") as f:
                    f.write(out)
        for m in sorted(made):
            if m in plain_names and f"{name}/{m}" not in own_names:
                print(f"warning: {ref(library, name)}'s {m!r} faces take materials.json's shared {m!r} and its colour: "
                      f"give {name}/{m}, or another name", file=sys.stderr)
    # The materials the rules files give, merged into each library's materials.json.
    if not args.only:
        given = {}
        for book in books:
            for library, entries in book.materials.items():
                for key, fields in entries.items():
                    if key in given.get(library, {}):
                        print(f"error: {book.name}: $materials.{library}.{key} is given twice", file=sys.stderr)
                        return 2
                    given.setdefault(library, {})[key] = fields
        for library, entries in sorted(given.items()):
            path = libs.materials.get(library)
            if not path or not os.path.exists(path):
                print(f"error: $materials.{library}: no materials.json for {library}", file=sys.stderr)
                return 2
            try:
                text = materials_text(path, entries, libs.files(library))
            except RulesError as e:
                print(f"error: {e}", file=sys.stderr)
                return 2
            with open(path, encoding="utf-8") as f:
                before = f.read()
            if text == before:
                continue
            stale.append(path)
            if not args.quiet:
                print(f"{'would change' if args.check else 'changed'} {os.path.relpath(path, REPO)}")
            if not args.check:
                with open(path, "w", encoding="utf-8") as f:
                    f.write(text)
    if args.check and stale:
        print(f"{len(stale)} file(s) aren't as the rules make them: run Tools/textures/apply_surfaces.py", file=sys.stderr)
        return 1
    if not args.quiet:
        print(f"{len(wanted)} model(s), {len(stale)} file(s) {'to change' if args.check else 'changed'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
