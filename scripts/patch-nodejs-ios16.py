#!/usr/bin/env python3
"""Patch NodeMobile for iOS 16: it was built against a newer libc++ that calls
`std::__1::__libcpp_verbose_abort`, a symbol missing from the libc++ of iOS 16.1.

Rewrite that one undefined symbol to `abort` (present in libSystem, which
DshRoot.framework re-exports and NodeMobile already imports) and point its
library ordinal at DshRoot. Only the symbol name and the n_desc ordinal of one
nlist entry are changed; the binary is otherwise untouched.

Usage: patch-nodejs-ios16.py <path-to-NodeMobile>
"""
import struct
import sys

MISSING = b"__ZNSt3__122__libcpp_verbose_abortEPKcz"
REPLACEMENT = b"abort"


def patch(path: str) -> None:
    data = bytearray(open(path, "rb").read())
    magic = struct.unpack_from("<I", data, 0)[0]
    if magic != 0xFEEDFACF:
        raise SystemExit(f"not a 64-bit Mach-O: {path}")
    ncmds = struct.unpack_from("<I", data, 16)[0]
    off = 32
    symtab = None
    dylibs = []
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x2:  # LC_SYMTAB
            symtab = struct.unpack_from("<IIII", data, off + 8)
        elif cmd in (0xC, 0x8000001C, 0x80000018, 0x8000001F, 0x80000023):
            name_off = struct.unpack_from("<I", data, off + 8)[0]
            end = data.index(b"\x00", off + name_off)
            dylibs.append(data[off + name_off:end].decode("utf-8", "ignore"))
        off += cmdsize
    if not symtab:
        raise SystemExit("no LC_SYMTAB")
    dshroot = next((i + 1 for i, d in enumerate(dylibs) if "DshRoot" in d), None)
    if dshroot is None:
        raise SystemExit(f"DshRoot dependency not found in {dylibs}")
    symoff, nsyms, stroff, strsize = symtab
    hit = None
    for i in range(nsyms):
        e = symoff + i * 16
        strx, ntype, nsect, ndesc, nval = struct.unpack_from("<IBBHQ", data, e)
        if (ntype & 0x0E) != 0:  # not N_UNDF
            continue
        end = data.index(b"\x00", stroff + strx)
        if data[stroff + strx:end] == MISSING:
            hit = (e, strx, ndesc)
            break
    if not hit:
        print(f"patch-nodejs-ios16: {MISSING.decode()} not referenced, nothing to do")
        return
    e, strx, ndesc = hit
    if len(REPLACEMENT) + 1 > len(MISSING) + 1:
        raise SystemExit("replacement longer than original symbol")
    # Overwrite the string in place; the old tail after the new NUL is unused.
    data[stroff + strx:stroff + strx + len(MISSING) + 1] = REPLACEMENT + b"\x00" * (len(MISSING) + 1 - len(REPLACEMENT))
    new_desc = (ndesc & 0x00FF) | (dshroot << 8)
    struct.pack_into("<H", data, e + 6, new_desc)
    open(path, "wb").write(data)
    print(f"patch-nodejs-ios16: {MISSING.decode()} -> abort (ordinal {dshroot}, {dylibs[dshroot - 1]})")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    patch(sys.argv[1])
