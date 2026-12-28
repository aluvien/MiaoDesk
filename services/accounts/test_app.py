import io
import json
import os
import tempfile
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from socketserver import ThreadingMixIn
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from unittest.mock import patch
from wsgiref.simple_server import WSGIRequestHandler, WSGIServer, make_server

import app


class QuietHandler(WSGIRequestHandler):
    def log_message(self, *args):
        pass


class ThreadedServer(ThreadingMixIn, WSGIServer):
    daemon_threads = True


class Accounts(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        env = patch.dict(os.environ, MIAODESK_DB=temp.name + '/test.db', MIAODESK_TRUST_PROXY='0')
        env.start()
        self.addCleanup(env.stop)
        self.password = app.secrets.token_urlsafe()
        with closing(app.database()) as db, db:
            app.init(db)
            for user in ['alice', 'bob']:
                app.create(db, user, self.password)

    def post(self, path='miaodesk/sync', token='', status=200, **data):
        body = json.dumps(data).encode()
        env = {'REQUEST_METHOD': 'POST', 'PATH_INFO': '/api/' + path,
               'CONTENT_LENGTH': str(len(body)), 'wsgi.input': io.BytesIO(body),
               'HTTP_AUTHORIZATION': 'Bearer ' + token}
        response = app.application(env, lambda s, h: self.assertEqual(int(s[:3]), status))
        return json.loads(response[0])

    def login(self, user, device):
        return self.post('login', username=user, password=self.password,
                         uuid='install'+device, id=device,
                         deviceInfo={'os': 'ios', 'name': '手机'})['access_token']

    def instance_login(self, instance_id, route, name, **options):
        return self.post('login', username='alice', password=self.password,
                         uuid='shared-machine', id=route, instance_id=instance_id,
                         deviceInfo={'name': name, 'os': 'macOS'}, **options)['access_token']

    def test_single_device_refresh_is_scoped_to_owner_and_key(self):
        viewer = self.login('alice', '30')
        remote = self.login('alice', '40')
        outsider = self.login('bob', '50')
        full = self.post(token=viewer, include_saved=True)
        self.assertIn('get_device_v1', full['capabilities'])
        key = next(d['device_key'] for d in full['devices'] if d['id'] == '40')
        other_key = self.post(token=outsider, include_saved=True)['current_device_key']
        result = self.post(token=viewer, op='get_device', device_key=key, previews=True)
        self.assertEqual(set(result), {'owner', 'device_key', 'device'})
        self.assertEqual((result['owner'], result['device']['id']), ('alice', '40'))
        expected = next(d for d in self.post(token=viewer, include_saved=True, previews=True)['devices'] if d['device_key'] == key)
        self.assertEqual(result['device'], expected)
        self.assertIsNone(self.post(token=viewer, op='get_device', device_key=other_key)['device'])
        self.post(token=viewer, op='get_device', device_key='bad', status=400)
        self.post(token=viewer, op='remove_device', device_key=key)
        self.assertIsNone(self.post(token=viewer, op='get_device', device_key=key)['device'])
        self.post(token=remote, status=401)

    def test_instances_keep_independent_routes_previews_and_status(self):
        a, b = 'a' * 32, 'b' * 32
        first = self.instance_login(a, '123456789', 'A', controllable=True)
        second = self.instance_login(b, '1234567890', 'B', controllable=False)
        viewer = self.login('alice', '30')
        def rows():
            result = self.post(token=viewer, previews=True, include_saved=True)
            return {d['system_name']: d for d in result['devices']}
        self.post(token=first, instance_id=a, wallpaper='/9j/4P/Z', deviceInfo={'cpu': 'CPU A'})
        self.post(token=second, instance_id=b, wallpaper='/9j/4f/Z', deviceInfo={'cpu': 'CPU B'})
        initial = rows()
        self.assertNotEqual(initial['A']['device_key'], initial['B']['device_key'])
        self.assertEqual(initial['A']['wallpaper'], '/9j/4P/Z')
        self.assertFalse(initial['B']['online'])
        self.assertNotIn('wallpaper', initial['B'])
        self.post(token=viewer, op='rename_device', device_key=initial['A']['device_key'], custom_name='甲')
        for active in (b, a, b):
            for token, instance in ((first, a), (second, b)):
                self.post(token=token, instance_id=instance, controllable=instance == active)
                self.post(token=token, instance_id=instance)
            current = rows()
            for label, instance, route, preview in [('A', a, '123456789', '/9j/4P/Z'),
                                                   ('B', b, '1234567890', '/9j/4f/Z')]:
                row = current[label]
                self.assertEqual((row['device_key'], row['id'], row['cpu'], row['online']),
                                 (initial[label]['device_key'], route, 'CPU ' + label, instance == active))
                self.assertEqual(row.get('wallpaper'), preview if instance == active else None)
            self.assertEqual((current['A']['custom_name'], current['B']['custom_name']), ('甲', ''))
        with closing(app.database()) as db:
            now = int(time.time())
            self.assertEqual(app.operations.accounts(db, now, 'alice')[0]['online_count'], 2)
            self.assertEqual({r['id'] for r in app.operations.current_devices(db, now) if r['online']},
                             {'30', '1234567890'})
        self.post(token=viewer, op='remove_device', device_key=initial['A']['device_key'])
        self.post(token=first, instance_id=a, status=401)
        self.assertEqual(rows()['B']['wallpaper'], '/9j/4f/Z')

    def test_duplicate_routes_and_route_changes_do_not_redirect_existing_sessions(self):
        a, b = 'a' * 32, 'b' * 32
        first = self.instance_login(a, '10', 'A', controllable=True)
        second = self.instance_login(b, '10', 'B', controllable=True)
        for token, instance in ((first, a), (second, b)):
            self.post(token=token, instance_id=instance, wallpaper='/9j/4P/Z')
        for saved in (True, False):
            rows = self.post(token=first, instance_id=a, include_saved=saved, previews=True)['devices']
            self.assertEqual(len(rows), 2)
            self.assertTrue(all(d['route_conflict'] and not d['online'] and 'wallpaper' not in d for d in rows))
        result = self.post(token=first, instance_id=a, include_saved=True)
        key = result['current_device_key']
        self.post('logout', second)
        self.assertTrue(all(d['route_conflict'] for d in self.post(
            token=first, instance_id=a, include_saved=True)['devices']))
        conflicting = self.post(token=first, instance_id=a, include_saved=True)['devices'][0]
        single = self.post(token=first, instance_id=a, op='get_device',
                           device_key=conflicting['device_key'])['device']
        self.assertTrue(single['route_conflict'])
        self.assertFalse(single['online'])
        result = self.post(token=first, instance_id=a, device_id='11', include_saved=True,
                           op='put', id='42', revision=0)
        self.assertEqual((result['current_device_id'], result['current_device_key']), ('11', key))
        self.assertEqual(result['favorites'][0]['id'], '42')
        self.assertEqual({d['id']: d['online'] for d in result['devices']}, {'10': False, '11': True})
        replacement = self.instance_login(a, '12', 'A')
        self.post(token=first, instance_id=a, device_id='10', status=401)
        self.post(token=replacement, instance_id=b, status=401)
        self.post(token=replacement, status=401)
        self.post('currentUser', replacement, uuid='shared-machine', id='13', instance_id=a, controllable=True)
        result = self.post(token=replacement, instance_id=a, include_saved=True)
        self.assertEqual((result['current_device_id'], result['current_device_key']), ('13', key))
        self.assertTrue(next(d for d in result['devices'] if d['id'] == '13')['online'])

    def test_legacy_claim_requires_matching_live_token_uuid_and_route(self):
        a, b = 'a' * 32, 'b' * 32
        legacy = self.login('alice', '10')
        old = self.post(token=legacy, include_saved=True, wallpaper='/9j/4P/Z',
                        deviceInfo={'cpu': 'Mac'})['current_device_key']
        self.post(token=legacy, op='rename_device', device_key=old, custom_name='旧名')
        for fields in ({'uuid': 'other', 'device_id': '10'}, {'uuid': 'install10', 'device_id': '20'},
                       {'uuid': 'install10'}, {'device_id': '10'}):
            self.post(token=legacy, instance_id=a, status=401, **fields)
        with closing(app.database()) as db, db:
            db.execute('ALTER TABLE sessions DROP COLUMN uuid_hash')
            db.execute('ALTER TABLE sessions DROP COLUMN controllable')
            app.init(db)
            app.init(db)
        for _ in range(2):
            result = self.post(token=legacy, instance_id=a, uuid='install10', device_id='10',
                               controllable=True, include_saved=True, previews=True)
            self.assertEqual(result['current_device_key'], old)
            self.assertEqual(len(result['devices']), 1)
            row = result['devices'][0]
            self.assertEqual((row['custom_name'], row['cpu'], row['wallpaper']), ('旧名', 'Mac', '/9j/4P/Z'))
        self.post(token=legacy, instance_id=b, uuid='install10', device_id='10', status=401)
        self.post(token=legacy, uuid='install10', status=401)
        with closing(app.database()) as db:
            self.assertEqual(db.execute('PRAGMA integrity_check').fetchone()[0], 'ok')
            self.assertEqual(db.execute('PRAGMA foreign_key_check').fetchall(), [])

    def test_legacy_claim_keeps_unique_route_on_shared_hardware(self):
        sibling = self.login('alice', '10')
        current = self.post('login', username='alice', password=self.password, uuid='install10',
                            id='20', deviceInfo={'os': 'macos', 'name': 'Mac'})['access_token']
        key = self.post(token=current, include_saved=True)['current_device_key']
        self.post('currentUser', current, uuid='install10', id='20', instance_id='a' * 32)
        other = self.post(token=sibling, include_saved=True)
        self.assertNotEqual(other['current_device_key'], key)
        result = self.post(token=current, instance_id='a' * 32, include_saved=True)
        self.assertEqual(result['current_device_key'], key)
        self.assertEqual({row['id']: row['route_conflict'] for row in result['devices']},
                         {'10': False, '20': False})

    def test_legacy_claim_cannot_inherit_shared_machine_details(self):
        old = self.login('alice', '10')
        self.post(token=old, deviceInfo={'cpu': 'Original'})
        current = self.post('login', username='alice', password=self.password,
                            uuid='install10', id='20')['access_token']
        self.post('currentUser', current, uuid='install10', id='20', instance_id='a' * 32, status=401)

    def test_ambiguous_legacy_devices_require_reauthentication_and_explicit_removal(self):
        first, second = self.login('alice', '10'), self.login('alice', '10')
        old = self.post(token=first, include_saved=True)['current_device_key']
        self.post(token=first, op='rename_device', device_key=old, custom_name='旧名')
        for token, instance in ((first, 'a' * 32), (second, 'b' * 32)):
            self.post('currentUser', token, instance_id=instance, uuid='install10', id='10', status=401)
        instance = 'b' * 32
        new = self.post('login', username='alice', password=self.password, uuid='install10',
                        id='10', instance_id=instance, controllable=True)['access_token']
        result = self.post(token=new, instance_id=instance, include_saved=True)
        self.assertNotEqual(result['current_device_key'], old)
        rows = {d['device_key']: d for d in result['devices']}
        self.assertEqual(rows[old]['custom_name'], '旧名')
        self.assertEqual(rows[result['current_device_key']]['custom_name'], '')
        self.assertTrue(all(d['route_conflict'] and not d['online'] for d in rows.values()))
        result = self.post(token=new, instance_id=instance, include_saved=True,
                           op='remove_device', device_key=old)
        self.assertEqual(len(result['devices']), 1)
        self.assertTrue(result['devices'][0]['online'])
        for token in (first, second):
            self.post(token=token, status=401)

    def test_default_name_fallback_and_manual_name(self):
        instance = 'a' * 32
        token = self.instance_login(instance, '1234567890', '127.0.0.1:1234')
        def rename(**info):
            return self.post(token=token, instance_id=instance, deviceInfo=info,
                             include_saved=True)['devices'][0]
        for value in ('', ' \t ', '10.1.2.3', '192.168.1.1:8080', '::1', '2001:db8::1',
                      '[fe80::1%en0]:1234', 'localhost', 'LOCALHOST.local:80', 'mac.local:21118',
                      ':21118', '21118'):
            row = rename(name=value)
            self.assertEqual((row['name'], row['system_name']), ('1234567890', '1234567890'))
        row = rename(name='192.168.0.1', system_name='我的  Mac Pro')
        self.assertEqual(row['system_name'], '我的  Mac Pro')
        key = row['device_key']
        self.post(token=token, instance_id=instance, op='rename_device',
                  device_key=key, custom_name='127.0.0.1:21118')
        row = rename(name='New Name')
        self.assertEqual((row['custom_name'], row['system_name']), ('127.0.0.1:21118', 'New Name'))
        row = self.post(token=token, instance_id=instance, op='rename_device', device_key=key,
                        custom_name='', include_saved=True)['devices'][0]
        self.assertEqual((row['custom_name'], row['system_name']), ('', 'New Name'))
        for invalid in ('', 'a' * 31, 'A' * 32, 'g' * 32, None):
            self.post(token=token, instance_id=invalid, status=400)
        self.post(token=token, instance_id=instance, controllable=1, status=400)

    def test_wallpaper_is_by_session_and_only_online(self):
        a = self.login('alice', '10')
        b = self.login('alice', '20')
        other = self.login('bob', '30')
        jpeg = '/9j/4P/Z'
        self.post(token=a, wallpaper=jpeg)
        def devices(token):
            return {r['id']: r for r in self.post(token=token, previews=True)['devices']}
        self.assertEqual(devices(b)['10']['wallpaper'], jpeg)
        self.assertNotIn('10', devices(other))
        self.assertTrue(all('wallpaper' not in r for r in self.post(token=b)['devices']))
        self.post(token=a, wallpaper='/9j/4f/Z')
        self.assertEqual(devices(b)['10']['wallpaper'], '/9j/4f/Z')
        with patch('app.time.time', return_value=app.time.time()+181):
            row = devices(b)['10']
            self.assertFalse(row['online'])
            self.assertNotIn('wallpaper', row)
        self.post(token=a, wallpaper=None)
        self.assertNotIn('wallpaper', devices(b)['10'])
        self.post(token=a, wallpaper=jpeg)
        self.post('logout', a)
        self.assertNotIn('10', devices(b))
        with closing(app.database()) as db:
            self.assertEqual(db.execute('select count(*) from wallpapers').fetchone()[0], 0)

    def test_offline_preview_requires_explicit_opt_in_and_unique_legacy_session(self):
        host, other = self.login('alice', '10'), self.login('bob', '30')
        viewer = self.instance_login('a' * 32, '90', 'Viewer')
        self.post(token=host, wallpaper='/9j/4P/Z')
        query = dict(token=viewer, instance_id='a' * 32, include_saved=True, previews=True)
        with patch('app.time.time', return_value=time.time() + 181):
            row = next(d for d in self.post(**query)['devices'] if d['id'] == '10')
            self.assertTrue({'wallpaper', 'offline_wallpaper'}.isdisjoint(row))
            rows = self.post(**query, offline_previews=True)['devices']
            row = next(d for d in rows if d['id'] == '10')
            self.assertEqual((row['online'], row['offline_wallpaper']), (False, '/9j/4P/Z'))
            self.assertNotIn('wallpaper', row)
            rows = self.post(token=other, owner='alice', include_saved=True, previews=True,
                             offline_previews=True)['devices']
            self.assertNotIn('10', [d['id'] for d in rows])

    def test_offline_preview_isolates_instances_and_rejects_ambiguous_legacy_sessions(self):
        self.login('alice', '10')
        self.post(token=self.login('alice', '10'), wallpaper='/9j/4P/Z')
        mixed = self.post('login', username='alice', password=self.password,
                          uuid='shared-machine', id='11')['access_token']
        self.post(token=mixed, wallpaper='/9j/4P/Z')
        for key, route, jpeg in [('b' * 32, '20', '/9j/4P/Z'), ('c' * 32, '21', '/9j/4f/Z')]:
            host = self.instance_login(key, route, 'Mac', controllable=True)
            self.post(token=host, instance_id=key, wallpaper=jpeg)
        with patch('app.time.time', return_value=time.time() + 181):
            rows = self.post(token=self.login('alice', '90'), include_saved=True, previews=True,
                             offline_previews=True)['devices']
        devices = {d['id']: d for d in rows}
        for route in ('10', '11'):
            self.assertIsNone(devices[route]['wallpaper'])
            self.assertNotIn('offline_wallpaper', devices[route])
        self.assertEqual(devices['20']['offline_wallpaper'], '/9j/4P/Z')
        self.assertEqual(devices['21']['offline_wallpaper'], '/9j/4f/Z')

    def test_offline_preview_excludes_expired_signed_out_and_inactive_hosts(self):
        now = int(time.time())
        with patch('app.time.time', return_value=now) as clock:
            self.post(token=self.login('alice', '10'), wallpaper='/9j/4P/Z')
            clock.return_value = now + 2592000 - 181
            self.post(token=self.login('alice', '20'), wallpaper='/9j/4P/Z', controllable=False)
            host = self.login('alice', '30')
            self.post(token=host, wallpaper='/9j/4P/Z')
            self.post('logout', host)
            clock.return_value = now + 2592000
            rows = self.post(token=self.login('alice', '90'), include_saved=True, previews=True,
                             offline_previews=True)['devices']
            self.assertEqual({d['id'] for d in rows if d.get('wallpaper', True) is None}, {'10', '20', '30'})
            self.assertFalse(any('offline_wallpaper' in d for d in rows))

    def test_saved_devices_survive_logout_and_expiry_until_removed(self):
        a, b = self.login('alice', '10'), self.login('alice', '20')
        self.post('logout', a)
        self.assertEqual([r['id'] for r in self.post(token=b)['devices']], ['20'])
        result = self.post(token=b, include_saved=True)
        self.assertEqual([(d['id'], d['online']) for d in result['devices']],
                         [('20', True), ('10', False)])
        key = result['devices'][1]['device_key']
        with patch('app.time.time', return_value=app.time.time()+2592001):
            c = self.login('alice', '30')
            self.assertEqual(len(self.post(token=c, include_saved=True)['devices']), 3)
            self.post(token=c, op='remove_device', device_key=key)
            self.assertEqual({d['id'] for d in self.post(token=c, include_saved=True)['devices']},
                             {'20', '30'})

    def test_removal_is_scoped_and_revokes_only_target(self):
        a, b = self.login('alice', '10'), self.login('alice', '20')
        second = self.login('alice', '10')
        other = self.login('bob', '10')
        self.post(token=b, op='put', id='10', alias='家', revision=0)
        rows = self.post(token=b, include_saved=True)['devices']
        self.assertEqual(len(rows), 2)
        key = next(d['device_key'] for d in rows if d['id'] == '10')
        for token in (other, a):
            self.post(token=token, op='remove_device', device_key=key, status=400)
        result = self.post(token=b, include_saved=True, op='remove_device', device_key=key)
        self.assertEqual([d['id'] for d in result['devices']], ['20'])
        self.assertEqual(result['favorites'][0]['id'], '10')
        for token in (a, second):
            self.post(token=token, status=401)
        self.assertEqual(self.post(token=other, include_saved=True)['devices'][0]['id'], '10')
        self.login('alice', '10')
        self.post(token=b, op='remove_device', device_key=key, status=400)

    def test_avatar_is_validated_private_and_can_be_cleared(self):
        import base64
        from PIL import Image
        a, b, other = self.login('alice', '10'), self.login('alice', '20'), self.login('bob', '30')
        for value in ['bad', '/9j/2Q==', 'A'*43696]:
            self.post(token=a, op='set_avatar', avatar_jpeg=value, status=400)
        output = io.BytesIO()
        Image.new('RGB', (120, 120), 'red').save(output, 'JPEG')
        encoded = base64.b64encode(output.getvalue()).decode()
        result = self.post(token=a, op='set_avatar', avatar_jpeg=encoded, include_saved=True)
        self.assertTrue(result['avatar_updated'])
        uploaded = self.post(token=b, include_saved=True)['avatar_jpeg']
        self.assertEqual(uploaded, result['avatar_jpeg'])
        self.assertEqual(Image.open(io.BytesIO(base64.b64decode(uploaded))).size, (120, 120))
        self.assertIsNone(self.post(token=other, include_saved=True)['avatar_jpeg'])
        self.post(token=b, op='set_avatar', avatar_jpeg=None)
        self.assertIsNone(self.post(token=a, include_saved=True)['avatar_jpeg'])

    def test_device_details_are_private_persistent_and_removed(self):
        a, b, other = self.login('alice', '10'), self.login('alice', '20'), self.login('bob', '30')
        info = {'name': 'System Mac', 'os': 'macOS', 'os_version': '15', 'cpu': 'CPU',
                'memory': '16 GB', 'gpu': 'GPU',
                'network_interfaces': [{'type': 'wifi', 'mac': 'aa:bb:cc:dd:ee:ff'}]}
        self.post(token=a, deviceInfo=info)
        self.post(token=b, op='put', id='10', alias='favorite', revision=0)
        rows = self.post(token=b, include_saved=True)['devices']
        row = next(d for d in rows if d['id'] == '10')
        key = row['device_key']
        self.assertEqual(self.post(token=a, include_saved=True)['current_device_key'], key)
        self.post(token=a, deviceInfo={'cpu': 'CPU'})
        self.assertEqual(next(d for d in self.post(token=b, include_saved=True)['devices']
                              if d['device_key'] == key)['system_name'], 'System Mac')
        self.assertEqual((row['system_name'], row['cpu'], row['os_version']), ('System Mac', 'CPU', '15'))
        self.assertEqual(row['network_interfaces'], info['network_interfaces'])
        self.assertGreater(row['last_sync'], 0)
        self.post(token=other, op='rename_device', device_key=key, custom_name='stolen', status=400)
        self.post(token=b, op='rename_device', device_key=key, custom_name='My Mac')
        self.post('logout', a)
        result = self.post(token=b, include_saved=True)
        row = next(d for d in result['devices'] if d['device_key'] == key)
        self.assertEqual((row['custom_name'], row['system_name'], row['cpu'], row['online']),
                         ('My Mac', 'System Mac', 'CPU', False))
        self.assertEqual(result['favorites'][0]['alias'], 'favorite')
        self.post(token=b, op='rename_device', device_key=key, custom_name='')
        self.assertEqual(next(d for d in self.post(token=b, include_saved=True)['devices']
                              if d['device_key'] == key)['custom_name'], '')
        self.post(token=b, op='remove_device', device_key=key)
        with closing(app.database()) as db:
            self.assertEqual(db.execute('SELECT count(*) FROM device_details').fetchone()[0], 0)
        self.assertEqual(self.post(token=b)['favorites'][0]['alias'], 'favorite')

    def test_tool_order_and_metadata_validation(self):
        a, b, other = self.login('alice', '10'), self.login('alice', '20'), self.login('bob', '30')
        default = self.post(token=a)['tool_order']
        order = list(reversed(default))
        self.post(token=a, op='set_tool_order', tool_order=order)
        self.assertEqual(self.post(token=b)['tool_order'], order)
        self.assertEqual(self.post(token=other)['tool_order'], default)
        for invalid in (order[:-1], [order[0]] * 6, order[:-1] + ['unknown']):
            self.post(token=a, op='set_tool_order', tool_order=invalid, status=400)
        self.post(token=a, deviceInfo={'network_interfaces': [{'type': 'wifi', 'mac': 'bad'}]}, status=400)
        self.assertEqual(self.post(token=b)['tool_order'], order)

    def test_last_hardware_sync_survives_heartbeats_logout_and_migration(self):
        a, b = self.login('alice', '10'), self.login('alice', '20')
        def device():
            return next(d for d in self.post(token=b, include_saved=True)['devices'] if d['id'] == '10')
        self.assertIsNone(device()['last_sync'])
        now = int(time.time())
        with patch('app.time.time', return_value=now + 10):
            self.post(token=a, deviceInfo={'cpu': 'CPU'})
        key = device()['device_key']
        with patch('app.time.time', return_value=now + 910):
            self.post(token=a)
            self.post(token=a, deviceInfo={'cpu': '', 'network_interfaces': []})
            self.post(token=b, op='rename_device', device_key=key, custom_name='Lab')
            self.post('logout', a)
            self.assertEqual(device()['last_sync'], now + 10)
        with closing(app.database()) as db, db:
            db.execute('ALTER TABLE device_details RENAME TO previous_device_details')
            db.execute('''CREATE TABLE device_details(
                owner TEXT NOT NULL, installation BLOB NOT NULL, custom_name TEXT NOT NULL DEFAULT '',
                metadata TEXT NOT NULL DEFAULT '{}', PRIMARY KEY(owner,installation),
                FOREIGN KEY(owner,installation) REFERENCES saved_devices(owner,installation) ON DELETE CASCADE)''')
            db.execute('''INSERT INTO device_details(owner,installation,custom_name,metadata)
                SELECT owner,installation,custom_name,metadata FROM previous_device_details''')
            db.execute('DROP TABLE previous_device_details')
            app.init(db)
            app.init(db)
        self.assertIsNone(device()['last_sync'])
        self.assertEqual(device()['custom_name'], 'Lab')

    def test_sync(self):
        a, b, other = self.login('alice', '10'), self.login('alice', '20'), self.login('bob', '30')
        self.assertEqual(self.post('currentUser', a, uuid='install10', id='10',
                                   deviceInfo={'name': 'Mac', 'os': 'macOS'})['name'], 'alice')
        self.post(token=a, op='put', id='42', alias='家里', revision=0)
        result = self.post(token=b)
        self.assertEqual({x['id'] for x in result['devices']}, {'10', '20'})
        self.assertEqual(next(x for x in result['devices'] if x['id'] == '10')['name'], 'Mac')
        self.assertEqual(result['favorites'][0]['alias'], '家里')
        self.post(token=b, op='put', id='42', alias='Mac', revision=0, status=409)
        self.post(token=b, op='put', id='42', alias='Mac', revision=1)
        self.assertEqual(self.post(token=a)['favorites'][0]['alias'], 'Mac')
        self.assertEqual(self.post(token=other, owner='alice')['favorites'], [])
        self.post(token=other, op='delete', id='42', revision=0)
        self.assertEqual(len(self.post(token=a)['favorites']), 1)
        self.post(token=b, op='delete', id='42', revision=2)
        self.assertEqual(self.post(token=a)['favorites'], [])
        self.post('logout', b)
        self.post(token=b, status=401)
        self.assertEqual(len(self.post(token=a)['devices']), 1)

    def test_rejections_and_expiry(self):
        self.post('login', username='alice', password='incorrect', uuid='x', id='1', status=401)
        self.post(status=401)
        token = self.login('alice', '11')
        self.post('currentUser', token, uuid='other', id='11', status=401)
        self.post(token=token, uuid='other', id='11', status=401)
        self.post(token=token, op='put', id='invalid@host', revision=0, status=400)
        self.post(token=token, op='put', id='42', alias='x'*129, revision=0, status=400)
        self.post(token=token, op='put', id='42', status=400)
        with patch('app.time.time', return_value=app.time.time()+2592001):
            self.post(token=token, status=401)

    def test_rate_limits_and_proxy(self):
        with closing(app.database()) as db:
            for _ in range(10):
                self.assertTrue(app.allow_login(db, 'ip1', 'alice', 100))
            self.assertFalse(app.allow_login(db, 'ip1', 'bob', 100))
            self.assertFalse(app.allow_login(db, 'ip2', 'alice', 100))
            self.assertTrue(app.allow_login(db, 'ip2', 'bob', 160))
        env = {'REMOTE_ADDR': '127.0.0.1', 'HTTP_X_REAL_IP': '192.0.2.10'}
        self.assertEqual(app.client_ip(env), '127.0.0.1')
        with patch.dict(os.environ, MIAODESK_TRUST_PROXY='1'):
            self.assertEqual(app.client_ip(env), '192.0.2.10')
            env['REMOTE_ADDR'] = '192.0.2.20'
            self.assertEqual(app.client_ip(env), '192.0.2.20')

    def test_http_concurrent_mutations(self):
        server = make_server('127.0.0.1', 0, app.application,
                             server_class=ThreadedServer, handler_class=QuietHandler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)
        base = 'http://127.0.0.1:' + str(server.server_port)

        def post(path, data, token=''):
            req = Request(base + '/api/' + path, json.dumps(data).encode(),
                          {'Content-Type': 'application/json', 'Authorization': 'Bearer ' + token})
            try:
                with urlopen(req, timeout=15) as response:
                    return response.status, json.load(response)
            except HTTPError as error:
                return error.code, json.load(error)

        status, result = post('login', {'username': 'alice', 'password': self.password,
                                       'uuid': 'http-install', 'id': '100',
                                       'deviceInfo': {'name': 'HTTP', 'os': 'linux'}})
        self.assertEqual(status, 200)
        token = result['access_token']
        self.assertEqual(post('currentUser', {'uuid': 'http-install', 'id': '100'}, token)[0], 200)
        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(lambda ident: post('miaodesk/sync',
                {'op': 'put', 'id': ident, 'alias': ident, 'revision': 0}, token), ['1', '2']))
        self.assertEqual(sorted(status for status, _ in results), [200, 409])
        status, result = post('miaodesk/sync', {}, token)
        self.assertEqual((status, result['revision'], len(result['favorites'])), (200, 1, 1))
        self.assertEqual(post('logout', {}, token)[0], 200)
        self.assertEqual(post('miaodesk/sync', {}, token)[0], 401)


if __name__ == '__main__':
    unittest.main()
