#!/usr/bin/env python3
"""Promote/roll back immutable Hosting versions, preserving live first. Dry-run by default."""
import argparse
import hashlib
import json
import re
import subprocess
import sys
import urllib.request
import urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path


def token():
    result = subprocess.run(['gcloud', 'auth', 'print-access-token'], capture_output=True, text=True)
    if result.returncode or not result.stdout.strip():
        raise RuntimeError('gcloud authentication is unavailable; no deployment performed')
    return result.stdout.strip()


def api(url, access_token):
    request = urllib.request.Request(url, headers={'Authorization': f'Bearer {access_token}'})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def deployed_rules(project, access_token):
    base = f'https://firebaserules.googleapis.com/v1/projects/{project}/releases/'
    try:
        release = api(base + 'cloud.firestore/(default)', access_token)
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
        # Projects deployed with older Firebase CLIs used the legacy release name.
        release = api(base + 'cloud.firestore', access_token)
    name = release['rulesetName']
    if not re.fullmatch(rf'projects/{re.escape(project)}/rulesets/[A-Za-z0-9_-]+', name):
        raise ValueError('Unexpected deployed Rules resource; refusing to deploy')
    return release, api(f'https://firebaserules.googleapis.com/v1/{name}', access_token)


def firebase(project, *arguments):
    result = subprocess.run(['firebase', *arguments, '--project', project, '--json', '--non-interactive'],
                            capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f'Firebase {arguments[0]} failed; inspect authenticated CLI diagnostics locally')
    data = json.loads(result.stdout)
    if data.get('status') != 'success':
        raise RuntimeError(f'Firebase {arguments[0]} did not report success')
    return data.get('result')


def live_version(channels, site):
    for channel in channels.get('channels', []):
        if channel.get('name', '').endswith('/channels/live'):
            name = channel.get('release', {}).get('version', {}).get('name', '')
            match = re.fullmatch(rf'(?:projects/[^/]+/)?sites/{re.escape(site)}/versions/([A-Za-z0-9_-]+)', name)
            if match:
                return match.group(1)
    raise ValueError('Could not resolve the live Hosting version; refusing to deploy')


def validate_backup(backup, project, now):
    if backup.get('state') != 'READY' or backup.get('database') != f'projects/{project}/databases/(default)':
        raise ValueError('Backup is not READY for the intended database')
    snapshot = datetime.fromisoformat(backup['snapshotTime'].replace('Z', '+00:00'))
    expiry = datetime.fromisoformat(backup['expireTime'].replace('Z', '+00:00'))
    if now - snapshot > timedelta(days=1) or snapshot > now or expiry - now < timedelta(days=7):
        raise ValueError('Backup must be at most 24 hours old and retained at least 7 more days')


def validate_drill(drill, backup_name, project):
    target = drill.get('targetDatabase', '')
    if (drill.get('backupResource') != backup_name or drill.get('checksPassed') is not True or
            not re.fullmatch(rf'projects/{re.escape(project)}/databases/rollback-drill-[a-z0-9-]+', target)):
        raise ValueError('An accepted restore drill of this backup into a separate database is required')
    return target


def release(args):
    for name in [args.project, args.site, args.version, args.expected_live]:
        if not re.fullmatch(r'[A-Za-z0-9_-]+', name):
            raise ValueError('Project, site and version identifiers must be plain identifiers')
    if args.version == args.expected_live:
        raise ValueError('Target version already equals expected live; no rollback/deployment needed')
    if not args.execute:
        return {'dryRun': True, 'action': args.action, 'project': args.project, 'site': args.site,
                'expectedLive': args.expected_live, 'targetVersion': args.version,
                'steps': ['check live version', 'save actual deployed Firestore rules',
                          'verify cloud backup and separate restore drill (promote only)',
                          'preserve live in 30-day rollback channel',
                          'recheck live version', 'clone immutable target version to live', 'verify live version']}
    if args.action == 'promote' and (not args.backup or not args.restore_drill):
        raise ValueError('Promotion requires --backup and --restore-drill; no deployment performed')
    now = datetime.now(timezone.utc)
    stamp = now.strftime('%Y%m%dT%H%M%SZ')
    output = Path(args.output) / f'{stamp}-{args.action}'
    output.mkdir(parents=True, exist_ok=False)
    receipt = {'action': args.action, 'project': args.project, 'site': args.site,
               'targetVersion': args.version, 'expectedLive': args.expected_live, 'status': 'checking'}
    receipt_path = output / 'receipt.json'
    def save():
        receipt_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    save()
    try:
        before = firebase(args.project, 'hosting:channel:list', '--site', args.site)
        if live_version(before, args.site) != args.expected_live:
            raise ValueError('Live has changed since review; refusing to overwrite it')
        access_token = token()
        rules_release, rules = deployed_rules(args.project, access_token)
        rules_path = output / 'deployed-firestore-rules.json'
        rules_path.write_text(json.dumps(rules, indent=2) + '\n')
        receipt['rulesetName'] = rules_release['rulesetName']
        receipt['rulesSha256'] = hashlib.sha256(rules_path.read_bytes()).hexdigest()
        if args.action == 'promote':
            if not re.fullmatch(rf'projects/{re.escape(args.project)}/locations/[a-z0-9-]+/backups/[A-Za-z0-9-]+', args.backup):
                raise ValueError('Backup resource does not match the intended project')
            backup = api(f'https://firestore.googleapis.com/v1/{args.backup}', access_token)
            validate_backup(backup, args.project, now)
            drill = json.loads(Path(args.restore_drill).read_text())
            target = validate_drill(drill, args.backup, args.project)
            restored = api(f'https://firestore.googleapis.com/v1/{target}', access_token)
            if restored.get('name') != target:
                raise ValueError('Restore drill target could not be confirmed')
            (output / 'data-backup.json').write_text(json.dumps(backup, indent=2) + '\n')
            (output / 'restore-drill.json').write_text(json.dumps(drill, indent=2) + '\n')
            receipt['backupResource'] = args.backup
        channel = f'rollback-{stamp.lower()}'
        firebase(args.project, 'hosting:channel:create', channel, '--site', args.site, '--expires', '30d')
        firebase(args.project, 'hosting:clone', f'{args.site}:@{args.expected_live}', f'{args.site}:{channel}')
        captured = firebase(args.project, 'hosting:channel:list', '--site', args.site)
        preserved = next((c for c in captured['channels'] if c['name'].endswith('/channels/' + channel)), {})
        if not preserved.get('release', {}).get('version', {}).get('name', '').endswith('/' + args.expected_live):
            raise ValueError('The previous live version was not preserved; refusing to deploy')
        receipt['rollbackChannel'] = channel
        receipt['rollbackVersion'] = args.expected_live
        receipt['status'] = 'rollback-point-preserved'
        save()
        if live_version(captured, args.site) != args.expected_live:
            raise ValueError('Live changed during backup; refusing to overwrite it')
        # These commands never touch Firestore data or deploy Security Rules.
        firebase(args.project, 'hosting:clone', f'{args.site}:@{args.version}', f'{args.site}:live')
        after = firebase(args.project, 'hosting:channel:list', '--site', args.site)
        if live_version(after, args.site) != args.version:
            raise ValueError('Hosting deployment result is uncertain; inspect the receipt before retrying')
        receipt['status'] = 'verified'
        save()
    except Exception as error:
        receipt['status'] = 'stopped'
        receipt['errorType'] = type(error).__name__
        save()
        raise
    return {'receipt': str(receipt_path), **receipt}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['promote', 'rollback'])
    parser.add_argument('--project', default='paika-13250')
    parser.add_argument('--site', default='paika-13250')
    parser.add_argument('--version', required=True)
    parser.add_argument('--expected-live', required=True)
    parser.add_argument('--backup')
    parser.add_argument('--restore-drill')
    parser.add_argument('--output', default='.release-backups/hosting')
    parser.add_argument('--execute', action='store_true')
    args = parser.parse_args()
    try:
        print(json.dumps(release(args), ensure_ascii=False, indent=2))
    except Exception as error:
        print(f'Release stopped: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
