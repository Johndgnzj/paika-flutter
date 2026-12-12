import argparse
import hashlib
import importlib.util
import io
import json
import tarfile
import tempfile
import unittest
import urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]


def load(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts' / f'{name}.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


hosting = load('hosting_release')
checkpoint = load('release_checkpoint')


class ReleaseSafetyTests(unittest.TestCase):
    def args(self, output, **changes):
        values = dict(action='promote', project='demo-project', site='demo-site', version='new',
                      expected_live='old', backup=None, restore_drill=None, output=output, execute=True)
        return argparse.Namespace(**{**values, **changes})

    def test_dry_run_never_contacts_cloud(self):
        with patch.object(hosting, 'firebase') as cloud:
            result = hosting.release(self.args('unused', execute=False))
            self.assertTrue(result['dryRun'])
            cloud.assert_not_called()

    def test_promotion_without_backup_stops_before_cloud(self):
        with patch.object(hosting, 'firebase') as cloud:
            with self.assertRaises(ValueError):
                hosting.release(self.args('unused'))
            cloud.assert_not_called()

    def test_changed_live_stops_before_any_mutation(self):
        with tempfile.TemporaryDirectory() as directory:
            with patch.object(hosting, 'firebase', return_value={'channels': [
                {'name': 'sites/demo-site/channels/live', 'release': {'version': {'name': 'sites/demo-site/versions/unreviewed'}}}
            ]}) as cloud, patch.object(hosting, 'token') as auth:
                with self.assertRaises(ValueError):
                    hosting.release(self.args(directory, backup='provided', restore_drill='provided'))
                self.assertEqual(cloud.call_count, 1)
                auth.assert_not_called()

    def test_backup_must_be_ready_fresh_and_retained(self):
        now = datetime.now(timezone.utc)
        valid = {'state': 'READY', 'database': 'projects/p/databases/(default)',
                 'snapshotTime': (now-timedelta(hours=1)).isoformat(),
                 'expireTime': (now+timedelta(days=30)).isoformat()}
        hosting.validate_backup(valid, 'p', now)
        for changes in [{'state': 'CREATING'}, {'database': 'projects/other/databases/(default)'},
                        {'snapshotTime': (now-timedelta(days=2)).isoformat()},
                        {'expireTime': (now+timedelta(days=1)).isoformat()}]:
            with self.assertRaises(ValueError):
                hosting.validate_backup({**valid, **changes}, 'p', now)

    def test_restore_drill_must_use_a_separate_database(self):
        with self.assertRaises(ValueError):
            hosting.validate_drill({'backupResource': 'backup', 'checksPassed': True,
                'targetDatabase': 'projects/p/databases/(default)'}, 'backup', 'p')

    def test_deployed_rules_support_legacy_release_name_only_on_not_found(self):
        calls = []
        def fetch(url, access_token):
            calls.append(url)
            if url.endswith('/(default)'):
                raise urllib.error.HTTPError(url, 404, 'not found', {}, None)
            if '/releases/' in url:
                return {'rulesetName': 'projects/p/rulesets/r1'}
            return {'source': {'files': [{'content': 'actual rules'}]}}
        with patch.object(hosting, 'api', side_effect=fetch):
            release, rules = hosting.deployed_rules('p', 'test')
        self.assertEqual(release['rulesetName'], 'projects/p/rulesets/r1')
        self.assertEqual(len(calls), 3)
        self.assertIn('source', rules)

    def test_rules_permission_error_never_falls_back_to_other_release(self):
        with patch.object(hosting, 'api', side_effect=urllib.error.HTTPError('url', 403, 'denied', {}, None)) as cloud:
            with self.assertRaises(urllib.error.HTTPError):
                hosting.deployed_rules('p', 'test')
            self.assertEqual(cloud.call_count, 1)

    def test_rules_from_another_project_are_rejected(self):
        with patch.object(hosting, 'api', return_value={'rulesetName': 'projects/other/rulesets/r1'}):
            with self.assertRaises(ValueError):
                hosting.deployed_rules('p', 'test')

    def test_live_identifier_accepts_both_canonical_prefixes(self):
        for name in ['sites/site/versions/abc', 'projects/project/sites/site/versions/abc']:
            self.assertEqual(hosting.live_version({'channels': [{'name': 'sites/site/channels/live',
                'release': {'version': {'name': name}}}]}, 'site'), 'abc')

    def test_success_preserves_old_before_promoting_immutable_new(self):
        with tempfile.TemporaryDirectory() as directory:
            now = datetime.now(timezone.utc)
            backup_name = 'projects/demo-project/locations/asia-east1/backups/backup-id'
            target = 'projects/demo-project/databases/rollback-drill-test'
            drill = Path(directory) / 'drill.json'
            drill.write_text(json.dumps({'backupResource': backup_name, 'checksPassed': True, 'targetDatabase': target}))
            state = {'live': 'old', 'channel': None}
            commands = []
            def cloud(project, *args):
                commands.append(args)
                if args[0] == 'hosting:channel:list':
                    channels = [{'name': 'sites/demo-site/channels/live', 'release': {'version': {'name': f'sites/demo-site/versions/{state["live"]}'}}}]
                    if state['channel']:
                        channels.append({'name': 'sites/demo-site/channels/' + state['channel'],
                            'release': {'version': {'name': 'sites/demo-site/versions/old'}}})
                    return {'channels': channels}
                if args[0] == 'hosting:channel:create': state['channel'] = args[1]
                if args[0] == 'hosting:clone' and args[2].endswith(':live'): state['live'] = 'new'
            def fetch(url, access_token):
                if '/releases/' in url: return {'rulesetName': 'projects/demo-project/rulesets/r1'}
                if '/rulesets/' in url: return {'source': {'files': [{'name': 'firestore.rules', 'content': 'saved actual rules'}]}}
                if '/backups/' in url: return {'state': 'READY', 'database': 'projects/demo-project/databases/(default)',
                    'snapshotTime': (now-timedelta(hours=1)).isoformat(), 'expireTime': (now+timedelta(days=30)).isoformat()}
                return {'name': target}
            with patch.object(hosting, 'firebase', side_effect=cloud), patch.object(hosting, 'token', return_value='not-a-real-token'), patch.object(hosting, 'api', side_effect=fetch):
                result = hosting.release(self.args(str(Path(directory)/'receipts'), backup=backup_name, restore_drill=str(drill)))
            clones = [cmd for cmd in commands if cmd[0] == 'hosting:clone']
            self.assertEqual(len(clones), 2)
            self.assertEqual(clones[0][1], 'demo-site:@old')
            self.assertEqual(clones[1][1:], ('demo-site:@new', 'demo-site:live'))
            self.assertEqual(result['status'], 'verified')
            self.assertTrue(Path(result['receipt']).exists())

    def test_failed_preservation_never_deploys_new(self):
        with tempfile.TemporaryDirectory() as directory:
            commands = []
            def cloud(project, *args):
                commands.append(args)
                if args[0] == 'hosting:channel:list': return {'channels': [{'name': 'sites/demo-site/channels/live',
                    'release': {'version': {'name': 'sites/demo-site/versions/old'}}}]}
                if args[0] == 'hosting:clone': raise RuntimeError('backup clone failed')
            def fetch(url, access_token):
                return {'rulesetName': 'projects/demo-project/rulesets/r1'} if '/releases/' in url else {'source': {'files': []}}
            with patch.object(hosting, 'firebase', side_effect=cloud), patch.object(hosting, 'token', return_value='test'), patch.object(hosting, 'api', side_effect=fetch):
                with self.assertRaises(RuntimeError):
                    hosting.release(self.args(directory, action='rollback'))
            self.assertFalse(any(cmd[-1] == 'demo-site:live' for cmd in commands))

    def test_checkpoint_verification_rejects_corruption(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root/'working-tree.tar.gz').write_bytes(b'corrupted')
            (root/'manifest.json').write_text(json.dumps({'artifacts': {'working-tree.tar.gz': 'wrong'}, 'files': {}}))
            with self.assertRaises(ValueError): checkpoint.verify(root)

    def test_checkpoint_extract_never_overwrites_existing_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root/'working-tree.tar.gz'
            with tarfile.open(archive, 'w:gz') as out:
                info = tarfile.TarInfo('source.txt'); info.size = 4
                out.addfile(info, io.BytesIO(b'data'))
            (root/'manifest.json').write_text(json.dumps({'artifacts': {'working-tree.tar.gz': hashlib.sha256(archive.read_bytes()).hexdigest()},
                'files': {'source.txt': {'sha256': hashlib.sha256(b'data').hexdigest()}}}))
            existing = root/'existing'; existing.mkdir()
            with self.assertRaises(ValueError): checkpoint.verify(root, existing)
            fresh = root/'fresh'
            self.assertEqual(checkpoint.verify(root, fresh), 1)
            self.assertEqual((fresh/'source.txt').read_bytes(), b'data')


if __name__ == '__main__':
    unittest.main()
