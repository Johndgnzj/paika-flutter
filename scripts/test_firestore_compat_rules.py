#!/usr/bin/env python3
"""Verify the additive, read-only manual-grant bridge on the demo emulator."""
import unittest
from test_firestore_rules import ROOT, request, put, auth


class CompatibilityBridgeTests(unittest.TestCase):
    def setUp(self):
        status, data = request('DELETE', f'/emulator/v1/{ROOT}', identity='owner')
        self.assertEqual(status, 200, data)
        self.owner = auth('alice')
        self.other = auth('bob')
        self.admin = auth('operator', admin=True)
        self.entitlement = 'users/alice/entitlements/pro'
        self.assertEqual(put(self.entitlement, {'active': True, 'revoked': False})[0], 200)

    def get(self, path, identity=None):
        return request('GET', f'/v1/{ROOT}/{path}', identity=identity)[0]

    def test_owner_can_read_own_pro(self):
        self.assertEqual(self.get(self.entitlement, self.owner), 200)

    def test_other_account_and_unauthenticated_cannot_read_pro(self):
        for identity in [self.other, None]:
            self.assertEqual(self.get(self.entitlement, identity), 403)

    def test_admin_can_read_pro(self):
        self.assertEqual(self.get(self.entitlement, self.admin), 200)

    def test_no_client_can_grant_or_revoke_pro(self):
        for identity in [self.owner, self.other, self.admin, None]:
            self.assertEqual(put(self.entitlement, {'active': False}, identity)[0], 403)

    def test_missing_config_is_readable_only_to_signed_in_accounts(self):
        self.assertEqual(self.get('config/accessControl', self.owner), 404)
        self.assertEqual(self.get('config/accessControl'), 403)

    def test_config_is_not_client_writable(self):
        for identity in [self.owner, self.admin]:
            self.assertEqual(put('config/accessControl', {'mode': 'enforced'}, identity)[0], 403)

    def test_config_and_entitlement_lists_remain_closed(self):
        self.assertEqual(self.get('config', self.owner), 403)
        self.assertEqual(self.get('users/alice/entitlements', self.owner), 403)

    def test_legacy_game_and_player_writes_are_preserved(self):
        self.assertEqual(put('users/alice/games/g1',
            {'id': 'g1', 'status': 'playing', 'players': []}, self.owner)[0], 200)
        self.assertEqual(put('users/alice/playerProfiles/p1',
            {'name': '牌友', 'emoji': '🀄'}, self.owner)[0], 200)
        self.assertEqual(put('users/alice/playerProfiles/p1',
            {'name': '其他人不可修改', 'emoji': '🀄'}, self.other)[0], 403)


if __name__ == '__main__':
    unittest.main(verbosity=2)
