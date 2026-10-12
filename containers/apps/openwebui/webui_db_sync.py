import json, os, sqlite3
try:
    db = sqlite3.connect(os.path.join(os.environ['DATA_DIR'], 'webui.db'), timeout=10)
    url = os.environ['OLLAMA_BASE_URL']
    db.execute(
        "insert into config (key, value, updated_at) values ('ollama.base_urls', ?, 0) "
        "on conflict(key) do update set value=excluded.value",
        (json.dumps([url]),))
    row = db.execute("select value from config where key='ollama.api_configs'").fetchone()
    cfgs = json.loads(row[0]) if row else {}
    cfg0 = cfgs.get('0') or {}
    cfg0.update({'enable': True, 'connection_type': 'local'})
    db.execute(
        "insert into config (key, value, updated_at) values ('ollama.api_configs', ?, 0) "
        "on conflict(key) do update set value=excluded.value",
        (json.dumps({'0': cfg0}),))
    db.execute(
        "insert into config (key, value, updated_at) values ('ollama.enable', 'true', 0) "
        "on conflict(key) do nothing")
    if os.environ.get('WEBUI_AUTH', '').lower() == 'false':
        admin_email = 'admin@localhost'
        if not db.execute("select 1 from auth where email=?", (admin_email,)).fetchone():
            import bcrypt
            pw = bcrypt.hashpw(b'admin', bcrypt.gensalt(12)).decode()
            users = db.execute("select id,email from user").fetchall()
            if len(users) == 1:
                uid = users[0][0]
                db.execute("update user set email=? where id=?", (admin_email, uid))
                db.execute("update auth set email=?, password=? where id=?", (admin_email, pw, uid))
            else:
                import uuid, time
                uid = str(uuid.uuid4()); ts = int(time.time())
                name = os.environ.get('WEBUI_SYSTEM_USER_NAME', 'User')
                db.execute("insert into auth (id,email,password,active) values (?,?,?,1)",
                           (uid, admin_email, pw))
                db.execute("insert into user (id,name,email,role,profile_image_url,"
                           "last_active_at,updated_at,created_at) values (?,?,?,?,?,?,?,?)",
                           (uid, name, admin_email, 'admin', '/user.png', ts, ts, ts))
        db.execute("update user set name=? where email=?",
                   (os.environ.get('WEBUI_SYSTEM_USER_NAME', 'User'), admin_email))
    db.commit(); db.close()
    print("webui.db ollama config synced to", url)
except Exception as e:
    print("webui.db sync skipped:", e)
