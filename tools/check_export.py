#!/usr/bin/env python3
"""Every path the shipped project names is in the pack the export makes.

    python3 tools/check_export.py                  export each preset's pack and check it
    python3 tools/check_export.py --preset NAME    one preset ("Windows Desktop", "Web", ...); repeatable
    python3 tools/check_export.py --pck FILE       a pack already made (.pck, or an executable with it
                                                   embedded); two of them must hold the same files
    python3 tools/check_export.py --filters NAME   with --pck: the preset whose exclude_filter explains
                                                   a missing path (default: the first preset)
    python3 tools/check_export.py --project DIR    the project (default: the current folder if it holds
                                                   a project.godot, else the first one above this script)
    python3 tools/check_export.py --selftest       prove it fails: a path the pack lacks is caught
    python3 tools/check_export.py -h | --help      this text; nothing is run

A project run from source finds every file on disk; an export finds only what the preset's filters
(export_presets.cfg: all_resources, include_filter for the files Godot does not import, such as a
text file, and exclude_filter) and the .gdignore'd folders let into the pack. A load() of anything
else works in every test and fails on a player's machine. This exports each preset's pack
(--export-pack: the pack only, no templates, a few seconds), lists it (Godot's pack format, read
here), and scans every SHIPPED text source (scripts, scenes, resources, JSON, cfg, project.godot:
those whose path is in the pack, less this add-on's own folder) for the paths it names:
  - every res:// literal ("res://ui/w.gd", ext_resource paths, the main scene, autoloads), and
    CONST.path_join("fonts/x.ttf") where CONST is a res:// constant of the same file;
  - a literal that ends in "/" or holds a %s (a folder a script builds names in:
    DIR + key + ".svg") must have at least one file under it in the pack;
  - in a shipped JSON file, every string value that looks like a media file name, relative to the
    JSON file's folder.
A path is in the pack as itself, as path.import (imported resources), path.remap or .gdc (scenes
and scripts). Each missing one FAILS, with why when it is plain (an excluded or .gdignore'd folder).

Settings: the "export" section of tests/project_gates.json or project_gates.json, every key optional:
    "presets":                   the presets to export (default: every preset in export_presets.cfg)
    "same_files":                groups of presets whose packs must hold the same files
                                 (default: [["macOS", "Windows Desktop"]], checked when both ran)
    "allow_missing":             patterns ("res://fonts/*") of paths that may be absent: a note, not a failure
    "note_excluded_data_refs":   true = a path the preset's exclude_filter leaves out, named only by
                                 JSON files, is a note, not a failure (default: false)

One line per check; the last line is `export-check: PASSED` or `export-check: FAILED`.
Exit 0 passed, 1 failed, 2 could not run (no project, no Godot, no presets).
GODOT=/path/to/godot to override the `godot` (or `godot4`) on PATH.
"""
import fnmatch
import json
import os
import posixpath
import re
import shutil
import struct
import subprocess
import sys
import tempfile

PROJ = ""
GODOT = ""
SAME_FILES = [["macOS", "Windows Desktop"]]
TEXT = (".gd", ".tscn", ".tres", ".json", ".cfg", ".godot", ".gdshader", ".import")
RES = re.compile(r'res://[^"\'\s\)\]>,]*')
CONST = re.compile(r'^\s*const\s+(\w+)\s*(?::=|:\s*String\s*=|=)\s*"(res://[^"]*)"', re.M)
JOIN = re.compile(r'\b(\w+)\.path_join\(\s*"([^"]+)"\s*\)')
CONFIG_FILES = ("tests/project_gates.json", "project_gates.json")
# The add-on's own folder: its res:// strings are defaults and examples, not paths the project
# uses, so a pack that carries the add-on is not scanned there.
ADDON = "addons/project_gates/"
FAILS = 0


class CannotRun(Exception):
    pass


def line(status, what, text):
    global FAILS
    if status == "FAIL":
        FAILS += 1
    print(f"  {status:<5} {what:<14} {text}", flush=True)


def slashes(path):
    """A path relative to the project, as Godot writes it (forward slashes on every system)."""
    return path.replace(os.sep, "/")


def find_project(given=None):
    if given:
        return os.path.abspath(given)
    if os.path.isfile(os.path.join(os.getcwd(), "project.godot")):
        return os.getcwd()
    d = os.path.dirname(os.path.abspath(__file__))
    while True:
        up = os.path.dirname(d)
        if up == d:
            return ""
        d = up
        if os.path.isfile(os.path.join(d, "project.godot")):
            return d


def find_godot():
    env = os.environ.get("GODOT")
    if env:
        return env
    return shutil.which("godot") or shutil.which("godot4") or ""


def settings():
    """The "export" section of the project's project_gates.json ({} when there is none)."""
    for rel in CONFIG_FILES:
        path = os.path.join(PROJ, rel)
        if not os.path.isfile(path):
            continue
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        except ValueError:
            return {}
        sec = data.get("export", {}) if isinstance(data, dict) else {}
        return sec if isinstance(sec, dict) else {}
    return {}


def read_pack(path):
    """The files in a Godot 4 pack (v2/v3), or one embedded at the end of an executable."""
    with open(path, "rb") as f:
        b = f.read()
    start = 0
    if b[:4] != b"GDPC":
        if b[-4:] != b"GDPC":
            raise ValueError("no Godot pack")
        size = struct.unpack_from("<Q", b, len(b) - 12)[0]
        start = len(b) - 12 - size
        if b[start:start + 4] != b"GDPC":
            raise ValueError("the embedded pack's start is not GDPC")
    o = start + 4
    ver = struct.unpack_from("<I", b, o)[0]
    o += 16
    dir_off = None
    if ver >= 2:
        o += 12                      # flags, file base
    if ver >= 3:
        dir_off = struct.unpack_from("<Q", b, o)[0]
        o += 8
    o += 64                          # reserved
    if dir_off is not None:
        o = start + dir_off
    n = struct.unpack_from("<I", b, o)[0]
    o += 4
    files = set()
    for _ in range(n):
        ln = struct.unpack_from("<I", b, o)[0]
        o += 4
        p = b[o:o + ln].rstrip(b"\0").decode()
        o += ln + 16 + 16 + (4 if ver >= 2 else 0)
        files.add(p[6:] if p.startswith("res://") else p)
    return files


def in_pack(rel, files):
    return (rel in files or rel + ".import" in files or rel + ".remap" in files
            or (rel.endswith(".gd") and rel[:-3] + ".gdc" in files))


def shipped_sources(files):
    """Text sources on disk whose path is in the pack (as itself, remapped, compiled or imported)."""
    out = []
    for root, dirs, names in os.walk(PROJ):
        dirs[:] = [d for d in dirs if not d.startswith(".") and not os.path.exists(os.path.join(root, d, ".gdignore"))]
        for n in names:
            if not n.endswith(TEXT) or n.endswith(".import"):
                continue
            rel = slashes(os.path.relpath(os.path.join(root, n), PROJ))
            if rel.startswith(ADDON):
                continue
            if rel == "project.godot" or in_pack(rel, files):
                out.append(rel)
    return out


MEDIA = (".ogg", ".wav", ".mp3", ".png", ".svg", ".jpg", ".webp", ".ttf", ".otf", ".tscn", ".tres", ".json")


def json_files(obj, out):
    """String values of a JSON index that name a file (a music index's "file": "menu.ogg")."""
    if isinstance(obj, dict):
        for v in obj.values():
            json_files(v, out)
    elif isinstance(obj, list):
        for v in obj:
            json_files(v, out)
    elif isinstance(obj, str) and obj.lower().endswith(MEDIA) and "://" not in obj and " " not in obj:
        out.add(obj)


def references(rel):
    with open(os.path.join(PROJ, rel), encoding="utf-8", errors="replace") as f:
        text = f.read()
    if rel.endswith(".json"):
        try:
            names = set()
            json_files(json.loads(text), names)
            base = posixpath.dirname(rel)
            return {"res://" + posixpath.normpath(posixpath.join(base, n)) for n in names}
        except ValueError:
            return set()
    if rel.endswith(".gd"):
        # A comment's example path is not a load.
        text = "\n".join(l for l in text.splitlines() if not l.lstrip().startswith("#"))
    refs = set(m.group(0) for m in RES.finditer(text))
    consts = dict(CONST.findall(text))
    for name, tail in JOIN.findall(text):
        if name in consts:
            refs.add(consts[name].rstrip("/") + "/" + tail)
    return refs


def on_disk(prefix):
    """Resource files on disk under prefix's folder (not .import, not README, not ignored)."""
    d = os.path.join(PROJ, os.path.dirname(prefix.rstrip("/")) if not prefix.endswith("/") else prefix)
    if not os.path.isdir(d) or os.path.exists(os.path.join(d, ".gdignore")):
        return []
    rel = slashes(os.path.relpath(d, PROJ))
    return [posixpath.join(rel, n) for n in os.listdir(d)
            if os.path.isfile(os.path.join(d, n)) and not n.endswith((".import", ".md", ".uid", ".txt")) and not n.startswith(".")]


def why_missing(rel, excludes):
    parts = rel.split("/")
    for i in range(1, len(parts)):
        d = os.path.join(PROJ, *parts[:i])
        if os.path.exists(os.path.join(d, ".gdignore")):
            return f"{'/'.join(parts[:i])}/ has a .gdignore"
    for pat in excludes:
        if re.fullmatch(pat.replace(".", r"\.").replace("*", ".*"), rel):
            return f"excluded by the preset's '{pat}'"
    if not os.path.exists(os.path.join(PROJ, rel)):
        return "not on disk either"
    return "not a resource Godot imports, and not in include_filter"


def preset_blocks():
    """export_presets.cfg as (name, text of the preset's block), in the file's order."""
    path = os.path.join(PROJ, "export_presets.cfg")
    if not os.path.isfile(path):
        return []
    with open(path, encoding="utf-8", errors="replace") as f:
        text = f.read()
    out = []
    for block in re.split(r"^\[preset\.\d+\]\s*$", text, flags=re.M)[1:]:
        m = re.search(r'^name="([^"]*)"', block, re.M)
        if m:
            out.append((m.group(1), block))
    return out


def preset_names():
    return [name for name, _ in preset_blocks()]


def preset_filters(name):
    for preset, block in preset_blocks():
        if preset == name:
            m = re.search(r'^exclude_filter="([^"]*)"', block, re.M)
            return [p.strip() for p in (m.group(1) if m else "").split(",") if p.strip()]
    return []


def allowed(ref, patterns):
    return any(fnmatch.fnmatchcase(ref, pat) for pat in patterns)


def check_pack(label, files, excludes, cfg=None):
    cfg = cfg or {}
    allow = [str(p) for p in cfg.get("allow_missing", [])]
    data_notes = bool(cfg.get("note_excluded_data_refs", False))
    sources = shipped_sources(files)
    missing = {}
    checked = 0
    for src in sources:
        for ref in references(src):
            rel = ref[6:]
            if rel == "" or rel.startswith("."):
                continue
            checked += 1
            if os.path.isdir(os.path.join(PROJ, rel)) and not rel.endswith("/"):
                rel += "/"                        # a folder named without its slash
            if "%" in rel or rel.endswith("/"):
                # A folder, or a name built in it: something of it is in the pack, and every
                # resource on disk that the pattern can name is too.
                prefix = rel.split("%")[0]
                if not any(f.startswith(prefix) for f in files):
                    missing.setdefault(ref, []).append(src)
                    continue
                pat = re.compile(re.escape(rel).replace("%s", "[^/]*").replace("%d", "[0-9]+")
                                 + ("[^/]+" if rel.endswith("/") else ""))
                for disk in on_disk(prefix):
                    if pat.fullmatch(disk) and not in_pack(disk, files):
                        missing.setdefault("res://" + disk, []).append(src)
            elif not in_pack(rel, files):
                missing.setdefault(ref, []).append(src)
    line("ok", label, f"{len(files)} files in the pack; {checked} paths named by {len(sources)} shipped sources")
    fails = 0
    for ref in sorted(missing):
        srcs = sorted(set(missing[ref]))
        why = why_missing(ref[6:].split('%')[0], excludes)
        named = f"named by {', '.join(srcs[:3])}{' ...' if len(srcs) > 3 else ''}"
        if allowed(ref, allow):
            line("note", label, f"{ref} is not in the pack ({why}); allowed by export.allow_missing; {named}")
            continue
        # Left out on purpose: the preset names it, and only a data file mentions it (a shared
        # table that lists files this project does not use).
        if data_notes and why.startswith("excluded by") and all(x.endswith(".json") for x in srcs):
            line("note", label, f"{ref} left out on purpose ({why}); {named}, data only")
            continue
        fails += 1
        line("FAIL", label, f"{ref} is not in the pack ({why}); {named}")
    if not fails:
        line("ok", label, "every path the shipped project names is in the pack")
    return files


def export(preset, into):
    if not GODOT:
        raise CannotRun("no Godot found; set GODOT=/path/to/godot")
    out = os.path.join(into, re.sub(r"\W+", "-", preset) + ".pck")
    log = os.path.join(into, "export.log")
    with open(log, "w") as f:
        subprocess.run([GODOT, "--headless", "--path", PROJ, "--export-pack", preset, out],
                       stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT, timeout=600)
    if not os.path.isfile(out):
        with open(log, errors="replace") as f:
            err = next((l.strip() for l in f if "ERROR" in l), "no pack written")
        line("FAIL", preset, f"--export-pack failed: {err[:120]}")
        return None
    return out


def literal_refs_in(files):
    """Paths the shipped sources name outright that the pack holds (what the self-test takes out)."""
    out = set()
    for src in shipped_sources(files):
        for ref in references(src):
            rel = ref[6:]
            if rel and "%" not in rel and not rel.endswith("/") and rel in files:
                out.add(rel)
    return sorted(out)


def selftest(presets):
    files = {"ui/w.gdc", "ui/w.gd.remap", "assets/a.png.import", "assets/music/index.json"}
    ok = in_pack("ui/w.gd", files) and in_pack("assets/a.png", files) and in_pack("assets/music/index.json", files)
    ok = ok and not in_pack("assets/music/missing.json", files) and not in_pack("store/x.png", files)
    line("ok" if ok else "FAIL", "selftest", "a script, an imported picture and an included JSON are found; a missing one is not")
    # The real pack, with one file the project names taken out, must FAIL by name.
    if not presets:
        raise CannotRun("the self-test exports a real pack: no preset in export_presets.cfg")
    tmp = tempfile.mkdtemp(prefix="check-export-")
    try:
        p = export(presets[0], tmp)
        if p:
            real = read_pack(p)
            named = literal_refs_in(real)
            if not named:
                line("FAIL", "selftest", "no shipped source names a file that is in the pack: nothing to take out")
                return
            drop = named[0]
            global FAILS
            before = FAILS
            check_pack("selftest", real - {drop}, [])
            caught = FAILS > before
            FAILS = before
            line("ok" if caught else "FAIL", "selftest", f"the pack without {drop} is caught" if caught else f"the pack without {drop} PASSED")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def values(args, flag):
    return [args[i + 1] for i, a in enumerate(args) if a == flag and i + 1 < len(args)]


def run(args):
    global PROJ, GODOT
    project = values(args, "--project")
    PROJ = find_project(project[0] if project else None)
    if not PROJ or not os.path.isfile(os.path.join(PROJ, "project.godot")):
        raise CannotRun("no project.godot found; run from the project's folder or pass --project DIR")
    GODOT = find_godot()
    cfg = settings()
    presets = values(args, "--preset")
    pcks = [os.path.abspath(p) for p in values(args, "--pck")]
    if "--selftest" in args:
        selftest(presets or [str(p) for p in cfg.get("presets", [])] or preset_names())
        return
    if not presets and not pcks:
        presets = [str(p) for p in cfg.get("presets", [])] or preset_names()
        if not presets:
            raise CannotRun("no preset to export: export_presets.cfg has none (or is missing) and no --pck was given")
    tmp = tempfile.mkdtemp(prefix="check-export-")
    lists = {}
    try:
        for preset in presets:
            p = export(preset, tmp)
            if p:
                lists[preset] = check_pack(preset, read_pack(p), preset_filters(preset), cfg)
        explain = (values(args, "--filters") or preset_names()[:1] or [""])[0]
        for p in pcks:
            name = os.path.basename(p)
            lists[name] = check_pack(name, read_pack(p), preset_filters(explain), cfg)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    # Packs that must hold the same files: each configured group of presets, or the two packs given.
    groups = cfg.get("same_files", SAME_FILES)
    pairs = [[str(n) for n in g] for g in groups if isinstance(g, list)] if not pcks else []
    if pcks and len(lists) == 2:
        pairs = [list(lists.keys())]
    for group in pairs:
        if len(group) < 2 or not all(n in lists for n in group):
            continue
        first = group[0]
        for other in group[1:]:
            a, b = lists[first], lists[other]
            if a == b:
                line("ok", "same files", f"the {first} and {other} packs hold the same {len(a)} files")
            else:
                line("FAIL", "same files", f"the packs differ: only {first} {sorted(a - b)[:4]}, only {other} {sorted(b - a)[:4]}")


def main():
    args = sys.argv[1:]
    if any(a in ("-h", "--help") for a in args):
        print(__doc__.strip())
        return 0
    try:
        run(args)
    except CannotRun as e:
        print(f"export-check: {e}", file=sys.stderr)
        return 2
    print("export-check: " + ("PASSED" if FAILS == 0 else "FAILED"))
    return 0 if FAILS == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
