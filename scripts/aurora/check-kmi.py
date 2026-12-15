#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Verify built out/gki/Module.symvers CRCs against gki/aarch64/abi.stg."""

import re
import sys
from pathlib import Path

ELF_SYMBOL_RE = re.compile(
    r'elf_symbol \{\n'
    r'  id: 0x[0-9a-f]+\n'
    r'  name: "([^"]+)"\n'
    r'  is_defined: true\n'
    r'  symbol_type: \w+\n'
    r'  crc: (0x[0-9a-f]+)'
)


def main() -> int:
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} <gki/aarch64/abi.stg> <out/gki/Module.symvers>", file=sys.stderr)
        return 2

    abi_path = Path(sys.argv[1])
    symvers_path = Path(sys.argv[2])

    if not abi_path.is_file():
        print(f"[kmi] WARNING: {abi_path} not found, skipping KMI CRC check")
        return 0
    if not symvers_path.is_file():
        print(f"[kmi] FATAL: {symvers_path} not found", file=sys.stderr)
        return 1

    abi_crcs = {name: int(crc, 16) for name, crc in ELF_SYMBOL_RE.findall(abi_path.read_text())}
    built_crcs = {}
    for line in symvers_path.read_text().splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[0].startswith("0x"):
            built_crcs[parts[1]] = int(parts[0], 16)

    matched = 0
    mismatched = []
    missing = []
    for sym, expected in sorted(abi_crcs.items()):
        actual = built_crcs.get(sym)
        if actual is None:
            missing.append(sym)
        elif actual == expected:
            matched += 1
        else:
            mismatched.append((sym, actual, expected))

    ml_expected = abi_crcs.get("module_layout")
    ml_actual = built_crcs.get("module_layout")
    ml_ok = ml_expected is not None and ml_actual == ml_expected
    ml_status = "MATCH" if ml_ok else "MISMATCH"
    ml_actual_s = f"0x{ml_actual:08x}" if ml_actual is not None else "MISSING"
    ml_expected_s = f"0x{ml_expected:08x}" if ml_expected is not None else "MISSING"

    print(
        f"[kmi] abi.stg check: {matched}/{len(abi_crcs)} matched, "
        f"{len(mismatched)} mismatched, {len(missing)} missing | "
        f"module_layout={ml_actual_s} (expected {ml_expected_s}: {ml_status})"
    )

    if mismatched:
        print("[kmi] First CRC mismatches:", file=sys.stderr)
        for sym, actual, expected in mismatched[:20]:
            print(f"  {sym:40s} built=0x{actual:08x} abi.stg=0x{expected:08x}", file=sys.stderr)

    if not ml_ok:
        print("[kmi] FATAL: module_layout CRC does not match gki/aarch64/abi.stg!", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
