"""Durable per-account device lists and authenticated profile pictures."""
import base64
import io
import json
import re

import operations

TOOL_ORDER = ('file_transfer', 'view_only', 'terminal', 'port_forward', 'restart', 'shutdown')


def migrate(db):
    db.executescript("""
        CREATE TABLE IF NOT EXISTS saved_devices(
          owner TEXT NOT NULL REFERENCES users(name), installation BLOB NOT NULL,
          device_key TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
          id TEXT NOT NULL, name TEXT NOT NULL, os TEXT NOT NULL, seen INTEGER NOT NULL,
          PRIMARY KEY(owner, installation));
        CREATE TABLE IF NOT EXISTS avatars(
          owner TEXT PRIMARY KEY REFERENCES users(name), jpeg TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS device_details(
          owner TEXT NOT NULL, installation BLOB NOT NULL,
          custom_name TEXT NOT NULL DEFAULT '', metadata TEXT NOT NULL DEFAULT '{}',
          hardware_synced_at INTEGER,
          PRIMARY KEY(owner,installation),
          FOREIGN KEY(owner,installation) REFERENCES saved_devices(owner,installation) ON DELETE CASCADE);
        CREATE TABLE IF NOT EXISTS account_tool_order(
          owner TEXT PRIMARY KEY REFERENCES users(name), tool_order TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS saved_devices_route ON saved_devices(owner,id);
        CREATE VIEW IF NOT EXISTS device_routes AS
          SELECT d.*, EXISTS(SELECT 1 FROM saved_devices other
            WHERE other.owner=d.owner AND other.id=d.id AND other.installation<>d.installation)
            AS route_conflict FROM saved_devices d;
        INSERT OR IGNORE INTO saved_devices(owner,installation,id,name,os,seen)
          SELECT owner,installation,id,name,os,seen FROM sessions ORDER BY seen DESC,rowid DESC;
    """)
    columns = {row[1] for row in db.execute('PRAGMA table_info(device_details)')}
    if 'hardware_synced_at' not in columns:
        db.execute('ALTER TABLE device_details ADD COLUMN hardware_synced_at INTEGER')


def remember(db, token):
    db.execute('''INSERT INTO saved_devices(owner,installation,id,name,os,seen)
        SELECT owner,installation,id,name,os,seen FROM sessions WHERE token=?
        ON CONFLICT(owner,installation) DO UPDATE SET id=excluded.id,
        name=excluded.name,os=excluded.os,seen=excluded.seen''', (token,))


def claim_legacy(db, session, installation, now):
    # A machine UUID alone cannot prove which OS user owns a saved device.
    old = session['installation']
    owner = session['owner']
    route = session['id']
    if not db.execute('''SELECT 1 FROM device_routes WHERE owner=? AND installation=?
                        AND id=? AND name=? AND os=? AND seen=? AND NOT route_conflict''',
                      (owner, old, route, session['name'], session['os'], session['seen'])).fetchone():
        return False
    if db.execute('''SELECT 1 FROM saved_devices WHERE owner=? AND installation=?''',
                  (owner, installation)).fetchone():
        return False
    if db.execute('''SELECT 1 FROM sessions WHERE owner=? AND token<>? AND expires>?
                    AND (installation=? OR id=? OR (installation=? AND EXISTS(
                        SELECT 1 FROM device_details WHERE owner=? AND installation=?)))''',
                  (owner, session['token'], now, installation, route, old, owner, old)).fetchone():
        return False
    # Move the original row and its dependent details together, retaining the device key.
    db.execute('PRAGMA defer_foreign_keys=ON')
    for table in ('saved_devices', 'device_details'):
        db.execute(f'UPDATE {table} SET installation=? WHERE owner=? AND installation=?',
                   (installation, owner, old))
    db.execute('UPDATE sessions SET installation=?,uuid_hash=? WHERE token=?',
               (installation, old, session['token']))
    return True


def update_metadata(db, session, info, now):
    if not isinstance(info, dict):
        raise ValueError('deviceInfo')
    changes = {}
    for key in ('cpu', 'memory', 'gpu', 'os_version'):
        if key in info:
            value = info[key]
            if not isinstance(value, str) or len(value) > 256 or (value and not value.isprintable()):
                raise ValueError(key)
            changes[key] = value
    if 'network_interfaces' in info:
        interfaces = info['network_interfaces']
        if not isinstance(interfaces, list) or len(interfaces) > 16:
            raise ValueError('network_interfaces')
        clean = []
        for interface in interfaces:
            if not isinstance(interface, dict) or set(interface) != {'type', 'mac'}:
                raise ValueError('network_interfaces')
            kind, mac = interface['type'], interface['mac']
            if (not isinstance(kind, str) or len(kind) > 32 or (kind and not kind.isprintable())
                    or not isinstance(mac, str)
                    or (mac and not re.fullmatch(r'(?:[0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}', mac))):
                raise ValueError('network_interfaces')
            clean.append({'type': kind, 'mac': mac})
        changes['network_interfaces'] = clean
    if not changes:
        return
    owner, installation = session['owner'], session['installation']
    row = db.execute('SELECT metadata FROM device_details WHERE owner=? AND installation=?',
                     (owner, installation)).fetchone()
    metadata = json.loads(row['metadata']) if row else {}
    metadata.update(changes)
    positive = any(changes.get(key) for key in ('cpu', 'memory', 'gpu', 'os_version'))
    positive = positive or any(item['type'] or item['mac'] for item in changes.get('network_interfaces', []))
    db.execute('''INSERT INTO device_details(owner,installation,metadata,hardware_synced_at) VALUES(?,?,?,?)
        ON CONFLICT(owner,installation) DO UPDATE SET metadata=excluded.metadata,
        hardware_synced_at=coalesce(excluded.hardware_synced_at,device_details.hardware_synced_at)''',
        (owner, installation, json.dumps(metadata, ensure_ascii=False), now if positive else None))


def rename(db, owner, key, name):
    if not isinstance(key, str) or len(key) != 32:
        raise ValueError('device_key')
    if not isinstance(name, str) or len(name) > 128 or (name and not name.isprintable()):
        raise ValueError('custom_name')
    target = db.execute('SELECT installation FROM saved_devices WHERE owner=? AND device_key=?',
                        (owner, key)).fetchone()
    if not target:
        raise ValueError('device_key')
    db.execute('''INSERT INTO device_details(owner,installation,custom_name) VALUES(?,?,?)
        ON CONFLICT(owner,installation) DO UPDATE SET custom_name=excluded.custom_name''',
        (owner, target['installation'], name if name.strip() else ''))


def set_tool_order(db, owner, order):
    if (not isinstance(order, list) or len(order) != len(TOOL_ORDER)
            or any(not isinstance(key, str) for key in order) or set(order) != set(TOOL_ORDER)):
        raise ValueError('tool_order')
    db.execute('''INSERT INTO account_tool_order(owner,tool_order) VALUES(?,?)
        ON CONFLICT(owner) DO UPDATE SET tool_order=excluded.tool_order''',
        (owner, json.dumps(order)))


def tool_order(db, owner):
    row = db.execute('SELECT tool_order FROM account_tool_order WHERE owner=?', (owner,)).fetchone()
    return json.loads(row['tool_order']) if row else list(TOOL_ORDER)


def remove(db, session, key, now):
    if not isinstance(key, str) or len(key) != 32:
        raise ValueError('device_key')
    owner = session['owner']
    target = db.execute('''SELECT installation FROM saved_devices
        WHERE owner=? AND device_key=?''', (owner, key)).fetchone()
    if not target or target['installation'] == session['installation']:
        raise ValueError('device_key')
    tokens = db.execute('SELECT token FROM sessions WHERE owner=? AND installation=?',
                        (owner, target['installation'])).fetchall()
    for row in tokens:
        operations.close(db, now, 'device', owner, row['token'])
    db.execute('DELETE FROM saved_devices WHERE owner=? AND device_key=?', (owner, key))


def set_avatar(db, owner, value):
    if value is None:
        db.execute('DELETE FROM avatars WHERE owner=?', (owner,))
        return
    from PIL import Image
    if not isinstance(value, str) or len(value) > 43692:
        raise ValueError('avatar')
    raw = base64.b64decode(value, validate=True)
    if len(raw) > 32768:
        raise ValueError('avatar')
    try:
        with Image.open(io.BytesIO(raw), formats=['JPEG']) as image:
            if max(image.size) > 512:
                raise ValueError('avatar')
            clean = image.convert('RGB')
            clean.thumbnail((256, 256))
            output = io.BytesIO()
            clean.save(output, 'JPEG', quality=85, optimize=True)
            if output.tell() > 32768:
                clean.thumbnail((160, 160))
                output = io.BytesIO()
                clean.save(output, 'JPEG', quality=80)
    except (OSError, SyntaxError, Image.DecompressionBombError) as exc:
        raise ValueError('avatar') from exc
    db.execute('INSERT OR REPLACE INTO avatars(owner,jpeg) VALUES(?,?)',
               (owner, base64.b64encode(output.getvalue()).decode('ascii')))


def saved_devices(db, owner, now, key=None):
    return db.execute('''SELECT d.device_key,d.id,d.name,d.os,d.seen,s.token,s.controllable,d.route_conflict,
        coalesce(details.custom_name,'') AS custom_name, coalesce(details.metadata,'{}') AS metadata,
        details.hardware_synced_at AS last_sync
        FROM device_routes d LEFT JOIN device_details details ON details.owner=d.owner
          AND details.installation=d.installation LEFT JOIN sessions s ON s.rowid=(
          SELECT x.rowid FROM sessions x WHERE x.owner=d.owner AND x.installation=d.installation
          AND x.id=d.id AND x.expires>? AND x.seen>=? ORDER BY x.seen DESC,x.rowid DESC LIMIT 1)
        WHERE d.owner=? AND (? IS NULL OR d.device_key=?) ORDER BY s.token IS NULL,d.seen DESC,d.id''',
        (now, now - operations.ONLINE_SECONDS, owner, key, key))
