#!/usr/bin/env python3
"""Pack an assembled module directory into a KernelSU-friendly zip.

Info-ZIP's `zip -9` added extra fields and deflated the already-compressed
rootfs.tar.gz, which some Android/KernelSU unzip implementations rejected with
"specified file not found in archive" / "corrupt deflate stream". This packer
uses Python's zipfile (no extra fields, predictable flags), stores
rootfs.tar.gz uncompressed, and puts module.prop first.
"""
import os
import sys
import zipfile

PRIORITY = [
    'module.prop',
    'customize.sh',
    'service.sh',
    'action.sh',
    'uninstall.sh',
    'hotinstall.sh',
    'hotinstall-bg.sh',
    'emulated-soft-reboot.sh',
    'rootfs.tar.gz',
]


def add_file(zf: zipfile.ZipFile, root: str, rel: str) -> None:
    path = os.path.join(root, rel)
    st = os.stat(path)
    info = zipfile.ZipInfo(rel, date_time=(2020, 1, 1, 0, 0, 0))
    info.create_system = 3  # Unix, preserves permission bits
    info.external_attr = (st.st_mode & 0xFFFF) << 16
    info.flag_bits = 0
    if rel == 'rootfs.tar.gz' or st.st_size >= 32 * 1024 * 1024:
        info.compress_type = zipfile.ZIP_STORED
        with open(path, 'rb') as src, zf.open(info, 'w') as dst:
            while True:
                chunk = src.read(1 << 20)
                if not chunk:
                    break
                dst.write(chunk)
    else:
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(path, 'rb') as src, zf.open(info, 'w', force_zip64=False) as dst:
            while True:
                chunk = src.read(1 << 20)
                if not chunk:
                    break
                dst.write(chunk)


def main(root: str, out: str) -> int:
    files = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        for name in sorted(filenames):
            rel = os.path.relpath(os.path.join(dirpath, name), root)
            files.append(rel.replace(os.sep, '/'))
    ordered = [rel for rel in PRIORITY if rel in files]
    ordered += sorted(rel for rel in files if rel not in PRIORITY)
    with zipfile.ZipFile(out, 'w', compression=zipfile.ZIP_DEFLATED,
                         compresslevel=6, allowZip64=False) as zf:
        for rel in ordered:
            add_file(zf, root, rel)
    print(f'[pack] {out}: {len(ordered)} entries, module.prop first, rootfs stored')
    return 0


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('usage: pack-module.py <module-root> <out.zip>')
    raise SystemExit(main(sys.argv[1], sys.argv[2]))
