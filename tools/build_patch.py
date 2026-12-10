#!/usr/bin/env python3
"""The client side of mod-guild-levels: its two castable perks for your realm's spell patch, and
the same rows for the server.

    python3 build_patch.py --patch patch-enUS-4.MPQ --out patch-enUS-4-new.MPQ \\
        --sql ../data/sql/db-world/mod_guild_levels_spells.sql

--patch is the patch that carries your realm's Spell.dbc. A patch MPQ replaces whole files, so the
new rows go into its copy; every other file in it is copied unchanged. Spell.dbc gains:

- 90452 Guild Vault: summons the guild chest (gameobject 9503400) in front of you for 5 min.
  Starts as a copy of MOLL-E (54710), the engineers' mailbox. 1 hour cooldown.
- 90454 Mass Resurrection: 10 s cast, out of combat. A dummy on yourself; the module's script
  offers the resurrections.

--sql writes both spells' spell_dbc rows from the same rows the client gets, so client and server
get both the enUS and frFR text. Running it again on its own output adds nothing. Needs Python 3 and
StormLib (`STORMLIB`, the path to libstorm; default /usr/local/lib/libstorm.dylib).

Faction and achievement DBCs use the records from patch-440-TEST-guildlevel.MPQ. Use --dbc-base
to supply any missing DBCs. Use --framexml-toc with the client's effective FrameXML.toc to embed
the addon. The input can also be an unpacked MPQ directory. --loose writes a directory for patchers
that support unpacked MPQs.
"""

import argparse
import ctypes
import json
import os
import shutil
import struct
import sys
import tempfile
from pathlib import Path, PureWindowsPath

GUILD_CHEST = 9503400
MODULE_ROOT = Path(__file__).resolve().parent.parent
FRAMEXML_TOC = r"Interface\FrameXML\FrameXML.toc"

SPELL_FIELDS = 234
F_CATEGORY = 1
F_ATTRIBUTES, F_ATTRIBUTES_LAST = 4, 11
F_CAST_TIME, F_RECOVERY, F_CATEGORY_RECOVERY, F_INTERRUPT = 28, 29, 30, 31
F_DURATION, F_RANGE = 40, 46
F_REAGENT, F_REAGENT_COUNT = 52, 60
F_EFFECT, F_DIE_SIDES, F_BASE_POINTS = 71, 74, 80
F_TARGET_A, F_TARGET_B, F_RADIUS, F_AURA, F_MISC = 86, 89, 92, 95, 110
F_VISUAL, F_ICON, F_ACTIVE_ICON, F_NAME, F_SUBTEXT, F_DESCRIPTION = 131, 133, 134, 136, 153, 170
F_GCD_CATEGORY, F_GCD = 205, 206
F_PREVENTION = 214
F_SCHOOL = 225
FR_FR = 2  # AzerothCore loads spell_dbc by DBC position, regardless of the legacy locale column names.
STRING_FIELDS = set(range(136, 152)) | set(range(153, 169)) | set(range(170, 186)) | set(range(187, 203))
FLOAT_FIELDS = {47, 77, 78, 79, 101, 102, 103, 119, 120, 121, 216, 217, 218, 229, 230, 231}
# Plain `int` columns of AC's spell_dbc; every other integer column is unsigned.
SIGNED_FIELDS = {0, 13, 15, 41, *range(52, 71), 74, 75, 76, 80, 81, 82, *range(110, 116), 224, 228}

ATTR0_NOT_SHAPESHIFTED = 0x00010000
ATTR0_NOT_IN_COMBAT = 0x10000000
INTERRUPT_MOVE_PUSHBACK_INTERRUPT = 0x1F     # Hearthstone's: movement, pushback, interrupts
EFFECT_DUMMY, EFFECT_TRANS_DOOR = 3, 50
TARGET_UNIT_CASTER, TARGET_DEST_CASTER_FRONT = 1, 47
CAST_INSTANT, CAST_10S = 1, 7                   # SpellCastTimes.dbc
DURATION_5_MIN = 5                              # SpellDuration.dbc
RANGE_SELF = 1
GCD_CATEGORY, GCD = 133, 1500
SCHOOL_PHYSICAL, SCHOOL_HOLY = 1, 2
PREVENTION_SILENCE = 1                          # like Resurrection: silences stop it
ICON_BOX, ICON_RESURRECTION = 2492, 121         # SpellIcon.dbc
VISUAL_RESURRECTION = 41
TEMPLATE = 54710                                # MOLL-E: a plain summon-object spell

SPELLS = [
    {
        "id": 90452, "name": "Guild Vault",
        "description": "Summons a guild chest that gives you access to your guild bank for 5 min.",
        "fr_name": "Coffre de guilde",
        "fr_description": "Invoque un coffre de guilde qui vous donne accès à votre banque de guilde pendant 5 min.",
        "icon": ICON_BOX, "visual": 0, "school": SCHOOL_PHYSICAL,
        "attributes": ATTR0_NOT_SHAPESHIFTED, "cast": CAST_INSTANT, "recovery": 3600 * 1000, "interrupt": 0,
        "effect": EFFECT_TRANS_DOOR, "target": TARGET_DEST_CASTER_FRONT, "misc": GUILD_CHEST, "duration": DURATION_5_MIN,
    },
    {
        "id": 90454, "name": "Mass Resurrection",
        "description": "Brings all dead party and raid members within 100 yards back to life with 35% health "
                       "and 35% mana. Cannot be cast in combat. A player can be resurrected this way once every 10 min.",
        "fr_name": "Résurrection de masse",
        "fr_description": "Ressuscite tous les membres morts du groupe ou du raid à moins de 100 mètres avec "
                          "35 % de leurs points de vie et de leur mana. Impossible à lancer en combat. "
                          "Un personnage ne peut être ressuscité de cette manière qu’une fois toutes les 10 min.",
        "icon": ICON_RESURRECTION, "visual": VISUAL_RESURRECTION, "school": SCHOOL_HOLY,
        "attributes": ATTR0_NOT_SHAPESHIFTED | ATTR0_NOT_IN_COMBAT,
        "cast": CAST_10S, "recovery": 10 * 60 * 1000, "interrupt": INTERRUPT_MOVE_PUSHBACK_INTERRUPT,
        "effect": EFFECT_DUMMY, "target": TARGET_UNIT_CASTER, "misc": 0, "duration": 0,
        "prevention": PREVENTION_SILENCE,
    },
]


# --- DBC ---------------------------------------------------------------------------------------

def read_dbc(path):
    data = open(path, "rb").read()
    magic, count, fields, size, strsize = struct.unpack_from("<4s4I", data, 0)
    if magic != b"WDBC" or size != fields * 4:
        sys.exit("%s isn't a plain WDBC file" % path)
    rows = [list(struct.unpack_from("<%dI" % fields, data, 20 + i * size)) for i in range(count)]
    strings = bytearray(data[20 + count * size:20 + count * size + strsize])
    return rows, strings, fields


def write_dbc(path, rows, strings, fields, order=(0,)):
    rows = sorted(rows, key=lambda row: tuple(row[field] for field in order))
    with open(path, "wb") as f:
        f.write(struct.pack("<4s4I", b"WDBC", len(rows), fields, fields * 4, len(strings)))
        for r in rows:
            f.write(struct.pack("<%dI" % fields, *r))
        f.write(strings)


def string_at(strings, at):
    return strings[at:strings.index(b"\0", at)].decode("utf-8")


def add_string(strings, text):
    """Offset of text in the string block, appended unless it is already there as a whole string."""
    raw = text.encode("utf-8") + b"\0"
    at = strings.find(b"\0" + raw)
    if at >= 0:
        return at + 1
    at = len(strings)
    strings.extend(raw)
    return at


# --- MPQ ---------------------------------------------------------------------------------------

def stormlib():
    lib = ctypes.CDLL(os.environ.get("STORMLIB", "/usr/local/lib/libstorm.dylib"))
    H = ctypes.c_void_p
    lib.SFileOpenArchive.argtypes = [ctypes.c_char_p, ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(H)]
    lib.SFileExtractFile.argtypes = [H, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    lib.SFileFindFirstFile.argtypes = [H, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_char_p]
    lib.SFileFindFirstFile.restype = H
    lib.SFileFindNextFile.argtypes = [H, ctypes.c_void_p]
    lib.SFileFindClose.argtypes = [H]
    lib.SFileCreateArchive.argtypes = [ctypes.c_char_p, ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(H)]
    lib.SFileAddFileEx.argtypes = [H, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint]
    lib.SFileCloseArchive.argtypes = [H]
    for fn in (lib.SFileOpenArchive, lib.SFileExtractFile, lib.SFileFindNextFile, lib.SFileFindClose,
               lib.SFileCreateArchive, lib.SFileAddFileEx, lib.SFileCloseArchive):
        fn.restype = ctypes.c_bool
    return lib, H


def unpack(mpq, folder):
    """Extracts every file; returns {archive name: local path}."""
    lib, H = stormlib()
    h = H()
    if not lib.SFileOpenArchive(mpq.encode(), 0, 0x100, ctypes.byref(h)):
        sys.exit("can't open " + mpq)
    names = []
    seen = set()
    found = ctypes.create_string_buffer(2048)  # SFILE_FIND_DATA starts with the name (1024 bytes)
    find = lib.SFileFindFirstFile(h, b"*", found, None)
    while find:
        name = found.value.decode("latin-1")
        if name in seen:  # the search came round again: stop rather than loop forever
            lib.SFileFindClose(find)
            break
        seen.add(name)
        if name not in ("(listfile)", "(attributes)", "(signature)"):
            names.append(name)
        if not lib.SFileFindNextFile(find, found):
            lib.SFileFindClose(find)
            break
    files = {}
    for i, name in enumerate(names):
        local = os.path.join(folder, "%05d" % i)
        if not lib.SFileExtractFile(h, name.encode("latin-1"), local.encode(), 0):
            sys.exit("can't extract %s from %s" % (name, mpq))
        files[name] = local
    lib.SFileCloseArchive(h)
    if not files:
        sys.exit("%s has no files (or no listfile)" % mpq)
    return files


def pack(out, files):
    """files: [(local path, archive name)]. zlib-compressed, with listfile and attributes."""
    lib, H = stormlib()
    if os.path.exists(out):
        os.remove(out)
    h = H()
    if not lib.SFileCreateArchive(out.encode(), 0x00300000, max(64, len(files) * 2), ctypes.byref(h)):
        sys.exit("can't create " + out)
    for src, name in files:
        if not lib.SFileAddFileEx(h, src.encode(), name.encode("latin-1"), 0x80000200, 0x02, 0x02):
            lib.SFileCloseArchive(h)
            os.remove(out)
            sys.exit("can't add " + name)
    if not lib.SFileCloseArchive(h):
        os.remove(out)
        sys.exit("can't finish " + out)


# --- the spells --------------------------------------------------------------------------------

def spell_text(spell):
    return {
        F_NAME: spell["name"],
        F_NAME + FR_FR: spell["fr_name"],
        F_SUBTEXT: "Guild Perk",
        F_SUBTEXT + FR_FR: "Avantage de guilde",
        F_DESCRIPTION: spell["description"],
        F_DESCRIPTION + FR_FR: spell["fr_description"],
    }


def add_spells(path):
    spells, strings, fields = read_dbc(path)
    if fields != SPELL_FIELDS:
        sys.exit("Spell.dbc has %d fields, not %d" % (fields, SPELL_FIELDS))
    by_id = {r[0]: r for r in spells}
    if TEMPLATE not in by_id:
        sys.exit("Spell.dbc row %d (MOLL-E) is missing" % TEMPLATE)

    made = []
    for s in SPELLS:
        old = by_id.get(s["id"])
        if old:
            old_name = string_at(strings, old[F_NAME])
            if old_name:
                expected_name = s["name"]
            else:
                old_name = string_at(strings, old[F_NAME + FR_FR])
                expected_name = s["fr_name"]
            if old_name != expected_name:
                sys.exit("Spell.dbc row %d is taken by %r" % (s["id"], old_name))

        row = list(by_id[TEMPLATE])
        row[0] = s["id"]
        row[F_CATEGORY] = 0
        for field in range(F_ATTRIBUTES, F_ATTRIBUTES_LAST + 1):
            row[field] = 0
        row[F_ATTRIBUTES] = s["attributes"]
        row[F_CAST_TIME] = s["cast"]
        row[F_RECOVERY] = s["recovery"]
        row[F_CATEGORY_RECOVERY] = 0
        row[F_INTERRUPT] = s["interrupt"]
        row[F_DURATION] = s["duration"]
        row[F_RANGE] = RANGE_SELF
        for i in range(8):
            row[F_REAGENT + i] = 0
            row[F_REAGENT_COUNT + i] = 0
        row[F_EFFECT] = s["effect"]
        row[F_DIE_SIDES] = 1
        row[F_BASE_POINTS] = 0
        row[F_TARGET_A] = s["target"]
        row[F_TARGET_B] = 0
        row[F_RADIUS] = 0
        row[F_AURA] = 0
        row[F_MISC] = s["misc"]
        row[F_VISUAL] = s["visual"]
        row[F_ICON] = s["icon"]
        row[F_ACTIVE_ICON] = 0
        for field in STRING_FIELDS:
            row[field] = 0
        for field, text in spell_text(s).items():
            row[field] = add_string(strings, text)
        row[F_GCD_CATEGORY] = GCD_CATEGORY
        row[F_GCD] = GCD
        row[F_SCHOOL] = s["school"]
        row[F_PREVENTION] = s.get("prevention", 0)

        spells[:] = [r for r in spells if r[0] != s["id"]]
        spells.append(row)
        made.append((s, row))
        print("Spell.dbc %d %s" % (s["id"], s["name"]))

    write_dbc(path, spells, strings, fields)
    return made


def add_rows(path, dbc, data):
    rows, strings, fields = read_dbc(path)
    if fields != data["fields"]:
        sys.exit(f"{dbc}.dbc has {fields} fields, expected {data['fields']}")

    by_id = {row[0]: row for row in rows}
    for fields_by_index in data["rows"]:
        record_id = fields_by_index["0"]
        old = by_id.get(record_id)
        row = [0] * fields
        for field, value in fields_by_index.items():
            row[int(field)] = add_string(strings, value) if isinstance(value, str) else value & 0xFFFFFFFF

        if dbc == "Faction":
            if old and not any(fields_by_index.get(str(i)) == string_at(strings, old[i]) for i in (23, 25)):
                sys.exit(f"Faction.dbc ID {record_id} is already in use")

            conflict = next((r[0] for r in by_id.values() if r[0] != record_id and r[1] == row[1]), None)
            if conflict is not None:
                sys.exit(f"Faction.dbc reputation index {row[1]} is already used by faction {conflict}")
        elif old:
            old = old.copy()
            for field, value in fields_by_index.items():
                i = int(field)
                if isinstance(value, str) and string_at(strings, old[i]) == value:
                    old[i] = row[i]
            if old != row:
                sys.exit(f"{dbc}.dbc ID {record_id} is already in use")

        by_id[record_id] = row

    write_dbc(path, by_id.values(), strings, fields, data["order"])


def read_patch(path, folder):
    directory = Path(path)
    if not directory.is_dir():
        return unpack(path, folder)

    files = {}
    for original in directory.rglob("*"):
        relative = original.relative_to(directory)
        if original.is_file() and ".git" not in relative.parts:
            filename = os.path.join(folder, str(len(files)))
            shutil.copyfile(original, filename)
            files[str(PureWindowsPath(relative))] = filename
    return files


def framexml_toc(original):
    entry = (MODULE_ROOT / "addon/FrameXML.toc.append").read_bytes()
    script = b"guildlevels\\guildlevelsframexml.xml"
    if any(line.strip().lower() == script for line in original.splitlines()):
        return original

    newline = b"\r\n" if b"\r\n" in original else b"\n"
    return original.rstrip(b"\r\n") + newline * 2 + entry.replace(b"\r\n", b"\n").replace(b"\n", newline)


def add_framexml(files, folder, toc):
    updated = Path(folder) / "GuildLevelsFrameXML.toc"
    updated.write_bytes(framexml_toc(Path(toc).read_bytes()))
    files[FRAMEXML_TOC] = updated
    for name in ("GuildLevelsFrameXML.xml", "GuildLevels.lua", "Window.lua", "Toast.lua"):
        files[rf"Interface\FrameXML\GuildLevels\{name}"] = MODULE_ROOT / "addon/GuildLevels" / name


def add_reputation_dbcs(files, folder, base, faction):
    data = json.loads((MODULE_ROOT / "tools/guild_dbc_rows.json").read_text(encoding="utf-8"))
    for dbc, records in data.items():
        resource = f"DBFilesClient\\{dbc}.dbc"
        if resource not in files:
            original = Path(base) / f"{dbc}.dbc" if base else None
            if dbc == "Faction" and faction:
                original = Path(faction)
            if not original or not original.is_file():
                print(f"{dbc}.dbc omitted from output: supply --dbc-base.", file=sys.stderr)
                continue
            files[resource] = Path(folder) / f"{dbc}.dbc"
            shutil.copyfile(original, files[resource])

        add_rows(files[resource], dbc, records)


def write_loose_patch(out, files):
    root = Path(out)
    for name, source in files.items():
        relative = PureWindowsPath(name)
        if relative.anchor or ".." in relative.parts:
            sys.exit(f"Unexpected patch path: {name}")
        target = root.joinpath(*relative.parts)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)


# --- SQL ---------------------------------------------------------------------------------------

def sql_str(s):
    return "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"


def write_sql(path, made):
    def value(i, v):
        if i in STRING_FIELDS:
            return "''"
        if i in FLOAT_FIELDS:
            return "%g" % struct.unpack("<f", struct.pack("<I", v))[0]
        return str(struct.unpack("<i", struct.pack("<I", v))[0] if i in SIGNED_FIELDS else v)

    lines = []
    for s, row in made:
        values = [value(i, v) for i, v in enumerate(row)]
        for field, text in spell_text(s).items():
            values[field] = sql_str(text)
        lines.append("(" + ", ".join(values) + ")")

    ids = ", ".join(str(s["id"]) for s, _ in made)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- mod-guild-levels: the castable perks' spells (%s), as the server needs them.\n" % ids)
        f.write("-- Generated by tools/build_patch.py from the same Spell.dbc rows the client patch gets: run\n")
        f.write("-- the tool again, don't edit this file.\n\n")
        f.write("DELETE FROM `spell_dbc` WHERE `ID` IN (%s);\n" % ids)
        f.write("INSERT INTO `spell_dbc` VALUES\n" + ",\n".join(lines) + ";\n")
    print("wrote", path)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--patch", required=True, help="your realm's live spell patch (has Spell.dbc)")
    ap.add_argument("--out", help="the new spell patch")
    ap.add_argument("--sql", help="write the spells' server rows here")
    ap.add_argument("--faction-dbc", help="effective client Faction.dbc, if absent from the input MPQ")
    ap.add_argument("--dbc-base", help="directory supplying missing Faction and Achievement DBCs")
    ap.add_argument("--framexml-toc", help="effective Interface/FrameXML/FrameXML.toc to extend with GuildLevels")
    ap.add_argument("--loose", action="store_true", help="write --out as an unpacked MPQ directory")
    args = ap.parse_args()

    with tempfile.TemporaryDirectory() as tmp:
        files = read_patch(args.patch, tmp)
        if "DBFilesClient\\Spell.dbc" not in files:
            sys.exit("%s has no Spell.dbc" % args.patch)
        made = add_spells(files["DBFilesClient\\Spell.dbc"])

        if args.out:
            add_reputation_dbcs(files, tmp, args.dbc_base, args.faction_dbc)
            if args.framexml_toc:
                add_framexml(files, tmp, args.framexml_toc)

            if args.loose:
                write_loose_patch(args.out, files)
            else:
                pack(args.out, [(os.fspath(local), name) for name, local in sorted(files.items())])
            print(f"{args.out}: {len(files)} files")
        if args.sql:
            write_sql(args.sql, made)


if __name__ == "__main__":
    main()
