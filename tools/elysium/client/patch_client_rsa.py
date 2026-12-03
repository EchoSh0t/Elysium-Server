#!/usr/bin/env python3
"""Patch an OSRS client jar so it trusts the Elysium server's RSA key.

The client's login RSA key is two BigInteger constants built from hex strings
in a single obfuscated class:

    an = new BigInteger("10001", 16)       // public exponent
    az = new BigInteger("<256 hex chars>", 16)   // modulus

The class name is obfuscated and changes with every game revision, so it is
found by scanning the jar for the unique 256-character lowercase hex constant.
The replacement is the same length as the original, so the class file needs no
structural fixups - only the constant's bytes change.

The public exponent is already 65537 ("10001"), which is what the server's
KeyPairGenerator produces, so only the modulus is patched.
"""

import argparse
import re
import shutil
import sys
import zipfile
from pathlib import Path

HEX = re.compile(rb"[0-9a-f]{256}")
MODULUS_HEX_CHARS = 256


def find_modulus_entries(jar: Path) -> list[tuple[str, int]]:
    """Return (entry name, offset of the modulus constant) for each match."""
    hits = []
    with zipfile.ZipFile(jar) as zf:
        for info in zf.infolist():
            if not info.filename.endswith(".class"):
                continue
            data = zf.read(info)
            for match in HEX.finditer(data):
                hits.append((info.filename, match.start()))
    return hits


def patch(jar: Path, modulus: str, output: Path) -> None:
    if len(modulus) != MODULUS_HEX_CHARS:
        raise SystemExit(f"modulus must be {MODULUS_HEX_CHARS} hex chars, got {len(modulus)}")

    hits = find_modulus_entries(jar)
    if len(hits) != 1:
        names = ", ".join(name for name, _ in hits)
        raise SystemExit(
            f"expected exactly one 256-char hex constant in {jar}, found {len(hits)}: {names}"
        )

    entry, offset = hits[0]
    replacement = modulus.encode("ascii")

    with zipfile.ZipFile(jar) as src:
        data = src.read(entry)
        original = data[offset : offset + MODULUS_HEX_CHARS]
        if len(original) != MODULUS_HEX_CHARS:
            raise SystemExit(f"truncated modulus constant in {entry}")
        data = data[:offset] + replacement + data[offset + MODULUS_HEX_CHARS :]
        info = src.getinfo(entry)

        with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as dst:
            for item in src.infolist():
                payload = data if item.filename == entry else src.read(item)
                new_info = zipfile.ZipInfo(item.filename, date_time=item.date_time)
                new_info.compress_type = item.compress_type
                new_info.external_attr = item.external_attr
                dst.writestr(new_info, payload)

    print(f"Patched {entry} in {jar}")
    print(f"  modulus: {original.decode()[:16]}... -> {replacement.decode()[:16]}...")
    print(f"  wrote {output}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("jar", type=Path, help="the client jar to patch")
    parser.add_argument("modulus", help="the 256-char hex modulus")
    parser.add_argument("-o", "--output", type=Path, required=True, help="patched jar")
    args = parser.parse_args()

    if not args.jar.is_file():
        raise SystemExit(f"{args.jar} not found")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    patch(args.jar, args.modulus, args.output)


if __name__ == "__main__":
    main()
