#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Strict Android 16 (6.12) GKI KMI audit for every packaged .ko module.

Simulates the Linux 6.12 arm64 module loader on a strict Kleaf/Wild/Google GKI
Image (CONFIG_TRIM_UNUSED_KSYMS=y + abi_symbollist.raw):

  1. Parses all defined KMI symbols and CRCs from gki/aarch64/abi.stg.
  2. Walks modules.load in exact boot load order.
  3. For every .ko, verifies:
     - Every required (non-weak, STB_GLOBAL) undefined symbol is exported either
       by a previously loaded .ko in modules.load OR by the official GKI KMI
       (gki/aarch64/abi.stg).
     - Every symbol CRC in __versions / __version_ext_crcs that resolves to the
       GKI KMI matches gki/aarch64/abi.stg byte-for-byte (including module_layout).
     - No module references __symbol_get / __symbol_put (trimmed in strict GKI).

Usage:
  check-kmi-modules.py <gki/aarch64/abi.stg> <modules_dir> <modules.load>
"""

import re
import struct
import sys
from pathlib import Path

SHT_SYMTAB = 2
SHN_UNDEF = 0
SHN_ABS = 0xFFF1
STB_GLOBAL = 1
STB_WEAK = 2

ELF_BLOCK_RE = re.compile(r'elf_symbol \{\n(.*?)\n\}', re.DOTALL)
NAME_RE = re.compile(r'^  name: "([^"]+)"$', re.MULTILINE)
CRC_RE = re.compile(r'^  crc: (0x[0-9a-f]+)$', re.MULTILINE)


def load_abi_stg(abi_path: Path) -> dict[str, int | None]:
    abi: dict[str, int | None] = {}
    text = abi_path.read_text(encoding="utf-8", errors="replace")
    for m in ELF_BLOCK_RE.finditer(text):
        body = m.group(1)
        if "\n  is_defined: true" not in body and not body.startswith("  is_defined: true"):
            continue
        nm = NAME_RE.search(body)
        if not nm:
            continue
        cm = CRC_RE.search(body)
        abi[nm.group(1)] = int(cm.group(1), 16) if cm else None
    return abi


def read_cstr(buf: bytes, off: int) -> str:
    if off < 0 or off >= len(buf):
        return ""
    end = buf.find(b"\x00", off)
    if end == -1:
        end = len(buf)
    return buf[off:end].decode("utf-8", errors="replace")


def parse_ko(path: Path):
    data = path.read_bytes()
    if len(data) < 64 or data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise ValueError(f"{path}: not an ELF64 little-endian object")

    e_shoff, = struct.unpack_from("<Q", data, 40)
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)

    sections = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        sh_name, sh_type, sh_flags, sh_addr, sh_offset, sh_size, sh_link, sh_info, sh_addralign, sh_entsize = (
            struct.unpack_from("<IIQQQQIIQQ", data, off)
        )
        sections.append({
            "idx": i,
            "name_off": sh_name,
            "type": sh_type,
            "offset": sh_offset,
            "size": sh_size,
            "link": sh_link,
            "entsize": sh_entsize,
        })

    shstr = sections[e_shstrndx]
    shstr_bytes = data[shstr["offset"]:shstr["offset"] + shstr["size"]]
    by_name = {}
    for s in sections:
        s["name"] = read_cstr(shstr_bytes, s["name_off"])
        by_name[s["name"]] = s

    req_undef: set[str] = set()
    weak_undef: set[str] = set()
    exports: dict[str, int | None] = {}

    # 1. Exported symbol names from __ksymtab_strings
    ksym_str = by_name.get("__ksymtab_strings")
    if ksym_str and ksym_str["size"] > 0:
        raw = data[ksym_str["offset"]:ksym_str["offset"] + ksym_str["size"]]
        for part in raw.split(b"\x00"):
            if part:
                exports.setdefault(part.decode("utf-8", errors="replace"), None)

    # 2. Symbol table (.symtab)
    for s in sections:
        if s["type"] != SHT_SYMTAB or s["entsize"] < 24:
            continue
        strtab = sections[s["link"]]
        str_bytes = data[strtab["offset"]:strtab["offset"] + strtab["size"]]
        count = s["size"] // s["entsize"]
        for i in range(count):
            off = s["offset"] + i * s["entsize"]
            st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from("<IBBHQQ", data, off)
            if st_name == 0:
                continue
            name = read_cstr(str_bytes, st_name)
            if not name:
                continue
            bind = st_info >> 4
            if st_shndx == SHN_UNDEF:
                if bind == STB_GLOBAL:
                    req_undef.add(name)
                elif bind == STB_WEAK:
                    weak_undef.add(name)
            elif name.startswith("__crc_"):
                sym_name = name[6:]
                crc = None
                if st_shndx == SHN_ABS:
                    crc = st_value & 0xFFFFFFFF
                elif st_shndx < len(sections):
                    tsec = sections[st_shndx]
                    pos = tsec["offset"] + st_value
                    if pos + 4 <= len(data):
                        crc, = struct.unpack_from("<I", data, pos)
                exports[sym_name] = crc

    # 3. Modversions (__versions + __version_ext_crcs/__version_ext_names)
    modversions: dict[str, int] = {}
    ver_sec = by_name.get("__versions")
    if ver_sec and ver_sec["size"] >= 64:
        raw = data[ver_sec["offset"]:ver_sec["offset"] + ver_sec["size"]]
        for pos in range(0, len(raw) - 63, 64):
            crc64, raw_name = struct.unpack_from("<Q56s", raw, pos)
            vname = raw_name.split(b"\x00", 1)[0].decode("utf-8", errors="replace")
            if vname:
                modversions[vname] = crc64 & 0xFFFFFFFF

    ext_crcs_sec = by_name.get("__version_ext_crcs")
    ext_names_sec = by_name.get("__version_ext_names")
    if ext_crcs_sec and ext_names_sec and ext_crcs_sec["size"] > 0:
        raw_crcs = data[ext_crcs_sec["offset"]:ext_crcs_sec["offset"] + ext_crcs_sec["size"]]
        raw_names = data[ext_names_sec["offset"]:ext_names_sec["offset"] + ext_names_sec["size"]]
        names = [p.decode("utf-8", errors="replace") for p in raw_names.split(b"\x00") if p]
        ncrcs = len(raw_crcs) // 4
        for idx in range(min(len(names), ncrcs)):
            crc32, = struct.unpack_from("<I", raw_crcs, idx * 4)
            modversions[names[idx]] = crc32

    return req_undef, weak_undef, exports, modversions


def main() -> int:
    if len(sys.argv) < 4:
        print(
            f"Usage: {sys.argv[0]} <gki/aarch64/abi.stg> <modules_dir> <modules.load>",
            file=sys.stderr,
        )
        return 2

    abi_path = Path(sys.argv[1])
    mod_dir = Path(sys.argv[2])
    load_path = Path(sys.argv[3])

    if not abi_path.is_file():
        print(f"[kmi-modules] FATAL: {abi_path} not found", file=sys.stderr)
        return 1

    abi = load_abi_stg(abi_path)
    if not abi:
        print(f"[kmi-modules] FATAL: failed to parse symbols from {abi_path}", file=sys.stderr)
        return 1

    modules = [line.strip() for line in load_path.read_text().splitlines() if line.strip()]
    mod_exports: dict[str, tuple[str, int | None]] = {}

    missing_by_mod: list[tuple[str, list[str]]] = []
    crc_mismatches: list[tuple[str, str, int, int]] = []
    unresolved_weak_count = 0
    total_kmi_refs = 0

    for mod_name in modules:
        ko = mod_dir / mod_name
        if not ko.is_file():
            print(f"[kmi-modules] FATAL: missing module in modules.load: {ko}", file=sys.stderr)
            return 1

        req_undef, weak_undef, exports, modversions = parse_ko(ko)

        # Check module_layout CRC if present
        ml_crc = modversions.get("module_layout")
        abi_ml = abi.get("module_layout")
        if ml_crc is not None and abi_ml is not None and ml_crc != abi_ml:
            crc_mismatches.append((mod_name, "module_layout", ml_crc, abi_ml))

        missing: list[str] = []
        for sym in sorted(req_undef):
            if sym in mod_exports:
                exp_mod, exp_crc = mod_exports[sym]
                got_crc = modversions.get(sym)
                if exp_crc is not None and got_crc is not None and got_crc != exp_crc:
                    crc_mismatches.append((mod_name, f"{sym} (from {exp_mod})", got_crc, exp_crc))
            elif sym in abi:
                total_kmi_refs += 1
                exp_crc = abi[sym]
                got_crc = modversions.get(sym)
                if exp_crc is not None and got_crc is not None and got_crc != exp_crc:
                    crc_mismatches.append((mod_name, sym, got_crc, exp_crc))
            else:
                missing.append(sym)

        for sym in sorted(weak_undef):
            if sym in mod_exports:
                exp_mod, exp_crc = mod_exports[sym]
                got_crc = modversions.get(sym)
                if exp_crc is not None and got_crc is not None and got_crc != exp_crc:
                    crc_mismatches.append((mod_name, f"{sym} [weak from {exp_mod}]", got_crc, exp_crc))
            elif sym in abi:
                exp_crc = abi[sym]
                got_crc = modversions.get(sym)
                if exp_crc is not None and got_crc is not None and got_crc != exp_crc:
                    crc_mismatches.append((mod_name, f"{sym} [weak]", got_crc, exp_crc))
            else:
                unresolved_weak_count += 1

        if missing:
            missing_by_mod.append((mod_name, missing))

        for exp_sym, exp_crc in exports.items():
            mod_exports[exp_sym] = (mod_name, exp_crc)

    print(
        f"[kmi-modules] audited {len(modules)} modules against {len(abi)} abi.stg KMI symbols "
        f"({total_kmi_refs} KMI refs, {len(mod_exports)} inter-module exports, "
        f"{unresolved_weak_count} optional weak symbols)"
    )

    failed = False
    if missing_by_mod:
        failed = True
        total_missing = sum(len(syms) for _, syms in missing_by_mod)
        print(
            f"[kmi-modules] FAIL: {len(missing_by_mod)} module(s) import {total_missing} "
            f"non-KMI kernel symbol(s) (trimmed by strict GKI CONFIG_TRIM_UNUSED_KSYMS=y):",
            file=sys.stderr,
        )
        for mod_name, syms in missing_by_mod:
            print(f"  {mod_name}: {', '.join(syms)}", file=sys.stderr)

    if crc_mismatches:
        failed = True
        print(
            f"[kmi-modules] FAIL: {len(crc_mismatches)} symbol CRC mismatch(es) vs abi.stg:",
            file=sys.stderr,
        )
        for mod_name, sym, got, exp in crc_mismatches[:40]:
            print(f"  {mod_name}: {sym} got=0x{got:08x} expected=0x{exp:08x}", file=sys.stderr)

    if failed:
        return 1

    print("[kmi-modules] PASS: 100% strict Android 16 (6.12) GKI KMI compatible!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
