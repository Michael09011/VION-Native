import json, sqlite3, sys
with sqlite3.connect(sys.argv[1]) as db:
    db.executescript("""
    CREATE TABLE sources(id INTEGER, name TEXT, kind TEXT, location TEXT, format TEXT, position INTEGER, skipped INTEGER);
    CREATE TABLE channels(id INTEGER, source INTEGER, content TEXT, active INTEGER, favorite INTEGER, watched REAL);
    CREATE TABLE preferences(key TEXT, value TEXT);
    CREATE TABLE epg_label(source INTEGER,station TEXT,label TEXT);
    CREATE TABLE epg_programme(source INTEGER,station TEXT,start INTEGER,stop INTEGER,title TEXT,description TEXT);
    CREATE TABLE epg_mapping(channel INTEGER,source INTEGER,station TEXT);
    INSERT INTO sources VALUES (1,'Test','local','example.m3u','m3u',1,0);
    INSERT INTO preferences VALUES('language','"ja"');
    INSERT INTO epg_label VALUES(1,'station','Demo');
    INSERT INTO epg_programme VALUES(1,'station',100,200,'Demo Show','Synthetic');
    INSERT INTO epg_mapping VALUES(1,1,'station');
    """)
    db.execute("INSERT INTO channels VALUES (1,1,?,1,1,12345)", (json.dumps({"name":"Demo","url":"https://example.invalid/demo","tvg_id":"station"}),))
