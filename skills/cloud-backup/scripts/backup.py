"""Back up files to a configured cloud drive target (synced folder or rclone remote). Never deletes or overwrites."""
import argparse
import datetime
import hashlib
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

CONFIG = Path(os.environ.get('CLOUD_BACKUP_CONFIG', '~/.config/cloud-backup/targets.json')).expanduser()
EXAMPLE = {
    'default': 'work-onedrive',
    'targets': {
        'work-onedrive': {'kind': 'folder', 'path': '/mnt/c/Users/<user>/OneDrive - <Company>/work-backups',
                          'classification': 'company'},
        'gdrive': {'kind': 'folder', 'path': '/mnt/g/My Drive/backups', 'classification': 'personal'},
        'proton': {'kind': 'rclone', 'remote': 'proton:backups', 'classification': 'personal'},
    },
}


def die(message):
    print(f'error: {message}', file=sys.stderr)
    sys.exit(1)


def load():
    if not CONFIG.exists():
        die(f'no config at {CONFIG}: run "init" and edit it')
    return json.loads(CONFIG.read_text())


def pick(config, name):
    name = name or config.get('default')
    target = config.get('targets', {}).get(name)
    if not target:
        die(f'unknown target "{name}"; configured: {", ".join(config.get("targets", {})) or "none"}')
    return name, target


def reachable(target):
    if target['kind'] == 'folder':
        base = Path(target['path'])
        parent = base if base.exists() else base.parent
        return (parent.is_dir() and os.access(parent, os.W_OK)), f'{parent} not mounted or not writable'
    if target['kind'] == 'rclone':
        if not shutil.which('rclone'):
            return False, 'rclone not installed'
        remote = target['remote'].split(':', 1)[0] + ':'
        remotes = subprocess.run(['rclone', 'listremotes'], capture_output=True, text=True).stdout.split()
        return remote in remotes, f'rclone remote {remote} not configured (rclone config)'
    return False, f'unknown kind {target["kind"]}'


def sha256(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            digest.update(chunk)
    return digest.hexdigest()


def collect(sources):
    files = []
    for source in map(Path, sources):
        if source.is_dir():
            files += [(p, Path(source.name) / p.relative_to(source)) for p in sorted(source.rglob('*')) if p.is_file()]
        elif source.is_file():
            files.append((source, Path(source.name)))
        else:
            die(f'{source} does not exist')
    if not files:
        die('nothing to back up')
    return files


def project_name():
    top = subprocess.run(['git', 'rev-parse', '--show-toplevel'], capture_output=True, text=True).stdout.strip()
    if not top:
        return 'misc'
    common = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'],
                            capture_output=True, text=True).stdout.strip()
    # worktree: o nome do repo vem do diretório git comum
    return Path(common).parent.name if common.endswith('.git') else Path(top).name


def push(args):
    config = load()
    name, target = pick(config, args.target)
    if args.sensitive and target.get('classification') != 'company':
        die(f'target "{name}" is {target.get("classification", "unclassified")}: sensitive data only goes to a company target')
    ok, why = reachable(target)
    if not ok:
        die(f'target "{name}" unreachable: {why}')

    files = collect(args.sources)
    folder = f'{args.project or project_name()}/{datetime.date.today().isoformat()}-{args.topic}'
    manifest = {
        'created': datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds'),
        'host': socket.gethostname(), 'target': name, 'sensitive': args.sensitive,
        'files': [{'path': str(rel), 'source': str(src.resolve()), 'bytes': src.stat().st_size, 'sha256': sha256(src)}
                  for src, rel in files],
    }

    if target['kind'] == 'folder':
        dest = Path(target['path']) / folder
        clash = [str(rel) for _, rel in files if (dest / rel).exists()] + (['manifest.json'] if (dest / 'manifest.json').exists() else [])
        if clash:
            die(f'already in {dest}: {", ".join(clash[:5])} (use another --topic)')
        for (src, rel), meta in zip(files, manifest['files']):
            (dest / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dest / rel)
            if sha256(dest / rel) != meta['sha256']:
                die(f'checksum mismatch after copying {rel}')
        (dest / 'manifest.json').write_text(json.dumps(manifest, indent=1))
        where = str(dest)
    else:
        remote = f'{target["remote"].rstrip("/")}/{folder}'
        if subprocess.run(['rclone', 'lsf', remote], capture_output=True, text=True).stdout.strip():
            die(f'{remote} is not empty (use another --topic)')
        with tempfile.TemporaryDirectory() as stage:
            for src, rel in files:
                (Path(stage) / rel).parent.mkdir(parents=True, exist_ok=True)
                os.link(src, Path(stage) / rel) if os.stat(src).st_dev == os.stat(stage).st_dev else shutil.copy2(src, Path(stage) / rel)
            (Path(stage) / 'manifest.json').write_text(json.dumps(manifest, indent=1))
            for step in (['copy', '--immutable'], ['check', '--one-way']):
                result = subprocess.run(['rclone', *step, stage, remote], capture_output=True, text=True)
                if result.returncode != 0:
                    die(f'rclone {step[0]} failed: {result.stderr.strip()[-500:]}')
        where = remote

    total = sum(f['bytes'] for f in manifest['files'])
    print(json.dumps({'target': name, 'destination': where, 'files': len(files), 'bytes': total, 'verified': True}))


def list_targets(_):
    config = load()
    for name, target in config.get('targets', {}).items():
        ok, why = reachable(target)
        location = target.get('path') or target.get('remote')
        default = ' (default)' if name == config.get('default') else ''
        print(f'{name}{default}: {target["kind"]} {location} [{target.get("classification", "unclassified")}] '
              f'{"OK" if ok else "UNREACHABLE: " + why}')


def ls(args):
    _, target = pick(load(), args.target)
    if target['kind'] == 'folder':
        base = Path(target['path']) / (args.subpath or '')
        if not base.exists():
            die(f'{base} does not exist')
        for p in sorted(base.iterdir()):
            print(p.name + ('/' if p.is_dir() else ''))
    else:
        subprocess.run(['rclone', 'lsf', f'{target["remote"].rstrip("/")}/{args.subpath or ""}'])


def init(_):
    if CONFIG.exists():
        print(f'config already at {CONFIG}')
        return
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    CONFIG.write_text(json.dumps(EXAMPLE, indent=2) + '\n')
    print(f'example written to {CONFIG}: edit the paths/remotes')


parser = argparse.ArgumentParser()
sub = parser.add_subparsers(dest='command', required=True)
sub.add_parser('list').set_defaults(run=list_targets)
sub.add_parser('init').set_defaults(run=init)
p = sub.add_parser('push')
p.add_argument('sources', nargs='+')
p.add_argument('--topic', required=True)
p.add_argument('--target')
p.add_argument('--project')
p.add_argument('--sensitive', action='store_true')
p.set_defaults(run=push)
p = sub.add_parser('ls')
p.add_argument('subpath', nargs='?')
p.add_argument('--target')
p.set_defaults(run=ls)

args = parser.parse_args()
args.run(args)
