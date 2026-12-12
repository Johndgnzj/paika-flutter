#!/usr/bin/env python3
"""Exercise real Rules on a loopback demo emulator. Never contacts a live project."""
import base64
import json
import os
import re
import time
import unittest
import urllib.error
import urllib.request

PROJECT = 'demo-paika-access'
HOST = os.environ.get('FIRESTORE_EMULATOR_HOST', '')
ROOT = f'projects/{PROJECT}/databases/(default)/documents'


def value(item):
    if isinstance(item, bool):
        return {'booleanValue': item}
    if isinstance(item, int):
        return {'integerValue': str(item)}
    if isinstance(item, dict):
        return {'mapValue': {'fields': fields(item)}}
    if isinstance(item, list):
        return {'arrayValue': {'values': [value(i) for i in item]}}
    if item is None:
        return {'nullValue': None}
    return {'stringValue': item}


def fields(data):
    return {key: value(item) for key, item in data.items()}


def auth(uid, admin=False):
    # Unsigned Auth emulator tokens are accepted ONLY by the Firestore emulator.
    def encode(data):
        return base64.urlsafe_b64encode(json.dumps(data).encode()).decode().rstrip('=')
    now = int(time.time())
    payload = {'aud': PROJECT, 'iss': f'https://securetoken.google.com/{PROJECT}',
               'sub': uid, 'user_id': uid, 'iat': now, 'exp': now + 3600,
               'firebase': {'identities': {}, 'sign_in_provider': 'custom'}, 'admin': admin}
    return encode({'alg': 'none', 'typ': 'JWT'}) + '.' + encode(payload) + '.'


def request(method, path, body=None, identity=None):
    if not re.fullmatch(r'(localhost|127\.0\.0\.1):[0-9]+', HOST):
        raise RuntimeError('FIRESTORE_EMULATOR_HOST must name a loopback emulator; live access is forbidden')
    headers = {'Content-Type': 'application/json'}
    if identity:
        headers['Authorization'] = 'Bearer ' + identity
    req = urllib.request.Request(f'http://{HOST}{path}',
        data=None if body is None else json.dumps(body).encode(), headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=15) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        with error:
            return error.code, json.load(error)


def put(path, data, identity='owner'):
    return request('PATCH', f'/v1/{ROOT}/{path}', {'fields': fields(data)}, identity)


class AuthorizationRulesTests(unittest.TestCase):
    def setUp(self):
        status, response = request('DELETE', f'/emulator/v1/{ROOT}', identity='owner')
        self.assertEqual(status, 200, response)
        self.owner = auth('alice')
        self.admin = auth('operator', admin=True)

    def config(self, mode='enforced', **changes):
        data = {'schemaVersion': 1, 'mode': mode, 'features': {}, 'revision': 0, **changes}
        self.assertEqual(put('config/accessControl', data)[0], 200)
        return data

    def grant(self, **data):
        self.assertEqual(put('users/alice/entitlements/pro', data)[0], 200)

    def player_write(self, identity=None):
        return put('users/alice/playerProfiles/p1', {'name': '牌友', 'emoji': '🀄'}, identity or self.owner)[0]

    def audited(self, target, after, before=None):
        audit_id = 'A' * 20
        after = {**after, 'schemaVersion': 1, 'revision': after.get('revision', 1),
                 'updatedBy': 'operator', 'auditId': audit_id}
        audit = {'actorUid': 'operator', 'target': target, 'reason': 'Rollback drill',
                 'before': before or {}, 'after': after}
        return request('POST', f'/v1/{ROOT}:commit', {'writes': [
            {'update': {'name': f'{ROOT}/{target}', 'fields': fields(after)},
             'updateTransforms': [{'fieldPath': 'updatedAt', 'setToServerValue': 'REQUEST_TIME'}]},
            {'update': {'name': f'{ROOT}/accessAudit/{audit_id}', 'fields': fields(audit)},
             'updateTransforms': [{'fieldPath': 'at', 'setToServerValue': 'REQUEST_TIME'},
                                  {'fieldPath': 'after.updatedAt', 'setToServerValue': 'REQUEST_TIME'}]},
        ]}, self.admin)

    def test_absent_config_preserves_old_client_writes(self):
        self.assertEqual(self.player_write(), 200)

    def test_unauthenticated_write_denied(self):
        self.assertEqual(put('users/alice/playerProfiles/p1', {'name': 'x', 'emoji': 'x'}, None)[0], 403)

    def test_owner_cannot_grant_self_or_change_global_policy(self):
        self.assertEqual(put('users/alice/entitlements/pro', {'active': True}, self.owner)[0], 403)
        self.assertEqual(put('config/accessControl', {'mode': 'legacy'}, self.owner)[0], 403)

    def test_enforced_mode_denies_ungranted_players_but_preserves_core_game_writes(self):
        self.config()
        self.assertEqual(self.player_write(), 403)
        self.assertEqual(put('users/alice/games/g1', {'id': 'g1', 'status': 'playing', 'players': []}, self.owner)[0], 200)

    def test_personal_grant_allows_player_writes(self):
        self.config()
        self.grant(features={'playerManagement': True, 'statistics': False})
        self.assertEqual(self.player_write(), 200)

    def test_active_grant_is_backward_compatible(self):
        self.config()
        self.grant(active=True)
        self.assertEqual(self.player_write(), 200)

    def test_explicit_personal_denial_overrides_active(self):
        self.config()
        self.grant(active=True, features={'playerManagement': False})
        self.assertEqual(self.player_write(), 403)

    def test_global_disable_overrides_individual_grant(self):
        self.config(features={'playerManagement': False})
        self.grant(active=True)
        self.assertEqual(self.player_write(), 403)

    def test_revocation_overrides_individual_grant(self):
        self.config()
        self.grant(revoked=True, features={'playerManagement': True})
        self.assertEqual(self.player_write(), 403)

    def test_unknown_schema_does_not_grant_access(self):
        self.config('legacy', schemaVersion=99)
        self.grant(active=True)
        self.assertEqual(self.player_write(), 403)

    def test_rollback_restores_old_writes_without_deleting_data(self):
        self.assertEqual(self.player_write(), 200)
        before = self.config()
        self.assertEqual(self.player_write(), 403)
        status, result = self.audited('config/accessControl', {'mode': 'legacy', 'features': {}}, before)
        self.assertEqual(status, 200, result)
        self.assertEqual(request('GET', f'/v1/{ROOT}/users/alice/playerProfiles/p1', identity=self.owner)[0], 200)
        self.assertEqual(self.player_write(), 200)

    def test_admin_without_atomic_audit_is_denied(self):
        self.assertEqual(put('config/accessControl', {'schemaVersion': 1, 'mode': 'enforced',
            'features': {}, 'revision': 1}, self.admin)[0], 403)

    def test_admin_can_create_audited_config(self):
        status, result = self.audited('config/accessControl', {'mode': 'legacy', 'features': {}})
        self.assertEqual(status, 200, result)

    def test_admin_can_create_audited_personal_override(self):
        status, result = self.audited('users/alice/entitlements/pro',
            {'overrideSource': 'manual', 'features': {'playerManagement': True}})
        self.assertEqual(status, 200, result)

    def test_manual_override_preserves_store_fields(self):
        before = {'active': True, 'source': 'app_store', 'revoked': False}
        self.grant(**before)
        status, result = self.audited('users/alice/entitlements/pro',
            {**before, 'overrideSource': 'manual', 'features': {'statistics': False}}, before)
        self.assertEqual(status, 200, result)

    def test_incorrect_audit_before_is_denied(self):
        before = {'active': True, 'source': 'app_store', 'revoked': False}
        self.grant(**before)
        status, result = self.audited('users/alice/entitlements/pro',
            {**before, 'overrideSource': 'manual', 'features': {'statistics': False}}, {})
        self.assertEqual(status, 403, result)

    def test_stale_revision_denied(self):
        before = self.config(revision=3)
        status, result = self.audited('config/accessControl',
            {'mode': 'legacy', 'features': {}, 'revision': 3}, before)
        self.assertEqual(status, 403, result)

    def test_audit_cannot_be_edited(self):
        self.assertEqual(put('accessAudit/immutable', {'actorUid': 'operator'})[0], 200)
        self.assertEqual(put('accessAudit/immutable', {'actorUid': 'operator'}, self.admin)[0], 403)


if __name__ == '__main__':
    unittest.main(verbosity=2)
