#!/usr/bin/env python3
"""Tests apply_surfaces.py on a fixture (fixtures/fence.obj, its far version, and fixtures/surfaces-fixture.json):
it renames the faces the rules say, touches only `usemtl` lines, changes nothing the second time, and refuses rules
that would rename their own output or a tint. Then it checks the tool won't write all of Bikar's own models unasked.

    python3 -I Tools/textures/test_apply_surfaces.py
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "apply_surfaces.py")
FIXTURES = os.path.join(HERE, "fixtures")


def run(*args):
    return subprocess.run([sys.executable, "-I", TOOL, *args], capture_output=True, text=True)


def faces(path):
    """Each face line's material, in order."""
    out, mat = [], ""
    with open(path, encoding="utf-8") as f:
        for ln in f:
            t = ln.split("#", 1)[0].split()
            if t and t[0] == "usemtl":
                mat = t[1]
            elif t and t[0] == "f":
                out.append(mat)
    return out


def without_usemtl(path):
    with open(path, encoding="utf-8", newline="") as f:
        return [ln for ln in f.read().split("\n") if not ln.lstrip().startswith("usemtl")]


class ApplySurfacesTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.models = os.path.join(self.dir, "models")
        os.makedirs(os.path.join(self.models, "street"))
        for name in ("fence.obj", "fence.far.obj"):
            shutil.copy(os.path.join(FIXTURES, name), os.path.join(self.models, "street", name))
        self.rules = os.path.join(FIXTURES, "surfaces-fixture.json")
        self.obj = os.path.join(self.models, "street", "fence.obj")
        self.far = os.path.join(self.models, "street", "fence.far.obj")

    def tearDown(self):
        shutil.rmtree(self.dir)

    def apply(self, *extra):
        return run(self.rules, "--models", self.models, *extra)

    def test_renames_by_colour_shape_direction_and_material(self):
        r = self.apply()
        self.assertEqual(r.returncode, 0, r.stderr)
        # The post, the rail along x, the rail along z (six faces each), the footing (its sides and bottom, then its
        # top), the lamp (glowing: left alone), the path, and the part's post.
        self.assertEqual(faces(self.obj), ["timber-post"] * 6 + ["timber-x"] * 6 + ["timber-z"] * 6 + ["stone"] * 5
                         + ["stone-top"] + ["glow"] * 6 + ["drape-timber"] + ["timber-post"] * 6)
        # The far version takes the same names.
        self.assertEqual(faces(self.far), ["timber-post"] * 6 + ["stone"] * 5 + ["stone-top"])

    def test_reads_the_winding_from_the_model(self):
        # Bikar's bakes wind their faces clockwise: the same fence wound that way gets the same names (its footing's
        # top is still its top).
        with open(self.obj, encoding="utf-8") as f:
            lines = f.read().split("\n")
        flipped = [("f " + " ".join(reversed(ln.split()[1:]))) if ln.startswith("f ") else ln for ln in lines]
        with open(self.obj, "w", encoding="utf-8") as f:
            f.write("\n".join(flipped))
        self.assertEqual(self.apply().returncode, 0)
        self.assertEqual(faces(self.obj)[18:24], ["stone"] * 5 + ["stone-top"])

    def test_touches_only_usemtl_lines(self):
        before = {p: without_usemtl(p) for p in (self.obj, self.far)}
        with open(self.obj, encoding="utf-8") as f:
            original = f.read()
        self.assertEqual(self.apply().returncode, 0)
        for p, lines in before.items():
            self.assertEqual(without_usemtl(p), lines, f"{os.path.basename(p)}: only usemtl lines may change")
        with open(self.obj, encoding="utf-8") as f:
            self.assertNotEqual(f.read(), original)

    def test_running_twice_changes_nothing(self):
        self.assertEqual(self.apply("--check").returncode, 1, "the fixture starts unnamed")
        self.assertEqual(self.apply().returncode, 0)
        with open(self.obj, "rb") as f:
            once = f.read()
        r = self.apply()
        self.assertEqual(r.returncode, 0)
        with open(self.obj, "rb") as f:
            self.assertEqual(f.read(), once)
        self.assertEqual(self.apply("--check").returncode, 0, "--check passes once applied")

    def test_faces_keep_their_look(self):
        # Without the path's own rule, the timber rules (plain names) leave the draped path alone.
        rules = os.path.join(self.dir, "surfaces-plain.json")
        with open(rules, "w") as f:
            json.dump({"fence": [{"when": {"colour": "#8a6a48"}, "material": "timber"}]}, f)
        self.assertEqual(run(rules, "--models", self.models).returncode, 0)
        self.assertEqual(faces(self.obj).count("drape"), 1)
        self.assertEqual(faces(self.obj).count("timber"), 24)

    def test_keep_leaves_faces_for_the_rules_after_it(self):
        rules = os.path.join(self.dir, "surfaces-keep.json")
        with open(rules, "w") as f:
            json.dump({"fence": [{"when": {"part": "stand-*"}, "keep": True},
                                 {"when": {"colour": "#8a6a48"}, "material": "timber"}]}, f)
        self.assertEqual(run(rules, "--models", self.models).returncode, 0)
        self.assertEqual(faces(self.obj)[-6:], ["plain"] * 6, "the part's post is kept")
        self.assertEqual(faces(self.obj)[:6], ["timber"] * 6)

    def test_refuses_rules_that_feed_themselves(self):
        bad = os.path.join(self.dir, "surfaces-bad.json")
        with open(bad, "w") as f:
            json.dump({"fence": [{"when": {"material": "plain"}, "material": "stone"},
                                 {"when": {"material": "stone"}, "material": "rock"}]}, f)
        r = run(bad, "--models", self.models)
        self.assertEqual(r.returncode, 2)
        self.assertIn("never their own", r.stderr)

    def test_refuses_tints_and_the_games_own_looks(self):
        for rules in ({"fence": [{"when": {}, "material": "paint-post"}]},
                      {"fence": [{"when": {"material": "glow"}, "material": "lamp"}]},
                      {"fence": [{"when": {}, "material": "board-x"}]},
                      {"fence": [{"when": {"colour": "#zzzzzz"}, "material": "x"}]},
                      {"fence": [{"when": {"shape": "round"}, "material": "x"}]}):
            bad = os.path.join(self.dir, "surfaces-bad.json")
            with open(bad, "w") as f:
                json.dump(rules, f)
            r = run(bad, "--models", self.models)
            self.assertEqual(r.returncode, 2, f"{rules}: {r.stdout}")
        with open(self.obj, encoding="utf-8") as f, open(os.path.join(FIXTURES, "fence.obj"), encoding="utf-8") as g:
            self.assertEqual(f.read(), g.read(), "nothing written when the rules are refused")


class FormatTests(unittest.TestCase):
    """The parts of the format the machines' and nature's rules use: packs and patterns, `keep`, `$versions`,
    `$colour`, swaying faces, `normal`, `span`, `luma`, `$materials`, and a model whose pieces are wound both ways."""

    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.models = os.path.join(self.dir, "models")
        self.maps = os.path.join(self.dir, "maps")
        os.makedirs(os.path.join(self.models, "street"))
        os.makedirs(os.path.join(self.maps, "town", "models"))
        for name in ("fence.obj", "fence.far.obj"):
            shutil.copy(os.path.join(FIXTURES, name), os.path.join(self.models, "street", name))
        for name in ("shed", "kiosk"):
            shutil.copy(os.path.join(FIXTURES, "fence.obj"), os.path.join(self.maps, "town", "models", name + ".obj"))
            shutil.copy(os.path.join(FIXTURES, "fence.far.obj"), os.path.join(self.maps, "town", "models", name + ".far.obj"))
        with open(os.path.join(self.maps, "town", "materials.json"), "w") as f:
            f.write('{\n  "materials": {\n    "boards": { "color": "#a08060" },\n    "plain": { }\n  }\n}\n')
        with open(os.path.join(self.models, "..", "materials.json"), "w") as f:
            f.write('{\n  "materials": {\n    "plain": { }\n  }\n}\n')

    def tearDown(self):
        shutil.rmtree(self.dir)

    def rules(self, doc):
        path = os.path.join(self.dir, "surfaces-test.json")
        with open(path, "w") as f:
            json.dump(doc, f)
        return path

    def apply(self, doc, *extra):
        return run(self.rules(doc), "--models", self.models, "--maps", self.maps, *extra)

    def town(self, name):
        return os.path.join(self.maps, "town", "models", name)

    def test_packs_and_patterns(self):
        # A pack's models by `<pack>:<name>`; a pattern names several, after a model's own key; `model` picks among
        # them, and `keep` keeps a face from every rule after it.
        r = self.apply({"town:*": [{"when": {"model": "kiosk", "colour": "#8a6a48"}, "keep": True},
                                   {"when": {"colour": "#8a6a48"}, "material": "boards"}],
                        "town:shed": [{"when": {"colour": "#9b958b"}, "material": "stone"}]})
        self.assertEqual(r.returncode, 0, r.stderr)
        shed, kiosk = faces(self.town("shed.obj")), faces(self.town("kiosk.obj"))
        self.assertEqual(shed[:18], ["boards"] * 18)
        self.assertEqual(shed[18:24], ["stone"] * 6)
        self.assertEqual(kiosk[:24], ["plain"] * 24, "the kiosk's timber is kept; it has no stone rule")
        self.assertEqual(faces(os.path.join(self.models, "street", "fence.obj"))[0], "plain", "Bikar's own fence isn't the town's")

    def test_a_model_is_in_one_file(self):
        one = self.rules({"town:shed": [{"when": {}, "material": "a"}]})
        other = os.path.join(self.dir, "surfaces-other.json")
        with open(other, "w") as f:
            json.dump({"town:s*": [{"when": {}, "material": "b"}]}, f)
        r = run(one, other, "--models", self.models, "--maps", self.maps)
        self.assertEqual(r.returncode, 2)
        self.assertIn("is in one file", r.stderr)

    def test_versions(self):
        # Only the versions a file names: the far one keeps its materials.
        r = self.apply({"$versions": [""], "town:shed": [{"when": {"colour": "#8a6a48"}, "material": "boards"}]})
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("boards", faces(self.town("shed.obj")))
        self.assertNotIn("boards", faces(self.town("shed.far.obj")))

    def test_mean_colour_and_swaying_faces(self):
        # A quad shaded corner by corner (dark to light), and a swaying trunk.
        obj = os.path.join(self.models, "street", "palm.obj")
        with open(obj, "w") as f:
            f.write("v 0 0 0 0.2 0.2 0.2\nv 1 0 0 0.2 0.2 0.2\nv 1 1 0 0.6 0.6 0.6\nv 0 1 0 0.6 0.6 0.6\n"
                    "v 0 0 1 0.4 0.3 0.2\nv 1 0 1 0.4 0.3 0.2\nv 1 1 1 0.4 0.3 0.2\n"
                    "usemtl plain\nf 1 2 3 4\nusemtl sway\nf 5 6 7\n")
        rules = {"palm": [{"when": {"colour": "#666666"}, "material": "mid-grey"},
                          {"when": {"material": "sway", "colour": {"hsv": {"h": [20, 40]}}}, "material": "sway-bark"}]}
        self.assertEqual(self.apply(rules).returncode, 0)
        self.assertEqual(faces(obj), ["plain", "sway-bark"], "its first corner is #333333")
        r = self.apply(dict(rules, **{"$colour": "mean"}))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(faces(obj), ["mid-grey", "sway-bark"], "its corners' mean is #666666")

    def test_normal_span_and_luma(self):
        # The footing's top faces up (its outward normal's y is 1), whichever way it's wound; its long side is 2 m.
        r = self.apply({"town:shed": [{"when": {"normal": {"y": [0.9, 1]}, "colour": {"luma": [0.5, 0.7]}}, "material": "top"},
                                      {"when": {"span": [1.9, 99], "colour": "#9b958b"}, "material": "long"}]})
        self.assertEqual(r.returncode, 0, r.stderr)
        shed = faces(self.town("shed.obj"))
        self.assertEqual(shed[18:24].count("top"), 1)

    def test_a_piece_wound_the_other_way(self):
        # Only the footing is wound clockwise: the model reads counter-clockwise, but the footing's own volume says
        # which way is out, so its top is still its top.
        path = os.path.join(self.models, "street", "fence.obj")
        with open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")
        n = 0
        for i, ln in enumerate(lines):
            if ln.startswith("f "):
                n += 1
                if 19 <= n <= 24:
                    lines[i] = "f " + " ".join(reversed(ln.split()[1:]))
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines))
        r = run(os.path.join(FIXTURES, "surfaces-fixture.json"), "--models", self.models, "--maps", self.maps)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(faces(path)[18:24], ["stone"] * 5 + ["stone-top"])

    def test_materials_are_written_and_checked(self):
        doc = {"town:shed": [{"when": {"colour": "#8a6a48"}, "material": "boards"}],
               "$materials": {"town": {"boards": {"surface": "planks-weathered", "tile": 1, "contrast": 0.6},
                                       "s*/stone": {"color": "#aabbcc"}}}}
        r = self.apply(doc)
        self.assertEqual(r.returncode, 0, r.stderr)
        with open(os.path.join(self.maps, "town", "materials.json")) as f:
            text = f.read()
        self.assertIn('"boards": { "texture": "base:planks-weathered.png", "color": "#a08060", "project": "box", '
                      '"normal": "base:planks-weathered-n.png", "tile": 1, "contrast": 0.6 }', text, "its colour kept")
        self.assertIn('"shed/stone": { "color": "#aabbcc" }', text, "a pattern's entry for each model it matches")
        self.assertEqual(self.apply(doc, "--check").returncode, 0)
        with open(os.path.join(self.maps, "town", "materials.json"), "w") as f:
            f.write(text.replace('"tile": 1, "contrast": 0.6', '"tile": 2, "contrast": 0.6'))
        self.assertEqual(self.apply(doc, "--check").returncode, 1, "a hand edit is caught")


class BikarModelsTests(unittest.TestCase):
    def test_bikars_models_arent_all_written_by_accident(self):
        # Many have been worked on by hand since their rules were written.
        r = run()
        self.assertEqual(r.returncode, 2)
        self.assertIn("--only", r.stderr)

    def test_the_rules_name_models_bikar_has(self):
        # --check reads every rule and finds its models: 2 is a rule that's wrong or names no model, 1 a file that's
        # been worked on since.
        r = run("--check", "--quiet", "--only", "scene-well", "london:tower-bridge")
        self.assertIn(r.returncode, (0, 1), r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
