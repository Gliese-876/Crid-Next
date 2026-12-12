#!/usr/bin/env python3
"""Make a small, ordinary ZIP for this Mac. Optional compressors run only here."""
import argparse
import ctypes
from pathlib import Path
import struct
import time
import zipfile
import zlib


def libdeflate(path):
    library = ctypes.CDLL(str(path.resolve(strict=True)))
    library.libdeflate_alloc_compressor.argtypes = [ctypes.c_int]
    library.libdeflate_alloc_compressor.restype = ctypes.c_void_p
    library.libdeflate_free_compressor.argtypes = [ctypes.c_void_p]
    library.libdeflate_free_compressor.restype = None
    library.libdeflate_deflate_compress.argtypes = [
        ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t
    ]
    library.libdeflate_deflate_compress.restype = ctypes.c_size_t

    def compress(data):
        state = library.libdeflate_alloc_compressor(12)
        if not state:
            raise MemoryError("libdeflate allocation failed")
        try:
            output = ctypes.create_string_buffer(len(data) + 4096)
            size = library.libdeflate_deflate_compress(state, data, len(data), output, len(output))
            if not size:
                raise ValueError("libdeflate output exceeds buffer")
            return output.raw[:size]
        finally:
            library.libdeflate_free_compressor(state)
    return compress


def package(source, target, compressors):
    # This project has a plain app tree, no framework symlinks or ZIP64 files.
    if source.suffix != ".app" or not source.is_dir() or source in target.parents:
        raise ValueError("Choose an app bundle and an output path outside it")
    contents = sorted(source.rglob("*"))
    if any(p.is_symlink() or not (p.is_file() or p.is_dir()) for p in contents):
        raise ValueError("Unexpected file type in application")
    files = [p for p in contents if p.is_file() or not any(p.iterdir())]
    records = bytearray()
    archive = bytearray()
    for path in files:
        is_dir = path.is_dir()
        name = (str(path.relative_to(source.parent)) + ("/" if is_dir else "")).encode()
        data = b"" if is_dir else path.read_bytes()
        raw = min((compress(data) for compress in compressors), key=len)
        if zlib.decompress(raw, -15) != data:
            raise ValueError("DEFLATE verification failed")
        method, packed = (8, raw) if len(raw) < len(data) else (0, data)
        attributes = path.stat()
        year, month, day, hour, minute, second = time.localtime(attributes.st_mtime)[:6]
        stamp = (hour << 11) | (minute << 5) | (second // 2)
        date = ((year - 1980) << 9) | (month << 5) | day
        # APPNOTE sections 4.3.7 and 4.3.12. Preserve executable bits in the
        # central directory. Omitting redundant directory entries saves space.
        header = struct.pack("<5H3I2H", 20, 0 if name.isascii() else 0x800, method,
                             stamp, date, zlib.crc32(data), len(packed), len(data), len(name), 0)
        mode = (attributes.st_mode << 16) | (0x10 if is_dir else 0)
        records += b"PK\x01\x02\x14\x03" + header + struct.pack("<3H2I", 0, 0, 0, mode, len(archive)) + name
        archive += b"PK\x03\x04" + header + name + packed
    count = len(files)
    offset = len(archive)
    archive += records + struct.pack("<I4H2IH", 0x06054B50, 0, 0, count, count, len(records), offset, 0)

    with target.open("xb") as output:
        output.write(archive)
    with zipfile.ZipFile(target) as check:
        for path in files:
            name = str(path.relative_to(source.parent)) + ("/" if path.is_dir() else "")
            if check.getinfo(name).external_attr >> 16 != path.stat().st_mode:
                raise ValueError("File mode mismatch")
            if path.is_file() and check.read(name) != path.read_bytes():
                raise ValueError("File content mismatch")
    print(f"{target.name} ({len(archive):,} bytes)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("zip", type=Path)
    parser.add_argument("--libdeflate", type=Path, help="Path to a local libdeflate dynamic library")
    parser.add_argument("--zopfli", action="store_true", help="Also try an installed Python zopfli module")
    args = parser.parse_args()
    methods = [lambda data: zlib.compress(data, 9)[2:-4]]
    if args.libdeflate:
        methods.append(libdeflate(args.libdeflate))
    if args.zopfli:
        import zopfli.zlib
        methods.append(lambda data: zopfli.zlib.compress(data, numiterations=15)[2:-4])
    package(args.app.resolve(), args.zip.resolve(), methods)
