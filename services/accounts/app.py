"""MiaoDesk account API. Serve behind the HTTPS reverse proxy only."""
import directory
import operations
import base64
import getpass
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import sqlite3
import sys
import time
from contextlib import closing
from http import HTTPStatus


MIN_PASSWORD_LENGTH = 8


def database():
    db = sqlite3.connect(os.environ['MIAODESK_DB'], timeout=5)
    db.row_factory = sqlite3.Row
    db.execute('PRAGMA foreign_keys=ON')
    return db


def init(db):
    db.executescript("""
        CREATE TABLE IF NOT EXISTS users(
          name TEXT PRIMARY KEY, salt BLOB NOT NULL, verifier BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS disabled_users(
          name TEXT PRIMARY KEY REFERENCES users(name));
        CREATE TABLE IF NOT EXISTS sessions(
          token BLOB PRIMARY KEY, owner TEXT NOT NULL REFERENCES users(name),
          installation BLOB NOT NULL, id TEXT NOT NULL, name TEXT NOT NULL,
          os TEXT NOT NULL, seen INTEGER NOT NULL, expires INTEGER NOT NULL);
        CREATE INDEX IF NOT EXISTS sessions_owner ON sessions(owner, installation);
        CREATE TABLE IF NOT EXISTS wallpapers(
          token BLOB PRIMARY KEY REFERENCES sessions(token) ON DELETE CASCADE,
          jpeg TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS favorites(
          owner TEXT NOT NULL REFERENCES users(name), id TEXT NOT NULL,
          alias TEXT NOT NULL, updated INTEGER NOT NULL, PRIMARY KEY(owner,id));
        CREATE TABLE IF NOT EXISTS revisions(
          owner TEXT PRIMARY KEY REFERENCES users(name), revision INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS login_attempts(
          ip BLOB NOT NULL, name BLOB NOT NULL, at INTEGER NOT NULL);
        CREATE INDEX IF NOT EXISTS attempts_time ON login_attempts(at);
    """)
    with db:
        db.execute('BEGIN IMMEDIATE')
        columns = {row[1] for row in db.execute('PRAGMA table_info(sessions)')}
        if 'uuid_hash' not in columns:
            db.execute('ALTER TABLE sessions ADD COLUMN uuid_hash BLOB')
        if 'controllable' not in columns:
            db.execute('ALTER TABLE sessions ADD COLUMN controllable INTEGER NOT NULL DEFAULT 1')
    operations.migrate(db)
    directory.migrate(db)


def digest(value):
    return hashlib.sha256(value.encode()).digest()


def verifier(password, salt):
    return hashlib.scrypt(password.encode(), salt=salt, n=2**17, r=8, p=1,
                          maxmem=192 * 1024 * 1024, dklen=32)


def field(data, key, limit, optional=False):
    value = data.get(key, '')
    if not isinstance(value, str) or len(value) > limit or (not optional and not value):
        raise ValueError(key)
    if not value.isprintable() and value:
        raise ValueError(key)
    return value


def device_id(data, key='id'):
    value = field(data, key, 32)
    if not re.fullmatch(r'[a-zA-Z0-9_-]+', value):
        raise ValueError(key)
    return value


def instance(data):
    if 'instance_id' not in data:
        return None
    value = field(data, 'instance_id', 32)
    if not re.fullmatch(r'[0-9a-f]{32}', value):
        raise ValueError('instance_id')
    return digest('instance:' + value)


def controllable(data, default):
    value = data.get('controllable', default)
    if type(value) is not bool:
        raise ValueError('controllable')
    return value


def system_name(value):
    if not isinstance(value, str) or len(value) > 128:
        raise ValueError('name')
    value = value.strip()
    if not value:
        return ''
    if not value.isprintable():
        raise ValueError('name')
    if (re.fullmatch(r'(?i:localhost)(?:\.local(?:domain)?)?\.?', value)
            or re.fullmatch(r'(?:\d+\.){3}\d+|\d+|[^\s:]*:\d+', value)
            or re.fullmatch(r'\[[^\]]+\](?::\d+)?', value)):
        return ''
    try:
        ipaddress.ip_address(value)
    except ValueError:
        return value
    return ''


def device_info(data):
    info = data.get('deviceInfo', {})
    if not isinstance(info, dict):
        raise ValueError('deviceInfo')
    name = system_name(info.get('system_name', '')) or system_name(info.get('name', ''))
    return name, field(info, 'os', 32, True)


def create(db, username, password, display_name=None):
    if (not re.fullmatch(r'[a-zA-Z0-9_.-]{3,64}', username)
            or not MIN_PASSWORD_LENGTH <= len(password) <= 256 or not password.isprintable()):
        raise ValueError('Invalid account name or password length')
    salt = secrets.token_bytes(16)
    db.execute('INSERT INTO users VALUES(?,?,?)',
               (username.lower(), salt, verifier(password, salt)))
    db.execute('INSERT INTO profiles(owner,created,display_name) VALUES(?,?,?)',
               (username.lower(), int(time.time()), display_name))


def user_payload(db, name):
    payload = {'name': name, 'status': 1}
    row = db.execute('SELECT display_name FROM profiles WHERE owner=?', (name,)).fetchone()
    if row and row['display_name'] is not None:
        payload['display_name'] = row['display_name']
    return payload


def client_ip(env):
    peer = env.get('REMOTE_ADDR', '')
    try:
        address = ipaddress.ip_address(peer)
        if os.environ.get('MIAODESK_TRUST_PROXY') == '1' and address.is_loopback:
            address = ipaddress.ip_address(env.get('HTTP_X_REAL_IP', ''))
        return str(address)
    except ValueError:
        return 'unknown'


def allow_login(db, ip, name, now):
    db.execute('BEGIN IMMEDIATE')
    db.execute('DELETE FROM login_attempts WHERE at<=?', (now - 60,))
    ip_hash, name_hash = digest(ip), digest(name)
    counts = db.execute('''SELECT count(*) AS total,
        coalesce(sum(ip=?),0) AS ip_count, coalesce(sum(name=?),0) AS name_count
        FROM login_attempts''', (ip_hash, name_hash)).fetchone()
    allowed = counts['total'] < 60 and counts['ip_count'] < 10 and counts['name_count'] < 10
    if allowed:
        db.execute('INSERT INTO login_attempts VALUES(?,?,?)', (ip_hash, name_hash, now))
    db.commit()
    return allowed


def login(db, data, now, ip):
    name = field(data, 'username', 64).lower()
    password = field(data, 'password', 256)
    uuid = digest(field(data, 'uuid', 256))
    installation = instance(data)
    available = controllable(data, installation is None)
    ident = device_id(data)
    device_name, device_os = device_info(data)
    if not allow_login(db, ip, name, now):
        return 429, {'error': 'Too many login attempts'}
    user = db.execute('SELECT * FROM users WHERE name=?', (name,)).fetchone()
    check = verifier(password, user['salt'] if user else bytes(16))
    if not user or not hmac.compare_digest(check, user['verifier']):
        return 401, {'error': 'Wrong credentials'}
    # A reset or suspension can finish while scrypt is running.
    db.execute('BEGIN IMMEDIATE')
    if not db.execute("""SELECT 1 FROM users WHERE name=? AND verifier=?
            AND NOT EXISTS(SELECT 1 FROM disabled_users WHERE name=?)""",
            (name, check, name)).fetchone():
        return 401, {'error': 'Wrong credentials'}
    token = secrets.token_urlsafe(32)
    db.execute('DELETE FROM sessions WHERE expires<=?', (now,))
    if installation is not None:
        # A previous login must never restore an obsolete route on its next heartbeat.
        for old in db.execute('SELECT token FROM sessions WHERE owner=? AND installation=?',
                              (name, installation)).fetchall():
            operations.close(db, now, 'replaced', name, old['token'])
    db.execute('''INSERT INTO sessions(token,owner,installation,id,name,os,seen,expires,uuid_hash,controllable)
        VALUES(?,?,?,?,?,?,?,?,?,?)''', (digest(token), name, installation or uuid, ident,
        device_name, device_os, now, now + 2592000, uuid if installation else None, available))
    operations.record(db, digest(token), data, now)
    directory.remember(db, digest(token))
    session = db.execute('SELECT * FROM sessions WHERE token=?', (digest(token),)).fetchone()
    directory.update_metadata(db, session, data.get('deviceInfo', {}), now)
    return 200, {'type': 'access_token', 'access_token': token, 'user': user_payload(db, name)}


def heartbeat(db, session, data, now, require_identity=False):
    installation = instance(data)
    uuid = session['uuid_hash'] or session['installation']
    if require_identity or 'uuid' in data:
        if digest(field(data, 'uuid', 256)) != uuid:
            return None
    key = 'id' if require_identity else 'device_id'
    ident = device_id(data, key) if require_identity or key in data else session['id']
    if session['uuid_hash'] is not None:
        if installation != session['installation']:
            return None
    elif ident != session['id']:
        return None
    elif installation is not None:
        if ('uuid' not in data or key not in data
                or not directory.claim_legacy(db, session, installation, now)):
            return None
        session = db.execute('SELECT * FROM sessions WHERE token=?', (session['token'],)).fetchone()
    available = controllable(data, bool(session['controllable']))
    name, platform = session['name'], session['os']
    if 'deviceInfo' in data:
        reported_name, reported_os = device_info(data)
        if 'name' in data['deviceInfo'] or 'system_name' in data['deviceInfo']:
            name = reported_name
        if 'os' in data['deviceInfo']:
            platform = reported_os
    db.execute('UPDATE sessions SET seen=?,id=?,name=?,os=?,controllable=? WHERE token=?',
               (now, ident, name, platform, available, session['token']))
    db.execute('''UPDATE visits SET seen=?,version=coalesce(?,version),id=?,name=?,os=? WHERE token=?''',
               (now, operations.version(data), ident, name, platform, session['token']))
    directory.remember(db, session['token'])
    if 'deviceInfo' in data:
        directory.update_metadata(db, session, data['deviceInfo'], now)
    return db.execute('SELECT * FROM sessions WHERE token=?', (session['token'],)).fetchone()


def wallpaper(db, token, value):
    if value is None:
        db.execute('DELETE FROM wallpapers WHERE token=?', (token,))
        return
    if not isinstance(value, str):
        raise ValueError('wallpaper')
    image = base64.b64decode(value, validate=True)
    if len(image) > 32768 or not image.startswith(b'\xff\xd8\xff') or not image.endswith(b'\xff\xd9'):
        raise ValueError('wallpaper')
    db.execute('INSERT OR REPLACE INTO wallpapers VALUES(?,?)', (token, value))


def offline_wallpaper(db, owner, key, now):
    return db.execute('''SELECT w.jpeg FROM device_routes d
        JOIN sessions s ON s.owner=d.owner AND s.installation=d.installation AND s.id=d.id
        JOIN wallpapers w ON w.token=s.token
        WHERE d.owner=? AND d.device_key=? AND NOT d.route_conflict
          AND s.expires>? AND s.controllable=1 AND s.seen=d.seen AND s.seen<?
          AND NOT EXISTS(SELECT 1 FROM sessions other
            WHERE other.owner=s.owner AND other.token<>s.token AND other.expires>?
              AND (other.installation=s.installation OR other.id=s.id
                OR (s.uuid_hash IS NULL AND other.uuid_hash=s.installation)))''',
        (owner, key, now, now - operations.ONLINE_SECONDS, now)).fetchone()


def snapshot(db, owner, now, previews=False, saved=False, offline_previews=False, device_key=None):
    devices = directory.saved_devices(db, owner, now, device_key) if saved else db.execute('''
        SELECT id,name,os,seen,token,controllable,route_conflict FROM (
        SELECT s.*,d.route_conflict,row_number() OVER(PARTITION BY s.installation
            ORDER BY s.seen DESC,s.rowid DESC) AS n
        FROM sessions s JOIN device_routes d ON d.owner=s.owner AND d.installation=s.installation
        AND d.id=s.id WHERE s.owner=? AND s.expires>?) WHERE n=1 ORDER BY seen DESC,id''', (owner, now))
    favorites = db.execute('SELECT id,alias,updated FROM favorites WHERE owner=? ORDER BY id', (owner,))
    revision = db.execute('SELECT revision FROM revisions WHERE owner=?', (owner,)).fetchone()
    rows = []
    for device in devices:
        row = dict(device)
        token = row.pop('token')
        available = row.pop('controllable')
        row['route_conflict'] = bool(row['route_conflict'])
        row['name'] = system_name(row['name']) or row['id']
        if saved:
            metadata = json.loads(row.pop('metadata'))
            row['system_name'] = row['name']
            for key in ('cpu', 'memory', 'gpu', 'os_version'):
                row[key] = metadata.get(key, '')
            row['network_interfaces'] = metadata.get('network_interfaces', [])
        row['online'] = bool(available and not row['route_conflict'] and token is not None
                             and row['seen'] >= now - operations.ONLINE_SECONDS)
        if previews and row['online']:
            image = db.execute('SELECT jpeg FROM wallpapers WHERE token=?', (token,)).fetchone()
            if image:
                row['wallpaper'] = image[0]
        elif saved and previews and offline_previews:
            image = offline_wallpaper(db, owner, row['device_key'], now)
            if image:
                row['offline_wallpaper'] = image[0]
            else:
                row['wallpaper'] = None
        rows.append(row)
    profile = db.execute('SELECT member_until FROM profiles WHERE owner=?', (owner,)).fetchone()
    until = profile['member_until'] if profile else None
    state = 'unknown' if until is None else 'permanent' if until == 0 else 'active' if until > now else 'expired'
    return {'owner': owner, 'devices': rows,
            'membership': {'state': state, 'expires_at': until if until else None},
            'favorites': list(map(dict, favorites)), 'revision': revision['revision'] if revision else 0,
            'tool_order': directory.tool_order(db, owner)}


def request(db, path, authorization, data, ip='unknown'):
    now = int(time.time())
    if path == '/api/login':
        return login(db, data, now, ip)
    if path == '/api/miaodesk/messages' and not authorization:
        return operations.feed(db, None, data)
    if not authorization.startswith('Bearer ') or len(authorization) > 256:
        return 401, {'error': 'Unauthenticated'}
    token = digest(authorization[7:])
    db.execute('BEGIN IMMEDIATE')
    session = db.execute('SELECT * FROM sessions WHERE token=? AND expires>?',
                         (token, now)).fetchone()
    if not session:
        return 401, {'error': 'Unauthenticated'}
    owner = session['owner']
    if path == '/api/logout':
        operations.close(db, now, 'logout', owner, token)
        return 200, {}
    if path == '/api/miaodesk/messages':
        return operations.feed(db, owner, data)
    if path == '/api/currentUser':
        if not heartbeat(db, session, data, now, require_identity=True):
            return 401, {'error': 'Unauthenticated'}
        return 200, user_payload(db, owner)
    if path != '/api/miaodesk/sync':
        return 404, {'error': 'Not found'}
    session = heartbeat(db, session, data, now)
    if not session:
        return 401, {'error': 'Unauthenticated'}
    if 'wallpaper' in data:
        wallpaper(db, token, data['wallpaper'])
    op = data.get('op', 'list')
    if op == 'get_device':
        key = data.get('device_key')
        if not isinstance(key, str) or not re.fullmatch(r'[a-f0-9]{32}', key):
            raise ValueError('device_key')
        result = snapshot(db, owner, now, data.get('previews') is True, True,
                          data.get('offline_previews') is True, key)
        return 200, {'owner': owner, 'device_key': key,
                     'device': result['devices'][0] if result['devices'] else None}
    if op == 'remove_device':
        directory.remove(db, session, data.get('device_key'), now)
    elif op == 'rename_device':
        directory.rename(db, owner, data.get('device_key'), data.get('custom_name'))
    elif op == 'set_tool_order':
        directory.set_tool_order(db, owner, data.get('tool_order'))
    elif op == 'set_avatar' and 'avatar_jpeg' in data:
        directory.set_avatar(db, owner, data['avatar_jpeg'])
    elif op not in ('list', 'put', 'delete'):
        raise ValueError('op')
    elif op != 'list':
        revision = data.get('revision')
        if type(revision) is not int or revision < 0:
            raise ValueError('revision')
        row = db.execute('SELECT revision FROM revisions WHERE owner=?', (owner,)).fetchone()
        current = row['revision'] if row else 0
        if revision != current:
            return 409, {'error': 'Revision conflict', 'revision': current}
        ident = device_id(data)
        if op == 'put':
            db.execute('''INSERT INTO favorites VALUES(?,?,?,?)
                ON CONFLICT(owner,id) DO UPDATE SET alias=excluded.alias,updated=excluded.updated''',
                       (owner, ident, field(data, 'alias', 128, True), now))
        else:
            db.execute('DELETE FROM favorites WHERE owner=? AND id=?', (owner, ident))
        db.execute('''INSERT INTO revisions VALUES(?,?)
            ON CONFLICT(owner) DO UPDATE SET revision=excluded.revision''', (owner, current + 1))
    saved = data.get('include_saved') is True
    previews = data.get('previews') is True
    result = snapshot(db, owner, now, previews, saved, data.get('offline_previews') is True)
    if saved:
        avatar = db.execute('SELECT jpeg FROM avatars WHERE owner=?', (owner,)).fetchone()
        result['avatar_jpeg'] = avatar['jpeg'] if avatar else None
        current = db.execute('SELECT device_key FROM saved_devices WHERE owner=? AND installation=?',
                             (owner, session['installation'])).fetchone()
        result['current_device_key'] = current['device_key'] if current else None
    if op == 'set_avatar':
        result['avatar_updated'] = True
    result["capabilities"] = ["get_device_v1"]
    result["current_device_id"] = session["id"]
    return 200, result


def application(env, respond):
    try:
        path = env['PATH_INFO']
        if (env['REQUEST_METHOD'], path) == ('GET', '/api/login-options'):
            status, result = 200, []
        elif env['REQUEST_METHOD'] != 'POST':
            status, result = 405, {'error': 'Method not allowed'}
        elif path not in ('/api/login', '/api/logout', '/api/currentUser', '/api/miaodesk/sync', '/api/miaodesk/messages'):
            status, result = 404, {'error': 'Not found'}
        else:
            size = int(env.get('CONTENT_LENGTH') or '0')
            if not 0 < size <= (65536 if path == '/api/miaodesk/sync' else 16384):
                raise ValueError('size')
            body = env['wsgi.input'].read(size)
            if len(body) != size:
                raise ValueError('body')
            data = json.loads(body.decode())
            if not isinstance(data, dict):
                raise ValueError('body')
            with closing(database()) as db, db:
                status, result = request(db, path, env.get('HTTP_AUTHORIZATION', ''), data, client_ip(env))
    except (ValueError, RecursionError):
        status, result = 400, {'error': 'Invalid request'}
    except sqlite3.Error:
        status, result = 503, {'error': 'Account service unavailable'}
    body = json.dumps(result).encode()
    headers = [('Content-Type', 'application/json'), ('Cache-Control', 'no-store'),
               ('Content-Length', str(len(body))), ('X-Content-Type-Options', 'nosniff')]
    if status == 429:
        headers.append(('Retry-After', '60'))
    respond(f'{status} {HTTPStatus(status).phrase}', headers)
    return [body]


if __name__ == '__main__':
    os.umask(0o077)
    with closing(database()) as db, db:
        if sys.argv[1:] == ['init']:
            init(db)
        elif len(sys.argv) == 3 and sys.argv[1] == 'create':
            password = getpass.getpass('Password: ')
            if password != getpass.getpass('Confirm password: '):
                sys.exit('Passwords differ')
            create(db, sys.argv[2], password)
        else:
            sys.exit('Usage: app.py init | create USERNAME')
