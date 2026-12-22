"""tools/check_export.py against packs built by hand, byte by byte. No Godot is needed.

    python3 -m unittest discover -s tests -v

The same check against packs Godot itself exports is in tests/test_gates.py.
"""
import contextlib
import io
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(os.path.dirname(HERE), "tools", "check_export.py")
sys.path.insert(0, os.path.dirname(TOOL))
import check_export as ce  # noqa: E402


def build_pack(paths, version=3, res_prefix=False):
    """A minimal Godot pack that lists `paths` (each with no data): v2 as Godot 4.0-4.3 writes it,
    v3 as 4.4 and later do (the file list sits after the data, at an offset the header gives)."""
    entries = b""
    for p in paths:
        raw = (("res://" if res_prefix else "") + p).encode()
        raw += b"\0" * ((4 - len(raw) % 4) % 4)
        entries += struct.pack("<I", len(raw)) + raw + struct.pack("<QQ", 0, 0) + b"\0" * 16 + struct.pack("<I", 0)
    listing = struct.pack("<I", len(paths)) + entries
    head = b"GDPC" + struct.pack("<IIII", version, 4, 6, 2) + struct.pack("<IQ", 0, 0)
    if version >= 3:
        data = b"FILE DATA GOES HERE."
        offset = len(head) + 8 + 64 + len(data)
        return head + struct.pack("<Q", offset) + b"\0" * 64 + data + listing
    return head + b"\0" * 64 + listing


def write(path, content):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    mode = "wb" if isinstance(content, bytes) else "w"
    with open(path, mode, **({} if isinstance(content, bytes) else {"encoding": "utf-8", "newline": "\n"})) as f:
        f.write(content)


PRESETS = '''[preset.0]

name="Linux"
platform="Linux"
export_filter="all_resources"
include_filter="*.json"
exclude_filter="extras/*, *.md"

[preset.0.options]

custom_template/debug=""

[preset.1]

name="Web"
platform="Web"
include_filter=""
exclude_filter=""

[preset.1.options]
'''

MAIN = '''extends Node
# A comment's example is not a load: "res://nowhere/comment.png"

const ICON := "res://assets/icon.png"
const DATA: String = "res://data"
const LEVELS = "res://data/levels.json"


func flag(id: String) -> Texture2D:
	return load("res://assets/flags/flag_%s.svg" % id)


func theme() -> String:
	return DATA.path_join("theme.json")
'''

# What an export of the project below holds when nothing is wrong.
WHOLE = ["project.binary", "main.gdc", "main.gd.remap", "assets/icon.png.import", "data/levels.json",
         "data/theme.json", "assets/flags/flag_a.svg.import", "assets/flags/flag_b.svg.import"]


class Project(unittest.TestCase):
    """A small project on disk, and packs written beside it."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="check-export-test-")
        self.proj = os.path.join(self.tmp, "proj")
        write(os.path.join(self.proj, "project.godot"), 'config_version=5\n\n[application]\n\nconfig/name="t"\n')
        write(os.path.join(self.proj, "export_presets.cfg"), PRESETS)
        write(os.path.join(self.proj, "main.gd"), MAIN)
        write(os.path.join(self.proj, "assets", "icon.png"), b"png")
        write(os.path.join(self.proj, "assets", "flags", "flag_a.svg"), "<svg/>")
        write(os.path.join(self.proj, "assets", "flags", "flag_b.svg"), "<svg/>")
        write(os.path.join(self.proj, "data", "levels.json"), '{"levels": []}')
        write(os.path.join(self.proj, "data", "theme.json"), '{"tempo": 120}')
        ce.PROJ = self.proj
        ce.FAILS = 0

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def pack(self, paths, name="game.pck", **kw):
        path = os.path.join(self.tmp, name)
        write(path, build_pack(paths, **kw))
        return path

    def run_tool(self, *args, cwd=None):
        r = subprocess.run([sys.executable, TOOL, *args], cwd=cwd or self.tmp, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120)
        return r.returncode, r.stdout + r.stderr

    def lines(self, out, status):
        return [l for l in out.splitlines() if l.startswith(f"  {status:<5} ")]


class ReadPack(Project):
    def test_v3_lists_the_files(self):
        self.assertEqual(ce.read_pack(self.pack(WHOLE, version=3)), set(WHOLE))

    def test_v2_lists_the_files_and_drops_the_res_prefix(self):
        self.assertEqual(ce.read_pack(self.pack(WHOLE, version=2, res_prefix=True)), set(WHOLE))

    def test_a_pack_embedded_at_the_end_of_an_executable(self):
        for version in (2, 3):
            pack = build_pack(WHOLE, version=version)
            exe = os.path.join(self.tmp, f"game{version}.exe")
            write(exe, b"MZ" + b"\x90" * 301 + pack + struct.pack("<Q", len(pack)) + b"GDPC")
            self.assertEqual(ce.read_pack(exe), set(WHOLE))

    def test_a_file_that_is_no_pack_is_refused(self):
        junk = os.path.join(self.tmp, "junk.bin")
        write(junk, b"not a pack at all, only bytes")
        with self.assertRaises(ValueError):
            ce.read_pack(junk)

    def test_an_empty_pack(self):
        self.assertEqual(ce.read_pack(self.pack([])), set())


class InPack(unittest.TestCase):
    FILES = {"ui/w.gdc", "ui/w.gd.remap", "assets/a.png.import", "data/index.json", "scenes/s.tscn.remap"}

    def test_a_path_is_there_as_itself_imported_remapped_or_compiled(self):
        for rel in ("data/index.json", "assets/a.png", "scenes/s.tscn", "ui/w.gd"):
            self.assertTrue(ce.in_pack(rel, self.FILES), rel)

    def test_a_path_the_pack_lacks(self):
        for rel in ("data/missing.json", "store/x.png", "Assets/a.png", "ui/other.gd"):
            self.assertFalse(ce.in_pack(rel, self.FILES), rel)


class References(Project):
    def test_a_script_names_literals_joins_and_patterns_but_not_comments(self):
        self.assertEqual(ce.references("main.gd"), {
            "res://assets/icon.png", "res://data", "res://data/levels.json",
            "res://assets/flags/flag_%s.svg", "res://data/theme.json"})

    def test_a_json_file_names_media_beside_it(self):
        write(os.path.join(self.proj, "data", "music", "index.json"), json.dumps(
            {"tracks": [{"file": "menu.ogg", "title": "Menu Theme.ogg"}, {"file": "../shared/hit.wav"}],
             "url": "https://example.com/a.png", "count": 3}))
        self.assertEqual(ce.references("data/music/index.json"),
                         {"res://data/music/menu.ogg", "res://data/shared/hit.wav"})

    def test_a_json_file_that_does_not_parse_names_nothing(self):
        write(os.path.join(self.proj, "data", "broken.json"), '{"file": "a.png"')
        self.assertEqual(ce.references("data/broken.json"), set())

    def test_project_godot_names_its_main_scene(self):
        write(os.path.join(self.proj, "project.godot"), 'run/main_scene="res://scenes/main.tscn"\n')
        self.assertEqual(ce.references("project.godot"), {"res://scenes/main.tscn"})

    def test_shipped_sources_are_the_text_files_in_the_pack(self):
        write(os.path.join(self.proj, "tools", "dev.gd"), 'const X := "res://nowhere.png"\n')
        write(os.path.join(self.proj, "store", ".gdignore"), "")
        write(os.path.join(self.proj, "store", "page.json"), "{}")
        write(os.path.join(self.proj, "addons", "project_gates", "asset_check.gd"), 'const X := "res://assets"\n')
        got = sorted(ce.shipped_sources(set(WHOLE) | {"store/page.json", "addons/project_gates/asset_check.gdc"}))
        self.assertEqual(got, ["data/levels.json", "data/theme.json", "main.gd", "project.godot"])


class Presets(Project):
    def test_names_in_file_order(self):
        self.assertEqual(ce.preset_names(), ["Linux", "Web"])

    def test_exclude_filters(self):
        self.assertEqual(ce.preset_filters("Linux"), ["extras/*", "*.md"])
        self.assertEqual(ce.preset_filters("Web"), [])
        self.assertEqual(ce.preset_filters("No such preset"), [])

    def test_why_a_path_is_missing(self):
        write(os.path.join(self.proj, "store", ".gdignore"), "")
        write(os.path.join(self.proj, "store", "art", "banner.png"), b"png")
        write(os.path.join(self.proj, "extras", "bonus.png"), b"png")
        excludes = ce.preset_filters("Linux")
        self.assertEqual(ce.why_missing("store/art/banner.png", excludes), "store/ has a .gdignore")
        self.assertEqual(ce.why_missing("extras/bonus.png", excludes), "excluded by the preset's 'extras/*'")
        self.assertEqual(ce.why_missing("assets/never_made.png", excludes), "not on disk either")
        self.assertEqual(ce.why_missing("data/levels.json", excludes), "not a resource Godot imports, and not in include_filter")

    def test_settings_come_from_the_export_section(self):
        self.assertEqual(ce.settings(), {})
        write(os.path.join(self.proj, "project_gates.json"), '{"export": {"presets": ["Web"]}, "assets": {}}')
        self.assertEqual(ce.settings(), {"presets": ["Web"]})
        write(os.path.join(self.proj, "tests", "project_gates.json"), '{"export": {"presets": ["Linux"]}}')
        self.assertEqual(ce.settings(), {"presets": ["Linux"]}, "tests/project_gates.json is read first")
        write(os.path.join(self.proj, "tests", "project_gates.json"), "[1, 2")
        self.assertEqual(ce.settings(), {})


class CheckPack(Project):
    """check_pack itself: what it counts as a failure."""

    def check(self, files, excludes=(), cfg=None):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ce.check_pack("pack", set(files), list(excludes), cfg)
        return ce.FAILS, out.getvalue()

    def test_a_whole_pack_passes(self):
        fails, out = self.check(WHOLE)
        self.assertEqual(fails, 0, out)
        self.assertIn("every path the shipped project names is in the pack", out)

    def test_a_path_missing_from_the_pack_fails_by_name(self):
        fails, out = self.check([f for f in WHOLE if f != "data/levels.json"])
        self.assertEqual(fails, 1, out)
        self.assertIn("FAIL  pack           res://data/levels.json is not in the pack "
                      "(not a resource Godot imports, and not in include_filter); named by main.gd", out)

    def test_a_built_name_must_have_every_file_it_can_name(self):
        fails, out = self.check([f for f in WHOLE if f != "assets/flags/flag_b.svg.import"])
        self.assertEqual(fails, 1, out)
        self.assertIn("res://assets/flags/flag_b.svg is not in the pack", out)

    def test_a_folder_with_nothing_in_the_pack_fails(self):
        fails, out = self.check([f for f in WHOLE if not f.startswith("assets/flags/")])
        self.assertEqual(fails, 1, out)
        self.assertIn("res://assets/flags/flag_%s.svg is not in the pack", out)

    def test_a_folder_named_without_its_slash_needs_its_files(self):
        fails, out = self.check([f for f in WHOLE if not f.startswith("data/")] + ["data/levels.json"])
        self.assertEqual(fails, 1, out)
        self.assertIn("res://data/theme.json is not in the pack", out)

    def test_a_json_file_in_the_pack_is_scanned_for_the_media_it_names(self):
        write(os.path.join(self.proj, "data", "levels.json"), '{"levels": [{"music": "tune.ogg"}]}')
        fails, out = self.check(WHOLE)
        self.assertEqual(fails, 1, out)
        self.assertIn("res://data/tune.ogg is not in the pack (not on disk either); named by data/levels.json", out)

    def test_allow_missing_turns_a_failure_into_a_note(self):
        files = [f for f in WHOLE if f != "data/levels.json"]
        fails, out = self.check(files, cfg={"allow_missing": ["res://data/lev*"]})
        self.assertEqual(fails, 0, out)
        self.assertIn("note  pack           res://data/levels.json is not in the pack", out)
        self.assertIn("allowed by export.allow_missing", out)

    def test_an_excluded_path_only_data_names_fails_unless_the_project_says_it_is_a_note(self):
        write(os.path.join(self.proj, "data", "levels.json"), '{"fonts": ["../extras/big.ttf"]}')
        write(os.path.join(self.proj, "extras", "big.ttf"), b"ttf")
        fails, out = self.check(WHOLE, excludes=["extras/*"])
        self.assertEqual(fails, 1, out)
        self.assertIn("res://extras/big.ttf is not in the pack (excluded by the preset's 'extras/*')", out)
        ce.FAILS = 0
        fails, out = self.check(WHOLE, excludes=["extras/*"], cfg={"note_excluded_data_refs": True})
        self.assertEqual(fails, 0, out)
        self.assertIn("note  pack           res://extras/big.ttf left out on purpose", out)

    def test_an_excluded_path_a_script_names_always_fails(self):
        write(os.path.join(self.proj, "extras", "big.ttf"), b"ttf")
        write(os.path.join(self.proj, "main.gd"), MAIN + '\nconst FONT := "res://extras/big.ttf"\n')
        fails, out = self.check(WHOLE, excludes=["extras/*"], cfg={"note_excluded_data_refs": True})
        self.assertEqual(fails, 1, out)


class CommandLine(Project):
    def test_help_prints_the_usage_and_runs_nothing(self):
        code, out = self.run_tool("--help", "--pck", "does-not-exist.pck")
        self.assertEqual(code, 0, out)
        self.assertIn("--selftest", out)
        self.assertNotIn("export-check: PASSED\n", out.split("One line per check")[0])
        self.assertNotIn("files in the pack;", out)

    def test_a_whole_pack_passes(self):
        code, out = self.run_tool("--project", self.proj, "--pck", self.pack(WHOLE))
        self.assertEqual(code, 0, out)
        self.assertEqual(out.strip().splitlines()[-1], "export-check: PASSED")
        self.assertEqual(self.lines(out, "FAIL"), [])

    def test_a_pack_that_lacks_a_named_path_fails(self):
        code, out = self.run_tool("--project", self.proj, "--pck", self.pack([f for f in WHOLE if f != "assets/icon.png.import"]))
        self.assertEqual(code, 1, out)
        self.assertEqual(out.strip().splitlines()[-1], "export-check: FAILED")
        self.assertEqual(len(self.lines(out, "FAIL")), 1, out)
        self.assertIn("res://assets/icon.png is not in the pack", out)

    def test_the_project_is_the_current_folder_when_it_holds_one(self):
        code, out = self.run_tool("--pck", self.pack(WHOLE), cwd=self.proj)
        self.assertEqual(code, 0, out)

    def test_the_filters_preset_explains_a_missing_path(self):
        write(os.path.join(self.proj, "extras", "bonus.png"), b"png")
        write(os.path.join(self.proj, "main.gd"), MAIN + '\nconst BONUS := "res://extras/bonus.png"\n')
        pack = self.pack(WHOLE)
        code, out = self.run_tool("--project", self.proj, "--pck", pack)
        self.assertEqual(code, 1, out)
        self.assertIn("(excluded by the preset's 'extras/*')", out)
        code, out = self.run_tool("--project", self.proj, "--pck", pack, "--filters", "Web")
        self.assertEqual(code, 1, out)
        self.assertIn("(not a resource Godot imports, and not in include_filter)", out)

    def test_two_packs_must_hold_the_same_files(self):
        a = self.pack(WHOLE, name="one.pck")
        b = self.pack(WHOLE, name="two.pck", version=2)
        code, out = self.run_tool("--project", self.proj, "--pck", a, "--pck", b)
        self.assertEqual(code, 0, out)
        self.assertIn("the one.pck and two.pck packs hold the same 8 files", out)
        c = self.pack(WHOLE + ["extra.txt"], name="three.pck")
        code, out = self.run_tool("--project", self.proj, "--pck", a, "--pck", c)
        self.assertEqual(code, 1, out)
        self.assertIn("the packs differ: only one.pck [], only three.pck ['extra.txt']", out)

    def test_it_cannot_run_without_a_project(self):
        empty = os.path.join(self.tmp, "empty")
        os.makedirs(empty)
        code, out = self.run_tool("--project", empty, "--pck", self.pack(WHOLE))
        self.assertEqual(code, 2, out)
        self.assertIn("no project.godot found", out)

    def test_it_cannot_run_with_nothing_to_check(self):
        os.remove(os.path.join(self.proj, "export_presets.cfg"))
        code, out = self.run_tool("--project", self.proj)
        self.assertEqual(code, 2, out)
        self.assertIn("no preset to export", out)


if __name__ == "__main__":
    unittest.main()
