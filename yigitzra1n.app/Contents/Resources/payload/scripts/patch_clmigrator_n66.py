#!/usr/bin/env python3
"""Patch iOS 16.7.16 (20H392) CoreLocationMigrator plugin so first-boot
datamigration does not deadlock inside locationd on N66AP/N71 hybrids.

Stock CLDataMigrator.performMigration (fileoff 0x3dfc in the 68,912-byte
iPad5 plugin binary) calls _CLInternalPerformMigration() from
CoreLocation.framework, which sync-XPCs to locationd's internal service.
On the iPhone 6s/6s Plus hybrid that request walks into
CLCompassDatabaseSilo and never gets its reply (mach_msg receive with no
sender): datamigrator then sits on plugin com.apple.locationd.migrator
forever and first boot never leaves the Apple-logo progress screen
(stackshot bug_type 288, 2026-12-21). performMigration itself already
returns YES unconditionally after logging, so short-circuiting it to
`mov w0, #1; ret` only skips the hanging XPC call; locationd creates its
databases fresh on first use, and normal locationd operation is
unaffected (the plugin binary is only ever loaded by datamigrator).
"""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

KNOWN_OFFSET = 0x3DFC
PROLOGUE = (0xD10083FF, 0xA9017BFD, 0x910043FD)  # sub sp/stp x29,x30/add x29,sp
PATCH_WORDS = (0x52800020, 0xD65F03C0)           # mov w0, #1 ; ret


def _find_site(data: bytes | bytearray) -> tuple[int, bool]:
    """Return (offset, already_patched) or raise RuntimeError."""
    if len(data) >= KNOWN_OFFSET + 8:
        w0, w1, w2 = struct.unpack_from("<III", data, KNOWN_OFFSET)
        if (w0, w1) == PATCH_WORDS:
            return KNOWN_OFFSET, True
        if (w0, w1, w2) == PROLOGUE:
            return KNOWN_OFFSET, False

    orig_sig = struct.pack("<III", *PROLOGUE)
    idx = data.find(orig_sig)
    if idx >= 0:
        return idx, False

    patched_sig = struct.pack("<II", *PATCH_WORDS)
    idx2 = data.find(patched_sig)
    if idx2 >= 0:
        return idx2, True

    raise RuntimeError("Could not locate CLDataMigrator.performMigration prologue")


def is_clmigrator_patched(path: Path) -> bool:
    if not path.is_file():
        return False
    try:
        _, already = _find_site(path.read_bytes())
        return already
    except Exception:
        return False


def patch_clmigrator(path: Path) -> bool:
    if not path.is_file():
        raise FileNotFoundError(f"CoreLocationMigrator binary not found: {path}")
    data = bytearray(path.read_bytes())
    off, already = _find_site(data)
    if already:
        print(f"[+] CoreLocationMigrator already patched (locationd migration short-circuit, 0x{off:x}): {path}")
        return False
    struct.pack_into("<II", data, off, *PATCH_WORDS)
    path.write_bytes(data)
    print(f"[+] Patched CoreLocationMigrator performMigration -> mov w0,#1; ret (0x{off:x}): {path}")
    return True


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("plugin", type=Path, help="Path to CoreLocationMigrator.migrator/CoreLocationMigrator")
    args = ap.parse_args()
    patch_clmigrator(args.plugin)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
