# Project Gates for Godot 4

Headless checks that fail a build before a player finds the fault: every script compiles, every
file is where the code looks for it with exactly that spelling, and every path the code names is
inside the exported pack. One command runs them all, locally or in CI.

## The problem

Three kinds of fault pass every test you run from the editor and still reach players.

**It works in the editor and is missing in the export.** A project run from source finds every
file on disk. An export holds only what the preset lets into the pack: imported resources, plus
whatever `include_filter` names, minus `exclude_filter` and every folder with a `.gdignore`. A
`load()` of a text file nobody added to `include_filter` works on your machine for ever and
returns null in the shipped build.

**The disk forgives a wrong capital, and the build does not.** Windows and macOS ignore case in
file names. Linux, Android, the web and the inside of a Godot pack do not. If the folder is
`assets/` and one script asks for `res://Assets/icon.svg`, the editor, the tests and a desktop run
all find the file, and the phone build shows a blank where the icon should be. You cannot catch
this by asking whether the file exists, because the forgiving disk says yes to either spelling.

**A script nobody opened does not compile.** Tests load the scripts they test. A type error in a
screen no test opens (for instance a `:=` whose value comes out of a Dictionary, which Godot
refuses to infer a type from) is found by the first player who opens that screen.

A fourth, smaller one: a test that hits a script error stops where it was, its remaining checks
never run, nothing is counted as failed, and the summary says PASS.

## What each gate catches

The output lines below were printed by the gates run against the fixture projects in
`tests/fixtures/projects/`, which plant each fault on purpose (Godot's backtraces are cut).

### 1. Compile check

Loads every `.gd` in the project (not only the ones your tests touch) and asks Godot whether it
can be instantiated. It adds no rules of its own: it fails on whatever your Godot version and your
project's GDScript settings refuse to compile. A loosely typed line such as `var n := d["n"]`:

```
SCRIPT ERROR: Parse Error: Cannot infer the type of "n" variable because the value doesn't have a set type.
   at: GDScript::reload (res://scripts/loose.gd:6)
  FAIL  res://scripts/loose.gd does not compile
  FAIL  every script compiles (10)
```

### 2. Asset check

Reads every `res://` path written in your scripts, scenes, resources, `project.godot` and
`export_presets.cfg`, and compares each part of each path against the folder's real listing, so a
wrong capital fails on any disk:

```
  FAIL  res://main.gd names res://Assets/icon.svg, which is not on disk with that case
```

An output folder (`logs/`, `builds/`) at the project root with no `.gdignore`, which means Godot
imports every screenshot and build in it and exports them with the game:

```
  FAIL  res://logs holds output (screenshots, exports) and has no .gdignore: Godot imports all of it
```

It also reports these:

```
  FAIL  res://ProjectSettings is a Unity folder Godot would import and export; move it out
  FAIL  res://assets/icon.svg.meta is a Unity .meta file
  FAIL  res://assets/missing.svg is missing (or not with that case)
  FAIL  res://assets/art/Hero.svg is not lower case
  FAIL  res://assets/notes.dat has no import: Godot never imported it, so it does not ship
  FAIL  res://assets/gone.svg.import is left over: its source is gone
  FAIL  res://assets/broken.png does not load
```

In order: folders and `.meta` files left over from a project that began in Unity; a file you
listed as needed (one that no `res://` string names, because the code finds it by an id); a
capital letter in a folder you declared lower-case only; a file under your asset folders that
Godot has no importer for; an `.import` whose source file was deleted; and an imported file that
fails to load. You can add rules of your own in a small script (see Configuration, `extra`).

### 3. Test layers

A small test runner with no framework to install. A layer is a script in `tests/layers/` that
extends `GateTestLayer`:

```gdscript
extends GateTestLayer

func _init() -> void:
	layer_name = "unit"

func run() -> void:
	section("sums")
	eq(2 + 2, 4, "two and two")
```

A failed check:

```
    FAIL  [sums] two and two: 4, expected 5
  FAIL  failing: 1 passed, 1 failed (0.0 s)
FAIL  2 checks, 1 failed (0.0 s)
```

A layer that hits a script error part-way is reported as passing by the runner, so the wrapper
scripts read the output as well as the exit code and fail the run:

```
SCRIPT ERROR: Cannot call method 'queue_free' on a null value.
   at: run (res://tests/layers/errors.gd:14)
  PASS  errors: 1 passed, 0 failed (0.0 s)
PASS  1 checks, 0 failed (0.1 s)
FAIL  a script error stopped a layer part-way (above); its later checks never ran
```

`run()` may `await`. The base class gives a layer `check`, `eq`, `near`, `note`, `section`,
`frames(n)`, `ticks(n)`, `until(condition, seconds)`, a scratch folder under `user://`,
`write_file`, `write_bytes`, `rm_tree`, synthetic touch, drag and click events, `tap(at)`, and a
WCAG `contrast(a, b)` ratio. A layer with `runs_by_default = false` runs only when named. The
runner is optional: set `RUNNER` to use your own test runner and keep the other gates.

### 4. Export check

Exports each preset's pack (`--export-pack`: no export templates are needed), reads the list of
files out of the pack, and checks that every path the shipped code names is in it. The tool reads
Godot's pack format itself, so it can also check a `.pck` you already built, or an executable with
the pack embedded.

```
  ok    Linux          21 files in the pack; 4 paths named by 2 shipped sources
  FAIL  Linux          res://data/words.txt is not in the pack (not a resource Godot imports, and not in include_filter); named by main.gd
  FAIL  Linux          res://extras/bonus.svg is not in the pack (excluded by the preset's 'extras/*'); named by main.gd
  FAIL  Linux          res://store/banner.svg is not in the pack (store/ has a .gdignore); named by main.gd
export-check: FAILED
```

Each failure says why when the reason is plain. What counts as a named path:

- every `res://` string in a shipped script, scene, resource, `.cfg`, shader or `project.godot`
  (comment lines in scripts are skipped);
- `CONST.path_join("fonts/x.ttf")` where `CONST` is a `res://` constant in the same file;
- a path that ends in `/`, names a folder, or holds a `%s` or `%d` (a name a script builds):
  the folder must have something in the pack, and every file on disk the pattern can name must
  be in it;
- in a shipped JSON file, every string value that looks like a media file name, taken relative
  to the JSON file's folder.

It can also require that two presets' packs hold the same files (see `same_files`).

## Install

Copy two folders into your project:

- `addons/project_gates/` holds the GDScript gates. There is no editor plugin to enable.
- `tools/` holds `gates.sh`, `gates.ps1` and `check_export.py`. Keep the three together; they can
  live in any folder inside the project.

Requirements: a Godot 4 editor binary (the gates run it headless; an export template cannot
import or export), and Python 3 for the export check only (standard library, nothing to install).
`gates.sh` needs bash (on Windows, Git Bash); `gates.ps1` runs on Windows PowerShell 5.1 and
PowerShell 7. Everything here is tested on Godot 4.6.2 and no other version.

Keep the gates out of your shipped game by adding them to each preset's exclude filter, for
example `exclude_filter="addons/project_gates/*, tests/*"`.

## Usage

From the project's folder:

```sh
GODOT=/path/to/godot tools/gates.sh
```

```powershell
$env:GODOT = 'C:\path\to\godot.exe'; tools\gates.ps1
```

Godot is taken from the `GODOT` environment variable, or `godot` (then `godot4`) on `PATH`. The
project is the current folder if it holds a `project.godot`, otherwise the first folder above the
script that does; `PROJ` overrides it.

The command imports the project (with a time limit and a second try, because the first import of
a fresh checkout can hang), then runs the compile check, the asset check and the test layers, and
then the export check if the project has an `export_presets.cfg`. It stops at the first gate that
fails.

| Command | What it does |
|---|---|
| `tools/gates.sh` | Every gate, every default layer. |
| `tools/gates.sh unit rules` | The same, with only those layers (a group name works too). Words after a layer's name are passed to it as `args`. |
| `tools/gates.sh --no-assets` | Skips the asset check. |
| `tools/gates.sh --no-export` | Skips the export check. |
| `tools/gates.sh --help` | Prints the usage. Nothing is run. |

`gates.ps1` takes the same words. Other environment variables: `PYTHON` (the Python 3 to use),
`RUNNER` (your own runner script, such as `res://tests/run.gd`, in place of the layers),
`RUNNER_ARGS` (Godot flags for that run, such as `--fixed-fps 60`), `IMPORT_TIMEOUT` (seconds,
default 180) and `IMPORT_TRIES` (default 2).

Each gate also runs alone:

```sh
godot --headless --path . --import
godot --headless --path . --script res://addons/project_gates/check_scripts.gd
godot --headless --path . --script res://addons/project_gates/check_assets.gd
godot --headless --path . --script res://addons/project_gates/run_tests.gd -- unit
python3 tools/check_export.py                    # export every preset's pack and check it
python3 tools/check_export.py --preset "Web"     # one preset
python3 tools/check_export.py --pck build/game.pck
python3 tools/check_export.py --selftest         # take a file out of a real pack; it must be caught
```

Run the import first. Without it Godot has not registered the `class_name` scripts, and nothing
compiles.

### GitHub Actions

```yaml
jobs:
  gates:
    runs-on: ubuntu-latest
    timeout-minutes: 20
    env:
      GODOT_VERSION: 4.6.2-stable
    steps:
      - uses: actions/checkout@v4
      - name: Download Godot
        run: |
          curl -fsSL -o godot.zip "https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip"
          unzip -q godot.zip -d "$RUNNER_TEMP/godot"
          mv "$RUNNER_TEMP/godot/Godot_v${GODOT_VERSION}_linux.x86_64" "$RUNNER_TEMP/godot/godot"
          chmod +x "$RUNNER_TEMP/godot/godot"
          echo "GODOT=$RUNNER_TEMP/godot/godot" >> "$GITHUB_ENV"
      - name: Gates
        run: tools/gates.sh
```

A Linux runner has a case-sensitive disk, but the asset check does not depend on that: it gives
the same answer on a developer's Windows or macOS machine before the push.

## Configuration

Every setting is optional. The gates read `tests/project_gates.json`, or `project_gates.json` in
the project root if the first is not there.

```json
{
  "scripts": {"dirs": ["res://"], "skip": ["res://third_party"]},
  "assets": {
    "needed": ["res://assets/icon.png"],
    "lower_case_dirs": ["res://assets/art"],
    "load_dirs": ["res://assets"],
    "extra": "res://tests/asset_rules.gd"
  },
  "layers": {
    "groups": {"quick": ["unit", "rules"]},
    "before_each": "res://tests/reset.gd"
  },
  "export": {
    "presets": ["Windows Desktop", "Linux"],
    "same_files": [["Windows Desktop", "Linux"]],
    "allow_missing": ["res://fonts/unused_*"]
  }
}
```

| Key | Default | Meaning |
|---|---|---|
| `scripts.dirs` | `["res://"]` | Folders whose scripts must compile, searched recursively. |
| `scripts.skip` | `[]` | Path prefixes left out of the compile check. |
| `assets.sources` | `["res://"]` | Folders whose `.gd`, `.tscn` and `.tres` files are scanned for `res://` paths. |
| `assets.root_files` | `project.godot`, `export_presets.cfg` | Single files scanned as well. |
| `assets.output_dirs` | `logs`, `Logs`, `builds` | Root folders that must carry a `.gdignore` if they exist. |
| `assets.unity_dirs` | `Library`, `ProjectSettings`, `UserSettings`, `Packages`, `Temp`, `obj`, `Assets`, `Tools`, `Builds`, `Logs` | Root folders reported as leftovers. Set it to `[]` if your project was never a Unity project, or uses a capitalised `Assets/` on purpose. |
| `assets.needed` | `[]` | Files that must exist with exactly this case. |
| `assets.lower_case_dirs` | `[]` | Folders whose file names must be lower case. Not recursive. |
| `assets.load_dirs` | `["res://assets"]` | Folders where every file must have an import and every import must load. |
| `assets.load_skip_ext` | `json`, `txt`, `md`, `cfg`, `gdignore` | Extensions in those folders that need no import. |
| `assets.skip` | `[]` | Path prefixes left out of every asset check. |
| `assets.extra` | none | A script with `static func check(c: GateAssetCheck) -> void` holding the project's own rules. It calls `c.fail("...")` for each fault. |
| `layers.dirs` | `["res://tests/layers"]` | Folders holding the test layers. |
| `layers.groups` | `{}` | Names that stand for a list of layers. |
| `layers.before_each` | none | A script with `static func before_layer(layer_name: String) -> void`, called before every layer to put the world back. |
| `export.presets` | every preset in `export_presets.cfg` | The presets the export check exports. |
| `export.same_files` | `[["macOS", "Windows Desktop"]]` | Groups of presets whose packs must hold the same files. A group is checked when all its presets were exported. |
| `export.allow_missing` | `[]` | Patterns (`*` and `?`) of `res://` paths that may be absent from the pack. They are printed as notes. |
| `export.note_excluded_data_refs` | `false` | When true, a path the preset's `exclude_filter` leaves out and only JSON files mention is a note, not a failure. |

All the checks skip folders that hold a `.gdignore`, folders that hold another `project.godot`,
and folders whose name starts with a dot. The path scans also skip `addons/project_gates/`
itself, whose `res://` strings are defaults and examples.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Every gate that ran passed. |
| 1 | A gate failed: a script does not compile, an asset fault, a failed check, a script error during the layers, or a path missing from a pack. |
| 2 | It could not run: no Godot, no `project.godot`, no Python 3 for the export check, no preset to export, or a layer name that matches nothing. |

Run alone, `check_scripts.gd` and `check_assets.gd` exit 0 or 1, `run_tests.gd` exits 0, 1 or 2,
and `check_export.py` exits 0, 1 or 2. The export check ends with `export-check: PASSED` or
`export-check: FAILED`.

## Limits

- **The path scans read text.** They see `res://` strings written out in a file. A path glued
  together at run time from pieces is not seen, except for the forms listed under the export
  check. References by `uid://` are not checked.
- **The compile check is Godot's own compiler.** Something Godot only warns about passes, unless
  your project settings turn that warning into an error. A script that is running cannot be
  reloaded, so the gate's own scripts are skipped.
- **The asset check's defaults are opinionated.** A root folder named `Assets`, `Tools`, `Builds`
  or `Logs` fails until you change `assets.unity_dirs`. A text match is all the path scan does, so
  a quoted `res://` string in a comment is checked like any other.
- **A wrong-case reference inside an imported or binary resource is not seen.** Only `.gd`,
  `.tscn`, `.tres` and the root files are scanned.
- **The script-error check is a text search and lives in the wrapper scripts.** `run_tests.gd`
  alone exits 0 after a script error. A test that prints the words `SCRIPT ERROR` on purpose fails
  the run.
- **The export check reads the pack's file list, not its contents.** It supports pack format
  versions 2 and 3, which is what Godot 4 writes, and it cannot read a pack whose directory is
  encrypted. A preset that Godot cannot export on the machine (a platform that needs an SDK or a
  keystore) is reported as a failed export; name the presets to check in `export.presets`.
- **Scripts in the pack are matched by name.** A path is in the pack as itself, as `path.import`,
  `path.remap`, or `.gdc` for a script.
- **`gates.ps1` prints a step's output when the step ends**, with its error output after its
  standard output, so a script error is not shown beside the check that caused it. `gates.sh`
  streams the output in order.
- **On Windows, an import that is stopped for running too long can leave a Godot process
  behind**, because the console build starts the real one as a child.
- **Tested on Godot 4.6.2 only.**

## Running this repository's tests

```sh
GODOT=/path/to/godot tools/gates.sh
GODOT=/path/to/godot python3 -m unittest discover -s tests -v
```

The first command puts this repository through its own gates: the layers in `tests/layers/` test
the configuration reader, the layer helpers, the script walk and the asset check in the running
Godot. The second runs the pack reader against packs built by hand, byte by byte
(`tests/test_check_export.py`, which needs no Godot), and then copies the three fixture projects
to a temp folder, imports them, exports their packs, and runs every gate and both wrapper scripts
against them, checking the exit code and the printed line for each planted fault
(`tests/test_gates.py`, skipped when no Godot is found). The same two commands are the GitHub
Actions workflow in `.github/workflows/tests.yml`.

## Licence

MIT; see `LICENSE`.

Godot and Unity are trademarks of their respective owners, used here only to say what the tool
works with; this project is not affiliated with or endorsed by either.
