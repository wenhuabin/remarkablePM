"""Build the 8-page variant of the pinned rmtool AArch64 library."""

import hashlib
import struct
from pathlib import Path


def main():
    folder = Path(__file__).resolve().parent
    payload = bytearray((folder / "rmtool-weread-fast.so").read_bytes())
    expected_sha = "5e1f04ad8f98a32cb0c68d7567f8dc13044cd2e5d8425f8afb7800bf96207b7b"
    if hashlib.sha256(payload).hexdigest() != expected_sha:
        raise SystemExit("Unexpected upstream library SHA-256")

    # The optimized strcmp("5") first compares ASCII '5', then checks for NUL.
    # Replace the comparison and the encoded return value for that branch.
    # Its executable segment maps file offsets to addresses with a 0x10000 bias.
    patches = (
        (0x22BA4, 0x7100D53F, 0x7100E13F),  # cmp w9, #'5' -> cmp w9, #'8'
        (0x22BB4, 0xD2C000A8, 0xD2C00108),  # mov x8, #(5 << 32) -> #(8 << 32)
    )
    for address, old, new in patches:
        offset = address - 0x10000
        if struct.unpack_from("<I", payload, offset)[0] != old:
            raise SystemExit(f"Unexpected instruction at {address:#x}")
        struct.pack_into("<I", payload, offset, new)

    (folder / "rmtool-weread-fast-8.so").write_bytes(payload)


if __name__ == "__main__":
    main()
