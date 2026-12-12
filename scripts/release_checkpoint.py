#!/usr/bin/env python3
"""Source checkpoints only. Never claims to back up deployed Hosting or Firestore."""
import argparse
import hashlib
import io
import json
import subprocess
import tarfile
from datetime import datetime, timezone
from pathlib import Path


def git(root, *args):
    return subprocess.check_output(['git', '-C', str(root), *args])


def digest(data):
    return hashlib.sha256(data).hexdigest()


def create(root, label):
    if not label or any(c not in 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_' for c in label):
        raise ValueError('Label may only contain letters, numbers, hyphens and underscores')
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    output = root / '.release-backups' / f'{stamp}-{label}'
    output.mkdir(parents=True, exist_ok=False)
    files = sorted(set(git(root, 'ls-files', '-z', '--cached', '--others', '--exclude-standard').decode().split('\0')) - {''})
    manifest = {'schemaVersion': 1, 'createdAt': stamp, 'head': git(root, 'rev-parse', 'HEAD').decode().strip(),
                'scope': 'local source only; not a cloud data or deployed release backup', 'files': {}, 'excluded': []}
    with tarfile.open(output / 'working-tree.tar.gz', 'w:gz') as archive:
        for name in files:
            relative = Path(name)
            if relative.is_absolute() or '..' in relative.parts:
                raise ValueError(f'Unsafe repository path: {name}')
            if relative.parts[0] in {'.release-backups', '.git', '.aws', '.codex', '.agents'} or relative.name.startswith('.env') or relative.suffix in {'.pem', '.jks', '.keystore'} or relative.name == 'key.properties':
                manifest['excluded'].append(name)
                continue
            source = root / relative
            if not source.is_file() or source.is_symlink():
                manifest['excluded'].append(name)
                continue
            data = source.read_bytes()
            info = tarfile.TarInfo(name)
            info.size = len(data)
            info.mode = source.stat().st_mode & 0o777
            archive.addfile(info, io.BytesIO(data))
            manifest['files'][name] = {'sha256': digest(data), 'size': len(data)}
    git(root, 'archive', '--format=tar.gz', f'--output={output / "head-source.tar.gz"}', 'HEAD')
    git(root, 'bundle', 'create', str(output / 'history.bundle'), '--all')
    manifest['artifacts'] = {name: digest((output / name).read_bytes()) for name in ['working-tree.tar.gz', 'head-source.tar.gz', 'history.bundle']}
    (output / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')
    verify(output)
    return output


def verify(checkpoint, extract_to=None):
    manifest = json.loads((checkpoint / 'manifest.json').read_text())
    for name, expected in manifest['artifacts'].items():
        if digest((checkpoint / name).read_bytes()) != expected:
            raise ValueError(f'Archive checksum mismatch: {name}')
    destination = Path(extract_to).resolve() if extract_to else None
    if destination and destination.exists():
        raise ValueError('Extract destination must not exist; the active workspace is never overwritten')
    with tarfile.open(checkpoint / 'working-tree.tar.gz', 'r:gz') as archive:
        members = archive.getmembers()
        if {m.name for m in members} != set(manifest['files']):
            raise ValueError('Archive file list does not match manifest')
        for member in members:
            relative = Path(member.name)
            if not member.isfile() or relative.is_absolute() or '..' in relative.parts:
                raise ValueError('Unsafe archive entry')
            data = archive.extractfile(member).read()
            if digest(data) != manifest['files'][member.name]['sha256']:
                raise ValueError(f'File checksum mismatch: {member.name}')
            if destination:
                target = destination / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
                target.chmod(member.mode)
    return len(manifest['files'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--label', default='checkpoint')
    parser.add_argument('--verify', type=Path)
    parser.add_argument('--extract-to', type=Path)
    args = parser.parse_args()
    if args.verify:
        print(f'Verified {verify(args.verify, args.extract_to)} source files')
    else:
        if args.extract_to:
            parser.error('--extract-to requires --verify')
        root = Path(subprocess.check_output(['git', 'rev-parse', '--show-toplevel']).decode().strip())
        print(create(root, args.label))


if __name__ == '__main__':
    main()
