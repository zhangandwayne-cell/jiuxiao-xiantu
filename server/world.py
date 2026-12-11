"""Shared mountain hunt, served behind the site's HTTPS reverse proxy."""
import argparse
import hashlib
import json
import re
import sqlite3
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class World(BaseHTTPRequestHandler):
    def reply(self, status, body):
        data = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/healthz":
            self.reply(200, {"service": "jiuxiao-world"})
        elif self.path == "/world":
            self.world(False)
        else:
            self.reply(404, {})

    def do_POST(self):
        if self.path != "/strike" or self.headers.get("Content-Length", "0") != "0":
            self.reply(400, {})
            return
        self.world(True)

    def world(self, strike):
        token = self.headers.get("Authorization", "")
        if not re.fullmatch(r"Bearer [0-9a-f]{64}", token):
            self.reply(401, {})
            return
        player = hashlib.sha256(token.encode()).hexdigest()
        now = int(time.time())
        db = sqlite3.connect(self.server.database, timeout=5)
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                wave, hp, wake = db.execute("SELECT wave,hp,wake FROM hunt").fetchone()
                if hp == 0 and now >= wake:
                    wave, hp, wake = wave + 1, 120, 0
                score, last = db.execute("SELECT score,last FROM players WHERE id=?", (player,)).fetchone() or (0, 0)
                message = ""
                if strike and hp > 0 and now >= last + 2:
                    damage = min(12, hp)
                    hp -= damage
                    score += damage
                    last = now
                    message = "剑气命中，贡献 +%d" % damage
                    if not hp:
                        wake = now + 8
                        message += "。同服修士已合力击败妖兽！"
                elif strike:
                    message = "正在调息，请稍候。"
                db.execute("UPDATE hunt SET wave=?,hp=?,wake=?", (wave, hp, wake))
                db.execute("INSERT OR REPLACE INTO players VALUES(?,?,?,?)", (player, score, last, now))
                count = db.execute("SELECT count(*) FROM players WHERE seen>=?", (now-20,)).fetchone()[0]
            self.reply(200, dict(wave=wave,hp=hp,score=score,online=count,message=message))
        except sqlite3.Error:
            self.reply(503, {"message": "请稍后重试"})
        finally:
            db.close()

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=9181)
    parser.add_argument("--db", default="world.sqlite")
    args = parser.parse_args()
    with sqlite3.connect(args.db) as conn:
        conn.executescript("""
            CREATE TABLE IF NOT EXISTS hunt(wave INTEGER,hp INTEGER,wake INTEGER);
            INSERT INTO hunt SELECT 1,120,0 WHERE NOT EXISTS(SELECT 1 FROM hunt);
            CREATE TABLE IF NOT EXISTS players(id TEXT PRIMARY KEY,score INTEGER,last INTEGER,seen INTEGER);
            CREATE INDEX IF NOT EXISTS players_seen ON players(seen);
        """)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), World)
    server.database = args.db
    server.serve_forever()
