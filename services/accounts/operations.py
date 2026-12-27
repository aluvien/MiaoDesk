"""Additive account metadata, session history and scoped announcements."""
import hashlib

ONLINE_SECONDS = 180
EXPIRING_SECONDS = 7 * 86400


def migrate(db):
    db.executescript("""
        CREATE TABLE IF NOT EXISTS profiles(
          owner TEXT PRIMARY KEY REFERENCES users(name), created INTEGER, member_until INTEGER,
          display_name TEXT);
        CREATE TABLE IF NOT EXISTS visits(
          seq INTEGER PRIMARY KEY, token BLOB UNIQUE NOT NULL, owner TEXT NOT NULL,
          id TEXT NOT NULL, name TEXT NOT NULL, os TEXT NOT NULL, version TEXT,
          started INTEGER, seen INTEGER NOT NULL, expires INTEGER NOT NULL,
          ended INTEGER, reason TEXT);
        CREATE INDEX IF NOT EXISTS visits_owner ON visits(owner,seen);
        CREATE TABLE IF NOT EXISTS notices(
          id INTEGER PRIMARY KEY, target TEXT REFERENCES users(name), title TEXT NOT NULL,
          body TEXT NOT NULL, published INTEGER, withdrawn INTEGER);
        INSERT OR IGNORE INTO profiles(owner) SELECT name FROM users;
        INSERT OR IGNORE INTO visits(token,owner,id,name,os,seen,expires)
          SELECT token,owner,id,name,os,seen,expires FROM sessions;
    """)
    with db:
        db.execute('BEGIN IMMEDIATE')
        if not any(row[1] == 'display_name' for row in db.execute('PRAGMA table_info(profiles)')):
            db.execute('ALTER TABLE profiles ADD COLUMN display_name TEXT')


def version(data):
    value = data.get('deviceInfo', {}).get('version')
    return value if isinstance(value, str) and value.isprintable() and len(value) <= 48 else None


def record(db, token, data, now):
    db.execute('''INSERT INTO visits(token,owner,id,name,os,started,seen,expires,version)
        SELECT token,owner,id,name,os,?,seen,expires,? FROM sessions WHERE token=?''',
               (now, version(data), token))


def close(db, now, reason, owner, token=None):
    condition = 'owner=?' + (' AND token=?' if token is not None else '')
    args = (owner, token) if token is not None else (owner,)
    db.execute(f'''UPDATE visits SET ended=?,reason=? WHERE {condition}
                AND ended IS NULL AND expires>?''', (now, reason, *args, now))
    db.execute('DELETE FROM sessions WHERE '+condition, args)


def accounts(db, now, owner=None):
    rows = db.execute('''SELECT u.name,d.name IS NOT NULL AS disabled,p.created,p.member_until,p.display_name,
        (SELECT count(*) FROM favorites WHERE owner=u.name) favorites,
        (SELECT max(started) FROM visits WHERE owner=u.name) last_login,
        (SELECT max(seen) FROM visits WHERE owner=u.name) active,
        (SELECT count(*) FROM sessions WHERE owner=u.name AND expires>:now) sessions,
        (SELECT count(DISTINCT installation) FROM sessions
          WHERE owner=u.name AND expires>:now) device_count,
        (SELECT count(DISTINCT s.installation) FROM sessions s JOIN device_routes d
          ON d.owner=s.owner AND d.installation=s.installation AND d.id=s.id
          WHERE s.owner=u.name AND s.expires>:now AND s.seen>=:online_since
            AND s.controllable AND NOT d.route_conflict) online_count,
        (SELECT count(*) FROM visits
          WHERE owner=u.name AND (ended IS NOT NULL OR expires<=:now)) history_count
        FROM users u LEFT JOIN disabled_users d ON d.name=u.name
        LEFT JOIN profiles p ON p.owner=u.name
        WHERE (:owner IS NULL OR u.name=:owner) ORDER BY u.name''',
        dict(now=now, online_since=now-ONLINE_SECONDS, owner=owner))
    users = []
    for row in rows:
        account = dict(row)
        until = account['member_until']
        status = 'active'
        if account['disabled']:
            status = 'disabled'
        elif until and until <= now:
            status = 'expired'
        elif until and until <= now + EXPIRING_SECONDS:
            status = 'expiring'
        account['status'] = status
        users.append(account)
    return users


def current_devices(db, now, owner=None):
    rows = db.execute('''WITH current AS (
        SELECT v.seq,s.owner,s.id,s.name,s.os,v.version,s.seen,
            s.controllable AND NOT d.route_conflict AND d.id=s.id AS available,
            max(v.started) OVER (PARTITION BY s.owner,s.installation) started,
            max(s.expires) OVER (PARTITION BY s.owner,s.installation) expires,
            row_number() OVER (PARTITION BY s.owner,s.installation ORDER BY s.seen DESC,v.seq DESC) rank
        FROM sessions s JOIN visits v ON v.token=s.token
        JOIN device_routes d ON d.owner=s.owner AND d.installation=s.installation
        WHERE s.expires>:now AND (:owner IS NULL OR s.owner=:owner)
        )
        SELECT seq,owner,id,name,os,version,started,seen,expires,NULL ended,NULL reason,
            CASE WHEN available AND seen>=:online_since THEN 'online' ELSE 'offline' END state
        FROM current WHERE rank=1 ORDER BY seen DESC,seq DESC''',
        dict(now=now, online_since=now-ONLINE_SECONDS, owner=owner))
    return [dict(row, online=row['state'] == 'online') for row in rows]


def session_history(db, now, owner=None):
    rows = db.execute('''SELECT v.seq,v.owner,v.id,v.name,v.os,v.version,v.started,v.seen,v.expires,
        coalesce(v.ended,CASE WHEN v.expires<=:now THEN v.expires END) ended,
        coalesce(v.reason,CASE WHEN v.expires<=:now THEN 'expired' END) reason,
        CASE WHEN v.ended IS NOT NULL THEN v.reason WHEN v.expires<=:now THEN 'expired'
             WHEN v.seen>=:online_since AND s.controllable AND NOT d.route_conflict
             THEN 'online' ELSE 'offline' END state
        FROM visits v LEFT JOIN sessions s ON s.token=v.token
        LEFT JOIN device_routes d ON d.owner=s.owner AND d.installation=s.installation AND d.id=s.id
        WHERE (:owner IS NULL OR v.owner=:owner)
          AND (:owner IS NULL OR v.ended IS NOT NULL OR v.expires<=:now)
        ORDER BY CASE WHEN :owner IS NULL THEN v.seen ELSE coalesce(v.ended,v.expires) END DESC,v.seq DESC''',
        dict(now=now, online_since=now-ONLINE_SECONDS, owner=owner))
    return [dict(row, online=row['state'] == 'online') for row in rows]


def overview(db, now, query='', status=''):
    users = accounts(db, now)
    if query:
        query = query.casefold()
        compact_id = ''.join(query.split())
        matching = {user['name'] for user in users if query in user['name'].casefold()
                    or query in (user['display_name'] or '').casefold()}
        for row in db.execute('SELECT DISTINCT owner,id,name FROM visits'):
            if query in row['name'].casefold() or compact_id == row['id'].casefold():
                matching.add(row['owner'])
        users = [user for user in users if user['name'] in matching]
    if status:
        users = [user for user in users if user['status'] == status]
    devices, history = current_devices(db, now), session_history(db, now)
    if query or status:
        owners = {user['name'] for user in users}
        devices = [row for row in devices if row['owner'] in owners]
        history = [row for row in history if row['owner'] in owners]
    return dict(users=users, history=history, now=now, devices=devices,
                events=list(map(dict, db.execute('SELECT * FROM admin_events ORDER BY rowid DESC LIMIT 200'))),
                notices=list(map(dict, db.execute('SELECT * FROM notices ORDER BY id DESC'))))


def detail(db, now, owner):
    users = accounts(db, now, owner)
    if not users:
        return None
    events = db.execute('''SELECT at,action,account FROM admin_events
        WHERE account=:owner OR substr(account,1,length(:owner)+3)=:owner||' · '
        ORDER BY rowid DESC LIMIT 200''', dict(owner=owner))
    return dict(user=users[0], now=now, devices=current_devices(db, now, owner),
                history=session_history(db, now, owner), events=list(map(dict, events)))


def feed(db, owner, data):
    rows = list(map(dict, db.execute('''SELECT id,title,body,published,target IS NOT NULL AS personal
        FROM notices WHERE published IS NOT NULL AND withdrawn IS NULL
        AND (target IS NULL OR target=?) ORDER BY published DESC,id DESC LIMIT 100''', (owner,))))
    revision = hashlib.sha256(','.join(str(r['id']) for r in rows).encode()).hexdigest()
    if data.get('revision') == revision:
        return 200, {'revision': revision}
    return 200, {'revision': revision, 'messages': rows}


def notice(db, action, data, now):
    ident = data.get('id')
    if ident is not None and (type(ident) is not int or not 0 < ident < 2**63):
        raise ValueError('id')
    if action == 'draft':
        title, body, target = data.get('title'), data.get('body'), data.get('target')
        if not (isinstance(title, str) and title.strip() and len(title) <= 80
                and title.isprintable() and isinstance(body, str) and body.strip()
                and len(body) <= 800 and 'target' in data):
            raise ValueError('message')
        if target is not None and (not isinstance(target, str) or not db.execute(
                'SELECT 1 FROM users WHERE name=?', (target,)).fetchone()):
            return 400, {'error': '指定账号不存在。'}, None
        if ident is None:
            ident = db.execute('INSERT INTO notices(title,body,target) VALUES(?,?,?)',
                               (title, body, target)).lastrowid
        elif not db.execute('UPDATE notices SET title=?,body=?,target=? WHERE id=? AND published IS NULL',
                            (title, body, target, ident)).rowcount:
            return 409, {'error': '只能编辑未发布草稿。'}, None
    else:
        row = db.execute('SELECT * FROM notices WHERE id=?', (ident,)).fetchone()
        if not row or row['withdrawn'] or (row['published'] is None) != (action == 'publish'):
            return 409, {'error': '状态已更新，请刷新。'}, None
        target = row['target']
        if action == 'publish':
            if any(data.get(k) != row[k] or k not in data for k in ('title','body','target')):
                return 409, {'error': '草稿已更新，请重新预览。'}, None
            db.execute('UPDATE notices SET published=? WHERE id=?', (now, ident))
        else:
            db.execute('UPDATE notices SET withdrawn=? WHERE id=?', (now, ident))
    db.execute('INSERT INTO admin_events VALUES(?,?,?)', (now, action, f"#{ident} · {target or '全员'}"))
    return 200, {'id': ident}, None
