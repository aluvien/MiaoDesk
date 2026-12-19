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
