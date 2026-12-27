#!/usr/bin/env python3
"""Verify the assembled KernelSU module zip manifest and permissions."""
import json
import sys
import zipfile

REQUIRED = {
    'module.prop', 'customize.sh', 'service.sh', 'action.sh', 'uninstall.sh',
    'emulated-soft-reboot.sh', 'hotinstall.sh', 'hotinstall-bg.sh',
    'rootfs.tar.gz', 'bin/proot', 'bin/wbwatch.sh', 'bin/wbhostd.sh',
    'libexec/proot/loader', 'lib/libtalloc.so.2', 'lib/libandroid-shmem.so',
    'webroot/index.html', 'webroot/app.js', 'webroot/style.css',
    'defaults/upstream-config.json', 'payload/run/start-wb2api.sh',
    'payload/run/stop-wb2api.sh', 'payload/manager/server/main.py',
    'payload/manager/web/out/index.html', 'payload/upstream/wb2api',
    'payload/cloudflared/cloudflared',
    'THIRD_PARTY.md', 'licenses/GPL-2.0.txt', 'licenses/LGPL-3.0.txt',
}
EXECUTABLES = [
    'bin/proot', 'bin/wbctl', 'bin/wbwatch.sh', 'bin/wbhostd.sh',
    'libexec/proot/loader', 'service.sh', 'action.sh', 'uninstall.sh',
    'emulated-soft-reboot.sh', 'hotinstall.sh', 'hotinstall-bg.sh',
    'payload/run/start-wb2api.sh', 'payload/run/stop-wb2api.sh', 'payload/cloudflared/cloudflared',
    'payload/upstream/wb2api', 'payload/upstream/login',
    'payload/upstream/signin_bin', 'payload/upstream/credit',
    'payload/upstream/trial_bin', 'payload/upstream/activity_bin',
]


def main(path: str) -> int:
    with zipfile.ZipFile(path) as z:
        names = set(z.namelist())
        # Exercise the same decompression path for every entry (CRC included),
        # not just the central-directory listing.
        bad = z.testzip()
        if bad is not None:
            print(f'zip CRC/deflate check failed at {bad}', file=sys.stderr)
            return 1
        infos = z.infolist()
        if not infos or infos[0].filename != 'module.prop':
            print('module.prop must be the first zip entry', file=sys.stderr)
            return 1
        rootfs = z.getinfo('rootfs.tar.gz')
        if rootfs.compress_type != zipfile.ZIP_STORED:
            print('rootfs.tar.gz must be stored (not deflated)', file=sys.stderr)
            return 1
        for info in infos:
            if info.flag_bits & 0x08:
                print(f'{info.filename} uses a data descriptor; avoid for installer compatibility', file=sys.stderr)
                return 1
        missing = sorted(REQUIRED - names)
        if missing:
            print(f'module zip missing files: {missing}', file=sys.stderr)
            return 1
        if 'payload/manager/server/deploy/update.py' in names:
            print('panel self-update must be excluded', file=sys.stderr)
            return 1
        for n in EXECUTABLES:
            mode = (z.getinfo(n).external_attr >> 16) & 0o777
            if not mode & 0o111:
                print(f'{n} is not executable in zip (mode {oct(mode)})', file=sys.stderr)
                return 1
        prop = z.read('module.prop').decode()
        if 'updateJson=' not in prop:
            print('module.prop missing updateJson', file=sys.stderr)
            return 1
        cfg = json.loads(z.read('defaults/upstream-config.json'))
        if cfg.get('admin', {}).get('enabled') is not True:
            print('default admin.enabled is not true', file=sys.stderr)
            return 1
        print(f'zip manifest OK: {len(names)} entries, {len(EXECUTABLES)} executables')
    return 0


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('usage: verify-zip.py <module.zip>')
    raise SystemExit(main(sys.argv[1]))
