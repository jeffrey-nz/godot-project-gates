"""Every gate, run by a real Godot against small projects with a fault planted in each.

    GODOT=/path/to/godot python3 -m unittest discover -s tests -v

The projects are tests/fixtures/projects/: `clean` (nothing wrong), `faulty` (a loosely typed
line, a wrong-case path, an output folder with no .gdignore, and more) and `export_fault` (paths
that are on disk and not in the exported pack). Each is copied to a temp folder with the add-on
beside it, imported, and checked through the same commands a project would use, so what is tested
is the exit code and the printed line. The packs are exported by the Godot under test.

Skipped when there is no Godot (GODOT, or `godot` / `godot4` on PATH).
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
FIXTURES = os.path.join(HERE, "fixtures", "projects")
ADDON = "res://addons/project_gates"
GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")
IMPORT_TIMEOUT = int(os.environ.get("IMPORT_TIMEOUT", "180"))


def find_bash():
    bash = shutil.which("bash")
    if os.name == "nt":
        # Windows' own bash.exe starts a Linux subsystem, which cannot run a Windows Godot by path.
        if bash and "system32" in bash.lower():
            bash = None
        if not bash:
            guess = os.path.join(os.environ.get("ProgramFiles", ""), "Git", "bin", "bash.exe")
            bash = guess if os.path.isfile(guess) else None
    return bash


BASH = find_bash()
POWERSHELL = shutil.which("pwsh") or shutil.which("powershell")


def run(cmd, env=None, cwd=None, timeout=300):
    full = dict(os.environ)
    full.update(env or {})
    r = subprocess.run(cmd, cwd=cwd, env=full, stdin=subprocess.DEVNULL, capture_output=True,
                       text=True, encoding="utf-8", errors="replace", timeout=timeout)
    return r.returncode, r.stdout + r.stderr


TMP = ""
PROJ = {}


def import_project(proj):
    # The first import of a fresh project can hang: a time limit, and a second try.
    for _ in range(2):
        try:
            subprocess.run([GODOT, "--headless", "--path", proj, "--import"], stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=IMPORT_TIMEOUT)
            return
        except subprocess.TimeoutExpired:
            continue
    raise RuntimeError(f"the import of {proj} did not finish in {IMPORT_TIMEOUT} s, twice")


def setUpModule():
    global TMP
    if not GODOT:
        return
    TMP = tempfile.mkdtemp(prefix="project-gates-test-")
    for name in ("clean", "faulty", "export_fault"):
        dest = os.path.join(TMP, name)
        shutil.copytree(os.path.join(FIXTURES, name), dest)
        shutil.copytree(os.path.join(REPO, "addons", "project_gates"), os.path.join(dest, "addons", "project_gates"))
        PROJ[name] = dest
        import_project(dest)


def tearDownModule():
    if TMP:
        shutil.rmtree(TMP, ignore_errors=True)


@unittest.skipUnless(GODOT, "no Godot: set GODOT=/path/to/godot")
class Gates(unittest.TestCase):
    def setUp(self):
        self.tmp = TMP
        self.proj = PROJ

    def godot(self, project, script, *words):
        cmd = [GODOT, "--headless", "--path", self.proj[project], "--script", f"{ADDON}/{script}"]
        if words:
            cmd += ["--", *words]
        return run(cmd)

    def fails(self, out):
        return [l.strip()[6:] for l in out.splitlines() if l.strip().startswith("FAIL  ")]


class CompileGate(Gates):
    def test_a_project_whose_scripts_all_compile_passes(self):
        code, out = self.godot("clean", "check_scripts.gd")
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"  PASS  every script compiles \(\d+\)")
        self.assertEqual(self.fails(out), [])

    def test_a_loosely_typed_line_fails_and_is_named(self):
        code, out = self.godot("faulty", "check_scripts.gd")
        self.assertEqual(code, 1, out)
        self.assertEqual(self.fails(out), ["res://scripts/loose.gd does not compile", "every script compiles (%d)" % self.count(out)])
        self.assertIn("res://scripts/loose.gd", out)
        self.assertNotIn("fine.gd does not compile", out)

    def count(self, out):
        return int(re.search(r"every script compiles \((\d+)\)", out).group(1))

    def test_skip_leaves_a_folder_out(self):
        proj = self.proj["faulty"]
        config = os.path.join(proj, "project_gates.json")
        with open(config, encoding="utf-8") as f:
            before = f.read()
        try:
            with open(config, "w", encoding="utf-8") as f:
                f.write('{"scripts": {"skip": ["res://scripts"]}}')
            code, out = self.godot("faulty", "check_scripts.gd")
            self.assertEqual(code, 0, out)
        finally:
            with open(config, "w", encoding="utf-8", newline="\n") as f:
                f.write(before)

    def test_help_runs_nothing(self):
        code, out = self.godot("faulty", "check_scripts.gd", "--help")
        self.assertEqual(code, 0, out)
        self.assertIn("check_scripts: every .gd compiles", out)
        self.assertNotIn("does not compile", out)


class AssetGate(Gates):
    def test_a_project_with_its_files_in_place_passes(self):
        code, out = self.godot("clean", "check_assets.gd")
        self.assertEqual(code, 0, out)
        self.assertIn("  PASS  assets", out)
        self.assertIn("3 imported files load", out)
        self.assertIn("the project's own rule ran (2 flags)", out)
        self.assertEqual(self.fails(out), [])

    def test_every_planted_fault_is_named(self):
        code, out = self.godot("faulty", "check_assets.gd")
        self.assertEqual(code, 1, out)
        self.assertEqual(sorted(self.fails(out)), sorted([
            "res://main.gd names res://Assets/icon.svg, which is not on disk with that case",
            "res://logs holds output (screenshots, exports) and has no .gdignore: Godot imports all of it",
            "res://ProjectSettings is a Unity folder Godot would import and export; move it out",
            "res://assets/icon.svg.meta is a Unity .meta file",
            "res://assets/missing.svg is missing (or not with that case)",
            "res://assets/art/Hero.svg is not lower case",
            "res://assets/art/Hero.svg.import is not lower case",
            "res://assets/notes.dat has no import: Godot never imported it, so it does not ship",
            "res://assets/icon.svg.meta has no import: Godot never imported it, so it does not ship",
            "res://assets/gone.svg.import is left over: its source is gone",
            "res://assets/broken.png does not load",
            "the project's own rule: res://assets holds no title card",
            "assets",
        ]), out)

    def test_help_runs_nothing(self):
        code, out = self.godot("faulty", "check_assets.gd", "--help")
        self.assertEqual(code, 0, out)
        self.assertNotIn("FAIL", out)


class TestRunner(Gates):
    def test_default_layers_run_and_pass(self):
        code, out = self.godot("clean", "run_tests.gd")
        self.assertEqual(code, 0, out)
        self.assertIn("  PASS  unit: 2 passed, 0 failed", out)
        self.assertRegex(out, r"(?m)^PASS  2 checks, 0 failed")
        self.assertNotIn("slow", out)
        self.assertNotIn("errors", out)

    def test_a_layer_runs_by_name_with_its_words(self):
        code, out = self.godot("clean", "run_tests.gd", "slow", "unit", "one", "two")
        self.assertEqual(code, 0, out)
        self.assertIn("  PASS  slow: 1 passed, 0 failed", out)
        self.assertIn("words: one,two", out)
        self.assertRegex(out, r"(?m)^PASS  3 checks, 0 failed")

    def test_a_group_stands_for_its_layers(self):
        code, out = self.godot("clean", "run_tests.gd", "quick")
        self.assertEqual(code, 0, out)
        self.assertIn("  PASS  unit: 2 passed, 0 failed", out)

    def test_an_unknown_layer_is_exit_2(self):
        code, out = self.godot("clean", "run_tests.gd", "nosuch")
        self.assertEqual(code, 2, out)
        self.assertIn("FAIL  unknown layer: nosuch", out)

    def test_help_prints_the_usage_and_runs_nothing(self):
        code, out = self.godot("clean", "run_tests.gd", "--help")
        self.assertEqual(code, 0, out)
        self.assertIn("every default layer", out)
        self.assertNotIn("checks,", out)

    def test_a_failed_check_is_exit_1_and_the_layer_carries_on(self):
        code, out = self.godot("faulty", "run_tests.gd", "passing", "failing")
        self.assertEqual(code, 1, out)
        self.assertIn("    FAIL  [sums] two and two: 4, expected 5", out)
        self.assertIn("  FAIL  failing: 1 passed, 1 failed", out)
        self.assertRegex(out, r"(?m)^FAIL  3 checks, 1 failed")

    def test_a_script_error_part_way_still_says_pass(self):
        # The trap the wrappers exist for: the runner alone cannot see it.
        code, out = self.godot("clean", "run_tests.gd", "errors")
        self.assertEqual(code, 0, out)
        self.assertIn("SCRIPT ERROR", out)
        self.assertIn("  PASS  errors: 1 passed, 0 failed", out)
        self.assertNotIn("never reached", out)


class ExportGate(Gates):
    def tool(self, project, *args):
        return run([sys.executable, os.path.join(REPO, "tools", "check_export.py"), "--project", self.proj[project], *args],
                   env={"GODOT": GODOT}, timeout=900)

    def export(self, project, preset):
        pck = os.path.join(self.tmp, f"{project}-{preset.replace(' ', '-')}.pck")
        if not os.path.isfile(pck):
            run([GODOT, "--headless", "--path", self.proj[project], "--export-pack", preset, pck], timeout=600)
        self.assertTrue(os.path.isfile(pck), f"Godot wrote no pack for {preset}")
        return pck

    def test_the_reader_lists_a_pack_godot_exported(self):
        sys.path.insert(0, os.path.join(REPO, "tools"))
        import check_export
        files = check_export.read_pack(self.export("clean", "Linux"))
        for rel in ("main.gd", "assets/icon.svg", "assets/flags/flag_a.svg", "data/levels.json", "data/words.txt"):
            self.assertTrue(check_export.in_pack(rel, files), f"{rel} not found in {sorted(files)}")
        self.assertFalse(check_export.in_pack("logs/run.txt", files))

    def test_every_preset_is_exported_and_passes(self):
        code, out = self.tool("clean")
        self.assertEqual(code, 0, out)
        self.assertIn("ok    Windows Desktop every path the shipped project names is in the pack", out)
        self.assertIn("ok    Linux          every path the shipped project names is in the pack", out)
        self.assertRegex(out, r"ok    same files     the Windows Desktop and Linux packs hold the same \d+ files")
        self.assertEqual(out.strip().splitlines()[-1], "export-check: PASSED")

    def test_paths_missing_from_the_pack_fail_with_why(self):
        code, out = self.tool("export_fault")
        self.assertEqual(code, 1, out)
        fails = [l for l in out.splitlines() if l.startswith("  FAIL ")]
        self.assertEqual(len(fails), 3, out)
        self.assertIn("res://data/words.txt is not in the pack (not a resource Godot imports, and not in include_filter); named by main.gd", out)
        self.assertIn("res://store/banner.svg is not in the pack (store/ has a .gdignore); named by main.gd", out)
        self.assertIn("res://extras/bonus.svg is not in the pack (excluded by the preset's 'extras/*'); named by main.gd", out)
        self.assertNotIn("res://assets/icon.svg is not", out)
        self.assertEqual(out.strip().splitlines()[-1], "export-check: FAILED")

    def test_a_pack_already_made_is_checked_the_same(self):
        code, out = self.tool("export_fault", "--pck", self.export("export_fault", "Linux"))
        self.assertEqual(code, 1, out)
        self.assertEqual(len([l for l in out.splitlines() if l.startswith("  FAIL ")]), 3, out)

    def test_the_selftest_takes_a_file_out_of_a_real_pack_and_is_caught(self):
        code, out = self.tool("clean", "--selftest")
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"ok    selftest       the pack without \S+ is caught")


class Wrappers(Gates):
    """tools/gates.sh and tools/gates.ps1: every gate in one command."""

    def wrapper(self, kind, project, *words, env=None):
        if kind == "sh":
            if not BASH:
                self.skipTest("no bash")
            cmd = [BASH, os.path.join(REPO, "tools", "gates.sh").replace("\\", "/"), *words]
        else:
            if not POWERSHELL:
                self.skipTest("no PowerShell")
            cmd = [POWERSHELL, "-NoProfile"] + (["-ExecutionPolicy", "Bypass"] if os.name == "nt" else [])
            cmd += ["-File", os.path.join(REPO, "tools", "gates.ps1"), *words]
        full = {"GODOT": GODOT, "PROJ": self.proj[project], "PYTHON": sys.executable}
        full.update(env or {})
        return run(cmd, env=full, cwd=self.tmp, timeout=900)

    def both(self):
        return ("sh", "ps1")

    def test_a_clean_project_passes_every_gate(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "clean")
                self.assertEqual(code, 0, out)
                self.assertIn("PASS  every script compiles", out)
                self.assertIn("PASS  assets", out)
                self.assertIn("PASS  unit: 2 passed, 0 failed", out)
                self.assertIn("export-check: PASSED", out)

    def test_a_script_error_part_way_fails_the_run(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "clean", "--no-export", "errors")
                self.assertEqual(code, 1, out)
                self.assertIn("PASS  errors: 1 passed, 0 failed", out)
                self.assertIn("FAIL  a script error stopped a layer part-way", out)
                self.assertNotIn("export-check", out)

    def test_a_script_that_does_not_compile_stops_the_run(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "faulty")
                self.assertEqual(code, 1, out)
                self.assertIn("FAIL  res://scripts/loose.gd does not compile", out)
                self.assertNotIn("PASS  assets", out)
                self.assertNotIn("checks,", out)

    def test_an_export_fault_fails_the_run_and_no_export_skips_it(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "export_fault")
                self.assertEqual(code, 1, out)
                self.assertIn("export-check: FAILED", out)
                code, out = self.wrapper(kind, "export_fault", "--no-export")
                self.assertEqual(code, 0, out)

    def test_an_unknown_layer_is_exit_2(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "clean", "--no-export", "nosuch")
                self.assertEqual(code, 2, out)

    def test_help_runs_nothing(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "faulty", "--help")
                self.assertEqual(code, 0, out)
                self.assertIn("every gate, every default layer", out)
                self.assertNotIn("Godot Engine", out)
                self.assertNotIn("PASS  ", out)

    @unittest.skipIf(shutil.which("godot") or shutil.which("godot4"), "a Godot is on PATH, so one is always found")
    def test_no_godot_is_exit_2(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "clean", env={"GODOT": ""})
                self.assertEqual(code, 2, out)
                self.assertIn("no Godot found", out)

    def test_no_project_is_exit_2(self):
        for kind in self.both():
            with self.subTest(kind):
                code, out = self.wrapper(kind, "clean", env={"PROJ": os.path.join(self.tmp, "nowhere")})
                self.assertEqual(code, 2, out)
                self.assertIn("no project.godot found", out)


if __name__ == "__main__":
    unittest.main()
