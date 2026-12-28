#!/usr/bin/env python3
"""Checks the pretend frame: every route once, the fields the app reads, the gates, and what POST /_test can ask for.

    python3 -m unittest ci/test_fakeframe.py        (or python3 ci/test_fakeframe.py)
    python3 ci/test_fakeframe.py record             writes ci/fixtures/ anew: the documents that the app's own unit tests read

It starts one server on a free port of this computer and puts it back to its first state before every test."""
import gzip
import hashlib
import http.client
import json
import os
import socket
import struct
import subprocess
import sys
import time
import unittest
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
OURS = {"X-Requested-With": "eo2"}
FIRST = "local:Quiet shores/low-tide.jpg"
OTHER = "local:High country/red-canyon.jpg"
NUMBER, WORD, FLAG, LIST, THING = (int, float), str, bool, list, dict
PROC = PORT = None


def start(*options):
    """(process, port) of a server of its own."""
    p = subprocess.Popen([sys.executable, "-B", os.path.join(HERE, "fakeframe.py"), "--port", "0"] + list(options),
                         stdout=subprocess.PIPE, universal_newlines=True)
    return p, int(p.stdout.readline().rsplit(":", 1)[1])


def stop(p):
    p.terminate()
    p.wait()
    p.stdout.close()


def setUpModule():
    global PROC, PORT
    PROC, PORT = start()


def tearDownModule():
    stop(PROC)


class Answer:
    def __init__(self, status, headers, body):
        self.status, self.headers, self.body = status, headers, body

    @property
    def json(self):
        return json.loads(self.body.decode("utf-8"))


def ask(method, path, body=None, headers=OURS, port=None):
    """One request on a connection of its own. A dict goes as JSON. No answer raises ConnectionError."""
    headers = dict(headers)
    if isinstance(body, dict):
        body = json.dumps(body).encode()
        headers.setdefault("Content-Type", "application/json")
    c = http.client.HTTPConnection("127.0.0.1", port or PORT, timeout=10)
    try:
        c.request(method, path, body, headers)
        r = c.getresponse()
        return Answer(r.status, r.headers, r.read())
    finally:
        c.close()


def get(path, **more):
    return ask("GET", path, **more)


def post(path, body=None, **more):
    return ask("POST", path, body, **more)


def fake(**conditions):
    a = ask("POST", "/_test", conditions, {})
    assert a.status == 200, a.body
    return a.json


def q(key):
    return urllib.parse.quote(key)


def media():
    return get("/state").json["media"]


def until(what, seconds=5):
    """Waits until `what()` is true and returns it."""
    end = time.time() + seconds
    while time.time() < end:
        got = what()
        if got:
            return got
        time.sleep(0.03)
    raise AssertionError("did not happen within %s s" % seconds)


def cut_upload(path, body, missing):
    """An upload whose connection ends before the last `missing` bytes. Returns what is answered to the half that still listens."""
    with socket.create_connection(("127.0.0.1", PORT), 5) as s:
        s.sendall(("POST %s HTTP/1.1\r\nHost: localhost\r\nX-Requested-With: eo2\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\n\r\n"
                   % (path, len(body) + missing)).encode() + body)
        s.shutdown(socket.SHUT_WR)
        got = b""
        while True:
            more = s.recv(65536)
            if not more:
                return json.loads(got.split(b"\r\n\r\n", 1)[1].decode())
            got += more


def current(key):
    return lambda: media().get("current", {}).get("key") == key


class Case(unittest.TestCase):
    def setUp(self):
        fake(reset=True)

    def fields(self, o, wanted, where=""):
        """Every key of `wanted` is in `o` and of its kind; a kind in a tuple with None may be null."""
        for k, kind in wanted.items():
            self.assertIn(k, o, where)
            kinds = kind if isinstance(kind, tuple) else (kind,)
            if o[k] is None:
                self.assertIn(None, kinds, "%s.%s is null" % (where, k))
            else:
                self.assertIsInstance(o[k], tuple(x for x in kinds if x is not None), "%s.%s" % (where, k))
                self.assertFalse(isinstance(o[k], bool) and bool not in kinds, "%s.%s" % (where, k))

    def optional(self, o, kinds, where=""):
        self.fields(o, {k: v for k, v in kinds.items() if k in o}, where)

    def refused(self, a, status, words=""):
        self.assertEqual(a.status, status, a.body[:200])
        self.assertIs(a.json["ok"], False)
        self.assertIn(words, a.json["msg"])


class Documents(Case):
    """The fields the app reads, in every document it reads."""

    def test_state(self):
        o = get("/state").json
        self.fields(o, dict.fromkeys(("app", "media", "pixel", "ambient", "capabilities", "progress", "nowPlaying", "update"), THING))
        self.fields(o["app"], {"version": WORD, "name": WORD, "pinSet": FLAG, "setupPending": FLAG})
        self.assertNotIn("id", o["app"])
        m = o["media"]
        self.fields(m, {"screenOn": FLAG, "rotationAssets": NUMBER, "nextRotationInSeconds": NUMBER, "current": THING, "upNext": THING,
                        "history": THING, "playlist": THING, "move": (THING, None), "building": (THING, None)})
        self.assertGreater(m["rotationAssets"], 8)
        c = m["current"]
        self.fields(c, {"key": WORD, "title": WORD, "originalFileName": WORD, "album": WORD, "gallery": WORD, "medium": WORD,
                        "mtime": NUMBER, "favourite": FLAG, "less": FLAG, "hidden": FLAG, "credit": THING, "filter": THING})
        self.fields(c["filter"], {"id": WORD, "name": WORD, "scope": WORD, "note": WORD})
        self.fields(m["upNext"], {"key": WORD, "title": WORD, "type": WORD, "thumb": WORD})
        self.fields(m["history"], {"back": NUMBER, "forward": NUMBER})
        self.fields(m["playlist"], {"selected": LIST, "intervalMinutes": NUMBER, "shuffleMode": WORD})
        self.assertIs(o["pixel"]["active"], False)
        self.fields(o["ambient"], {"available": FLAG, "panelBrightness": NUMBER, "settings": THING})
        self.fields(o["ambient"]["settings"], {"autoBrightness": FLAG})
        self.fields(o["capabilities"], {"lightSensor": FLAG, "brightnessButton": FLAG})
        self.fields(o["progress"], {"busy": FLAG, "items": LIST})
        self.assertIs(o["nowPlaying"]["takeover"]["showing"], False)
        self.fields(o["update"], {"available": FLAG, "version": (WORD, None)})

    def test_library(self):
        o = get("/library.json").json
        files = [f for a in o["albums"] for f in a["files"]]
        self.assertGreaterEqual(len(files), 25)
        for f in files:
            self.fields(f, {"key": WORD, "name": WORD, "title": WORD, "type": WORD, "size": NUMBER, "mtime": NUMBER, "error": (WORD, None)}, f["key"])
            self.optional(f, {"medium": WORD, "credit": THING, "favourite": FLAG, "less": FLAG, "hidden": FLAG, "hold": THING, "games": FLAG,
                              "caps": LIST, "needsConfirm": FLAG, "when": THING}, f["key"])
        for flag in ("favourite", "less", "hidden", "needsConfirm", "error", "games", "alive"):
            self.assertTrue(any(f.get(flag) for f in files), "one with " + flag)
        self.assertTrue(any(not f.get("credit") for f in files))
        self.assertEqual({f.get("medium", "still") for f in files}, {"still", "moving", "live"})
        self.assertEqual([f["name"] for f in files if "cartridges" in f.get("caps", [])], ["corner_arcade.py"])
        self.assertGreater(max(len(f["title"]) for f in files), 60)

    def test_collection(self):
        o = get("/collection.json").json
        self.fields(o, {"wings": LIST, "orders": LIST, "onWall": LIST, "everything": FLAG})
        self.assertEqual([w["id"] for w in o["wings"]], ["pictures", "living", "games", "clocks"])
        library = {f["key"] for a in get("/library.json").json["albums"] for f in a["files"]}
        galleries = [g for w in o["wings"] for g in w["galleries"]]
        self.assertGreaterEqual(len(galleries), 8)
        for w in o["wings"]:
            self.fields(w, {"id": WORD, "name": WORD, "line": WORD, "galleries": LIST})
            self.assertTrue(w["galleries"], w["id"])
        for g in galleries:
            self.fields(g, {"name": WORD, "count": NUMBER, "covers": LIST, "onWall": FLAG, "auto": FLAG, "folder": FLAG, "keys": LIST}, g["name"])
            self.optional(g, {"intervalMinutes": (NUMBER[0], NUMBER[1], None), "look": WORD}, g["name"])
            self.assertEqual(g["count"], len(g["keys"]))
            self.assertLessEqual(set(g["keys"]), library)
            for c in g["covers"]:
                self.fields(c, {"key": WORD, "t": NUMBER + (None,)})
        for x in o["orders"]:
            self.fields(x, {"id": WORD, "name": WORD, "help": WORD})
        self.assertNotIn("keys", get("/collection.json?keys=0").json["wings"][0]["galleries"][0])

    def test_filters_and_notes(self):
        o = get("/filters.json").json
        self.fields(o, {"families": LIST, "filters": LIST, "current": WORD, "effects": THING})
        self.assertEqual({f["family"] for f in o["filters"]} - {f["id"] for f in o["families"]}, set())
        for f in o["filters"]:
            self.fields(f, {"id": WORD, "name": WORD, "family": WORD, "desc": WORD}, f["id"])
            self.fields(o["effects"][f["id"]], {"applies": WORD, "note": WORD}, f["id"])
        n = get("/notes").json
        self.fields(n, {"styles": LIST, "effects": LIST, "style": WORD, "effect": WORD})
        for x in n["styles"] + n["effects"]:
            self.fields(x, {"id": WORD, "name": WORD, "desc": WORD})

    def test_arcade_and_settings(self):
        o = get("/arcade/cartridges").json
        self.assertEqual(len(o["cartridges"]), 5)
        for c in o["cartridges"]:
            self.fields(c, {"title": WORD, "system": WORD, "systemName": WORD, "state": WORD, "id": WORD}, c["title"])
            self.assertEqual("play" in c, c["state"] == "plays")
        self.fields(get("/arcade/play").json, {"playing": (WORD, None), "asked": (THING, None)})
        s = get("/settings.json").json
        self.fields(s, {"name": WORD, "intervalMinutes": NUMBER, "quietHours": LIST, "web": THING})
        self.fields(s["web"], {"extraHosts": LIST})
        for p in get("/schedule").json["parts"]:
            self.fields(p, {"id": WORD, "name": WORD, "from": WORD, "to": WORD, "enabled": FLAG, "playlist": WORD})

    def test_every_read_answers(self):
        for path in ("/health", "/state", "/pixel", "/pool", "/pool?brief=1", "/albums", "/playlist", "/playlists", "/playlists?keys=1",
                     "/collection.json", "/library.json", "/filters.json", "/notes", "/schedule", "/shuffle", "/occasions", "/settings.json",
                     "/favourites", "/hidden", "/ambient", "/arcade/play", "/arcade/cartridges", "/when?key=" + q(FIRST),
                     "/clip.json?key=" + q(FIRST), "/thumb?s=160&f=webp&key=" + q(FIRST), "/preview.png?f=webp&w=270",
                     "/filter/preview.webp?id=sepia&w=160", "/notes/preview.webp?text=Hello&style=neon&effect=none&w=360"):
            a = get(path)
            self.assertEqual(a.status, 200, path)
            self.assertTrue(a.body, path)
        self.assertEqual(get("/nope").status, 404)
        self.refused(get("/hide?key=" + q(FIRST)), 405)

    def test_text_is_zipped_when_asked(self):
        a = get("/library.json", headers={"Accept-Encoding": "gzip"})
        self.assertEqual(a.headers["Content-Encoding"], "gzip")
        self.assertEqual(json.loads(gzip.decompress(a.body).decode()), get("/library.json").json)


class Pictures(Case):
    def test_every_piece_and_cover_has_its_picture(self):
        fake(pendingThumbs=0)
        for w in get("/collection.json").json["wings"]:
            for g in w["galleries"]:
                keys = [c["key"] for c in g["covers"]]
                for k in keys:
                    a = get("/thumb?f=webp&s=160&key=" + q(k))
                    if a.status == 200:
                        self.assertTrue(a.body[8:12] == b"WEBP" or a.body[:4] == b"\x89PNG", k)
                    else:
                        self.assertIn("torn-page", k)
                if len(keys) == 4:
                    a = get("/cover?f=webp&" + "&".join("k%d=%s" % (i, q(k)) for i, k in enumerate(keys)))
                    self.assertEqual(a.status, 404 if any("torn-page" in k for k in keys) else 200, g["name"])

    def test_paintings(self):
        fake(paintings=True, can=["sharp", "large"])
        titles = {f["title"] for a in get("/library.json").json["albums"] for f in a["files"] if a["name"] == "Quiet shores"}
        self.assertEqual(len(titles), 4)
        self.assertIn("Moonlight, \u00d6rebro", titles)
        self.assertEqual(media()["current"]["credit"]["artist"], "Utagawa Hiroshige")
        self.assertGreater(len(get("/preview.png?f=webp&w=1080").body), 60000)
        self.assertIn(media()["upNext"]["title"], titles)
        fake(paintings=False)
        self.assertNotIn(media()["current"]["title"], titles)

    def test_not_changed(self):
        t = media()["current"]["mtime"]
        for path in ("/library.json", "/collection.json", "/thumb?key=%s&t=%d" % (q(FIRST), t),
                     "/cover?k0={0}&k1={1}&k2={0}&k3={1}&t=1".format(q(FIRST), q(OTHER))):
            a = get(path)
            b = get(path, headers={"If-None-Match": a.headers["ETag"]})
            self.assertEqual((a.status, b.status, b.body, b.headers["ETag"]), (200, 304, b"", a.headers["ETag"]), path)
        a = get("/library.json")
        post("/favourite?on=1&key=" + q(OTHER))
        self.assertEqual(get("/library.json", headers={"If-None-Match": a.headers["ETag"]}).status, 200)

    def test_a_thumbnail_being_drawn(self):
        path = "/thumb?key=" + q("local:Web/weather_board.web.json")
        a = get(path)
        self.assertEqual((a.status, a.headers["X-EO2-Thumb"], a.headers["Cache-Control"]), (200, "pending", "no-store"))
        self.assertGreaterEqual(int(a.headers["Retry-After"]), 1)
        self.assertIsNone(get("/thumb?key=" + q(FIRST)).headers["X-EO2-Thumb"])
        fake(reset=True, pendingThumbs=0.3)
        self.assertEqual(get("/thumb?key=" + q(FIRST)).headers["X-EO2-Thumb"], "pending")
        until(lambda: get("/thumb?key=" + q(FIRST)).headers["X-EO2-Thumb"] is None)

    def test_the_moving_preview(self):
        kinds = {"url": WORD, "ms": NUMBER, "loops": NUMBER, "bytes": NUMBER, "pixel": FLAG, "box": (LIST, None), "mask": (WORD, None)}
        waves, video, boats, globe = ["local:Scenes/paper_waves.py#paper_waves", "local:Night skies/northern-lights.mp4",
                                      "local:Scenes/small_worlds.py#paper_boats", "local:Scenes/small_worlds.py#snow_globe"]
        o = get("/clip.json?key=" + q(waves)).json
        self.fields(o, {"moves": FLAG, "clip": THING})
        self.fields(o["clip"], kinds)
        a = get(o["clip"]["url"])
        self.assertEqual((a.status, len(a.body), a.body[8:12]), (200, o["clip"]["bytes"], b"WEBP"))
        self.assertEqual(get("/clip.json?wall=1&key=" + q(waves)).json["again"], 5)
        a, b = [get("/clip.json?key=" + q(video)).json for _ in range(2)]
        self.assertEqual((a["clip"], a["again"], "again" in b), (None, 5, False))
        self.assertTrue(b["clip"])
        fake(build=0)
        for key, box in ((boats, None), (globe, [0.05556, 0.08333, 0.88889, 0.83333])):
            get("/show?key=" + q(key))
            until(current(key))
            a, b = [get("/clip.json?wall=1&key=" + q(key)).json for _ in range(2)]
            self.assertEqual((a["clip"], a["again"]), (None, 8))
            self.fields(b["clip"], kinds)
            self.assertEqual((b["clip"]["pixel"], b["clip"]["box"], b["clip"]["mask"][:22]), (True, box, "data:image/png;base64,"))
        self.assertIsNone(get("/clip.json?key=" + q(FIRST)).json["clip"])
        self.assertEqual(get("/clip.json?key=nope").status, 404)

    def test_a_pieces_file(self):
        a = get("/file?key=" + q(FIRST))
        self.assertEqual((a.status, a.headers["Content-Type"], a.body[8:12]), (200, "image/webp", b"WEBP"))
        self.assertIn("low-tide.jpg", a.headers["Content-Disposition"])
        part = get("/file?key=" + q(FIRST), headers={"Range": "bytes=4-9"})
        self.assertEqual((part.status, part.body, part.headers["Content-Range"]), (206, a.body[4:10], "bytes 4-9/%d" % len(a.body)))
        self.assertEqual(get("/file?key=" + q(FIRST), headers={"Range": "bytes=9999999-"}).status, 416)
        for key, kind, words in (("local:Scenes/small_worlds.py#paper_boats", "text/plain", b"def snow_globe"),
                                 ("local:Web/weather_board.web.json", "application/json", b"refreshSeconds"),
                                 ("local:Night skies/northern-lights.mp4", "image/webp", b"WEBP")):
            a = get("/file?key=" + q(key))
            self.assertTrue(a.headers["Content-Type"].startswith(kind), key)
            self.assertIn(words, a.body)
        post("/upload?album=G&name=a.jpg", b"abc")
        self.assertEqual(get("/file?key=" + q("local:G/a.jpg")).body, b"abc")
        self.assertEqual(get("/file?key=nope").status, 404)
        fake(pin="1234")
        self.refused(get("/file?key=" + q(FIRST)), 401)

    def test_the_pictures_are_small_enough(self):
        where = os.path.join(HERE, "fakeframe")
        sizes = {n: os.path.getsize(os.path.join(where, n)) for n in os.listdir(where)}
        paintings = sum(size for name, size in sizes.items() if name.startswith("painting-"))
        self.assertLess(sum(sizes.values()) - paintings, 1.5e6)
        self.assertLess(paintings, 0.8e6)
        self.assertLessEqual(max(s for n, s in sizes.items() if n.endswith("-clip.webp")), 40 * 1024)


class Gates(Case):
    def test_a_change_needs_the_header(self):
        for a in (post("/hide?key=" + q(FIRST), headers={}), get("/control?action=next", headers={}), get("/show?key=" + q(OTHER), headers={})):
            self.refused(a, 403)
            self.assertEqual(a.json["header"], "X-Requested-With: eo2")
        self.refused(post("/hide?key=" + q(FIRST), headers=dict(OURS, Origin="http://example.com")), 403, "cross-site")
        self.assertEqual(current(FIRST)(), True)

    def test_a_pin(self):
        fake(pin="2580")
        self.assertEqual((get("/state").status, get("/state").json["app"]["pinSet"]), (200, True))
        for a in (get("/library.json"), get("/arcade/cartridges"), post("/favourite?key=" + q(FIRST)), get("/control?action=next"),
                  post("/hide?key=" + q(FIRST), headers=dict(OURS, **{"X-EO2-PIN": "1111"}))):
            self.refused(a, 401, "PIN required")
            self.assertEqual(a.headers["X-EO2-Login"], "/login")
        right = dict(OURS, **{"X-EO2-PIN": "2580"})
        self.assertEqual(get("/library.json", headers=right).status, 200)
        self.assertEqual(post("/favourite?key=" + q(FIRST), headers=right).status, 200)
        self.assertEqual(get("/library.json?pin=2580").status, 200)
        self.assertIsNone(get("/clip.json?key=" + q("local:Scenes/paper_waves.py#paper_waves")).json["clip"])
        a = post("/login", b"pin=2580", headers={"Content-Type": "application/x-www-form-urlencoded"})
        self.assertEqual(a.status, 303)
        self.assertEqual(get("/library.json", headers={"Cookie": a.headers["Set-Cookie"].split(";")[0]}).status, 200)
        self.assertEqual([post("/login", b"pin=1").status for _ in range(6)], [401] * 5 + [429])

    def test_a_pin_set_by_the_settings(self):
        self.refused(post("/settings.json", {"web": {"pin": "12"}}), 400, "4 to 12 digits")
        self.assertIs(post("/settings.json", {"web": {"pin": "1234"}}).json["web"]["pinSet"], True)
        self.refused(get("/library.json"), 401)

    def test_a_name_the_frame_does_not_know(self):
        self.refused(get("/state", headers={"Host": "frame.example:8080"}), 421, "not one of this frame's names")
        self.assertEqual(get("/state", headers={"Host": "eo2-1a2b.local:8080"}).status, 200)
        post("/settings.json", {"web": {"extraHosts": ["Frame.example"]}})
        self.assertEqual(get("/state", headers={"Host": "frame.example:8080"}).status, 200)
        fake(unknownName=True)
        self.refused(get("/state"), 421)
        fake(unknownName=False)
        self.refused(get("/state", headers={"Host": "192.0.2.7"}), 421)
        self.refused(get("/state", headers={"Host": "10.0.0.7:8080"}), 421)
        fake(can=["anyhost"])
        self.assertEqual(get("/state", headers={"Host": "10.0.0.7:8080"}).status, 200)

    def test_busy(self):
        fake(busy=2)
        for _ in range(2):
            a = get("/library.json")
            self.refused(a, 503, "busy")
            self.assertEqual(a.headers["Retry-After"], "2")
            self.assertEqual(get("/state").status, 200)
        self.assertEqual(get("/library.json").status, 200)

    def test_starting(self):
        fake(starting=True)
        s = get("/state").json
        self.assertIs(s["app"]["starting"], True)
        self.fields(s["app"], {"phase": WORD})
        self.assertNotIn("current", s["media"])
        self.assertIs(s["progress"]["busy"], True)
        for a in (get("/library.json"), get("/control?action=next"), post("/hide?key=" + q(FIRST))):
            self.refused(a, 503, "starting")
            self.assertEqual(a.headers["Retry-After"], "2")
        fake(starting=False)
        self.assertEqual(get("/library.json").status, 200)

    def test_starting_ends_and_keeps_what_was_asked(self):
        fake(starting=0.9)
        a = until(lambda: next((x for x in [get("/show?key=" + q(OTHER))] if x.status == 200), None))
        self.assertIs(a.json["queued"], True)
        until(current(OTHER))


class Changes(Case):
    def test_the_life_of_a_move(self):
        fake(build=0.6)
        a = get("/control?action=next&once=t1").json
        self.assertEqual((a["ok"], a["fired"], a["action"]), (True, True, "next"))
        move, seen, fractions = a["move"], [], []
        while not seen or seen[-1] not in ("up", "failed", "over"):
            s = get("/state").json
            m = s["media"]["move"]
            self.assertEqual((m["id"], m["key"], m["action"], m["error"]), (move["id"], move["key"], "next", None))
            seen += [m["state"]] if not seen or seen[-1] != m["state"] else []
            if m["state"] == "building":
                fractions += [s["media"]["building"]["progress"]]
                self.assertEqual((s["media"]["current"]["key"], s["progress"]["items"][0]["key"]), (FIRST, move["key"]))
            time.sleep(0.02)
        self.assertEqual(seen, ["asked", "building", "up"])
        self.assertEqual(fractions, sorted(fractions))
        self.assertGreater(fractions[-1], fractions[0])
        now = media()
        self.assertEqual((now["current"]["key"], now["history"]["back"]), (move["key"], 1))
        self.assertGreater(get("/control?action=previous").json["move"]["id"], move["id"])
        until(current(FIRST))
        self.assertEqual(media()["upNext"]["key"], move["key"])
        self.assertEqual(media()["upNext"]["source"], "history")

    def test_previous_while_next_is_being_made_ready(self):
        """The piece that hangs stays, and the last one that was asked for comes next."""
        fake(build=30)
        self.assertEqual(media()["history"]["back"], 0)
        get("/control?action=next")
        second = get("/control?action=next").json["move"]["key"]
        until(lambda: media()["move"]["state"] == "building")
        self.assertEqual((media()["current"]["key"], media()["history"]["back"]), (FIRST, 1))
        a = get("/control?action=previous").json
        self.assertEqual((a["ok"], a["fired"], a["move"]["key"]), (True, True, FIRST))
        until(lambda: media()["move"]["state"] == "up")
        now = media()
        self.assertEqual((now["move"]["id"], now["move"]["key"], now["current"]["key"]), (a["move"]["id"], FIRST, FIRST))
        self.assertEqual((now["upNext"]["key"], now["history"]["back"]), (second, 0))
        self.assertFalse(get("/control?action=previous").json["fired"])

    def test_a_game_that_stays_starts_anew(self):
        fake(game=True, build=0.6)
        game = media()["current"]["key"]
        get("/control?action=next")
        self.assertEqual(get("/control?action=previous").json["move"]["key"], game)
        until(lambda: media()["move"]["state"] == "building")
        self.assertEqual((media()["move"]["key"], media()["current"]["key"]), (game, game))
        until(lambda: media()["move"]["state"] == "up")
        self.assertEqual(media()["current"]["key"], game)

    def test_the_same_tap_twice_moves_once(self):
        a = get("/control?action=next&once=abc").json
        self.assertEqual(get("/control?action=next&once=abc").json, a)
        self.assertNotEqual(get("/control?action=next&once=abd").json["move"]["id"], a["move"]["id"])
        log = get("/_test/log").json["requests"]
        self.assertEqual([r["changed"] for r in log if r["path"] == "/control"], [True, False, True])

    def test_control_refuses_with_200(self):
        for action in ("previous", "dance"):
            a = get("/control?action=" + action)
            self.assertEqual((a.status, a.json), (200, {"ok": False, "action": action, "fired": False}))

    def test_ids_grow_through_a_reset(self):
        a = get("/control?action=next").json["move"]["id"]
        fake(reset=True)
        self.assertGreater(get("/control?action=next").json["move"]["id"], a)

    def test_the_timer(self):
        fake(interval=0.4, build=0)
        a = media()
        self.assertLessEqual(a["nextRotationInSeconds"], 1)
        self.assertEqual(until(lambda: (lambda m: m if m["current"]["key"] != FIRST else None)(media()))["current"]["key"], a["upNext"]["key"])

    def test_show(self):
        a = get("/show?seconds=20&key=" + q(OTHER)).json
        self.assertEqual((a["ok"], a["move"]["key"]), (True, OTHER))
        next_one = media()["upNext"]["key"]
        until(current(OTHER))
        m = media()
        self.assertIs(m["current"]["byHand"], True)
        self.assertNotIn("gallery", m["current"])
        self.assertGreater(m["nextRotationInSeconds"], 60)          # (seconds= is not known without the word)
        self.assertEqual(m["upNext"]["key"], next_one)              # the wall goes on where it was
        self.refused(get("/show?key=nope"), 404, "no such item")
        self.assertTrue(post("/library/delete?key=" + q("local:High country/snow-line.jpg")).json["ok"])
        self.assertTrue(current(OTHER)())                           # (the library read again: it stays)
        fake(failShow="The file is damaged")
        get("/show?key=" + q(FIRST))
        m = until(lambda: next((m for m in [media()["move"]] if m["state"] == "failed"), None))
        self.assertEqual(m["error"], "The file is damaged")
        self.assertTrue(current(OTHER)())

    def test_show_for_this_time_only(self):
        fake(can=["showfor"], build=0)
        self.assertIn("for 10 s", get("/show?seconds=10&key=" + q(OTHER)).json["msg"])
        until(current(OTHER))
        m = media()
        self.assertLessEqual(m["nextRotationInSeconds"], 10)
        self.assertNotIn("hold", m["current"])
        get("/control?action=next")
        until(lambda: not current(OTHER)())
        self.assertGreater(media()["nextRotationInSeconds"], 60)
        for wrong in ("x", "9", "86401", ""):
            self.refused(get("/show?seconds=%s&key=%s" % (wrong, q(OTHER))), 400, "from 10 to 86400")

    def test_a_heart_on_a_piece_hung_by_hand(self):
        for can, stays in ((None, False), (["showfor"], True)):     # the older server sends it away, the newer one lets it hang
            fake(reset=True, build=0, can=can)
            get("/show?key=" + q(OTHER))
            until(current(OTHER))
            post("/favourite?on=1&key=" + q(OTHER))
            time.sleep(0.1)
            self.assertIs(current(OTHER)(), stays)

    def test_taking_the_piece_down_moves_the_wall_on(self):
        fake(build=0.1)
        a = post("/hide?on=1&key=" + q(FIRST)).json
        self.assertEqual((a["ok"], a["hidden"], a["key"]), (True, True, FIRST))
        self.assertNotEqual(until(lambda: next((m for m in [media()] if m["current"]["key"] != FIRST), None))["current"]["key"], FIRST)
        self.assertNotIn(FIRST, [k for w in get("/collection.json").json["wings"] for g in w["galleries"] for k in g["keys"]])
        self.assertIn(FIRST, [h["key"] for h in get("/hidden").json["hidden"]])
        self.assertIs(post("/hide?on=0&key=" + q(FIRST)).json["hidden"], False)
        self.assertNotIn(FIRST, [h["key"] for h in get("/hidden").json["hidden"]])

    def test_hearts_less_and_hold(self):
        a = post("/favourite?on=1&key=" + q(OTHER)).json
        self.assertEqual((a["favourite"], a["less"]), (True, False))
        a = post("/less?on=1&key=" + q(OTHER)).json
        self.assertEqual((a["favourite"], a["less"]), (False, True))
        a = post("/hold?seconds=300&key=" + q(FIRST)).json
        self.assertEqual((a["hold"], a["holdSource"]), ({"seconds": 300}, "piece"))
        m = media()
        self.assertEqual(m["current"]["hold"], {"seconds": 300})
        self.assertLessEqual(m["nextRotationInSeconds"], 300)
        self.assertIsNone(post("/hold?key=" + q(FIRST)).json["hold"])

    def test_filters(self):
        self.assertEqual(post("/filter", {"id": "sepia", "scope": "wall"}).json["current"], "sepia")
        self.assertEqual(media()["current"]["filter"]["id"], "sepia")
        post("/filter", {"id": "led", "scope": "piece", "target": FIRST})
        self.assertEqual((media()["current"]["filter"]["id"], media()["current"]["filter"]["scope"]), ("led", "piece"))
        self.assertEqual(post("/look?look=&key=" + q(FIRST)).json["look"], None)
        self.refused(post("/filter", {"id": "zzz"}), 400, "unknown filter")
        self.refused(post("/filter", b'{"id": "sepia"}', headers=dict(OURS, **{"Content-Type": "text/plain"})), 415)
        self.assertEqual(post("/filter/toggle").json["current"], "original")

    def test_what_hangs(self):
        fake(build=0.1)
        a = post("/playlist?albums=" + q("High country|"))
        self.assertTrue(a.json["ok"])
        self.assertNotIn("move", a.json)
        self.assertEqual(get("/collection.json").json["onWall"], ["High country"])
        until(lambda: media()["current"].get("gallery") == "High country")
        self.assertEqual(media()["playlist"]["selected"], ["High country"])
        self.assertIsNone(media()["move"])
        post("/playlist?albums=")
        self.assertIs(get("/collection.json").json["everything"], True)

    def test_galleries_order_parts_and_occasions(self):
        a = post("/playlists", {"name": "My two", "include": [FIRST, OTHER]}).json
        self.assertEqual((a["playlist"]["name"], a["playlist"]["count"]), ("My two", 2))
        self.assertIn("My two", get("/albums").json["playlists"])
        post("/playlists", {"name": "My pair", "oldName": "My two"})
        self.assertEqual(get("/albums").json["renamed"], {"My two": "My pair"})
        self.assertTrue(ask("DELETE", "/playlists?name=" + q("My pair")).json["ok"])
        self.assertEqual(post("/shuffle?mode=off").json["mode"], "off")
        self.refused(post("/shuffle?mode=zz"), 400)
        parts = get("/schedule").json["parts"]
        parts[0]["enabled"] = True
        self.assertIs(post("/schedule", {"parts": parts}).json["parts"][0]["enabled"], True)
        self.refused(post("/schedule", {"parts": [dict(parts[0], to="25:99")]}), 400)
        self.assertEqual(post("/when?dates=season:winter&key=" + q(FIRST)).json["when"], {"dates": ["season:winter"]})
        oid = get("/occasions").json["occasions"][0]["id"]
        self.assertIs(next(o for o in post("/occasions/skip?id=" + oid).json["occasions"] if o["id"] == oid)["skipped"], True)
        self.assertEqual(post("/occasions", {"keep": [oid]}).json["calendar"]["keep"], [oid])

    def test_a_note(self):
        a = post("/pixel", {"text": "Dinner is ready", "style": "neon", "effect": "none", "dwell": 0}).json
        self.assertEqual((a["ok"], a["dwell"]), (True, 0))
        p = get("/state").json["pixel"]
        self.assertEqual((p["active"], p["text"], p["style"], p["effect"], p["remainingSeconds"]), (True, "Dinner is ready", "neon", "none", -1))
        self.assertEqual(post("/pixel/clear").json["move"]["key"], FIRST)
        s = get("/state").json
        self.assertEqual((s["pixel"]["active"], s["media"]["move"]["action"], s["media"]["move"]["state"]), (True, "clear", "asked"))
        until(lambda: not get("/state").json["pixel"]["active"])
        self.assertEqual(media()["move"]["state"], "up")
        post("/pixel", {"text": "Back in a second", "dwell": 1})
        self.assertIs(get("/state").json["pixel"]["active"], True)
        until(lambda: not get("/state").json["pixel"]["active"])
        self.refused(post("/pixel", {"text": " "}), 400)
        self.assertEqual(post("/notes", {"style": "neon"}).json["style"], "neon")
        self.refused(post("/notes", {"style": "zz"}), 400, "unknown note style")
        self.refused(get("/notes/preview.webp?style=zz"), 400)

    def test_light_and_settings(self):
        self.assertTrue(get("/control?action=brightness&level=40").json["ok"])
        a = get("/ambient").json
        self.assertEqual((a["panelBrightness"], a["settings"]["autoBrightness"]), (40, False))
        self.assertIs(post("/ambient?auto=true").json["settings"]["autoBrightness"], True)
        get("/control?action=screen")
        self.assertIs(media()["screenOn"], True)                    # (a moment later)
        until(lambda: not media()["screenOn"])
        self.refused(get("/show?key=" + q(OTHER)), 404, "screen is off")
        a = post("/settings.json", {"name": "Hall", "intervalMinutes": 5, "quietHours": ["22:00-07:00"]}).json
        self.assertEqual((a["name"], a["intervalMinutes"], a["quietHours"]), ("Hall", 5, ["22:00-07:00"]))
        self.assertEqual(get("/state").json["app"]["name"], "Hall")

    def test_a_cartridge(self):
        fake(build=0.1)
        carts = get("/arcade/cartridges").json["cartridges"]
        good, bad = [next(c for c in carts if c["state"] == s) for s in ("plays", "nocore")]
        self.assertEqual(post("/arcade/play?id=" + good["id"]).json["asked"], {"id": good["id"], "state": "asked", "msg": ""})
        until(lambda: get("/arcade/play").json["asked"]["state"] == "playing")
        self.assertEqual(get("/arcade/play").json["playing"], good["id"])
        m = media()
        self.assertEqual(m["current"]["caps"], ["console", "cartridges"])
        self.fields(m["game"], {"games": NUMBER, "done": NUMBER, "leftSeconds": NUMBER})
        self.refused(post("/arcade/play?id=" + bad["id"]), 409)
        self.refused(post("/arcade/play?id=nope"), 404)
        self.refused(post("/arcade/play"), 400)

    def test_uploads(self):
        body = b"\xff\xd8\xff\xe0 not much of a photo"
        a = post("/upload?album=Garden&name=IMG_1.jpg", body, headers=dict(OURS, **{"Content-Type": "image/jpeg"})).json
        self.assertEqual((a["saved"], a["failed"], a["album"]), (["local:Garden/IMG_1.jpg"], [], "Garden"))
        self.assertEqual(post("/upload?album=Garden&name=IMG_1.jpg", body).json["saved"], ["local:Garden/IMG_1-2.jpg"])
        self.assertEqual(get("/thumb?key=" + q("local:Garden/IMG_1.jpg")).body, body)
        self.assertIn("Garden", [g["name"] for w in get("/collection.json").json["wings"] for g in w["galleries"]])
        a = post("/upload?name=IMG_2.HEIC", body)
        self.refused(a, 415, "HEIC")
        self.assertEqual((a.json["saved"], a.json["failed"][0]["file"]), ([], "IMG_2.HEIC"))
        self.refused(post("/upload?name=new.py", body), 403, "PIN")
        two = b"".join(b'--x\r\nContent-Disposition: form-data; name="file"; filename="%s"\r\n\r\nabc\r\n' % n for n in (b"a.png", b"b.heic"))
        a = post("/upload?album=Garden", two + b"--x--\r\n", headers=dict(OURS, **{"Content-Type": "multipart/form-data; boundary=x"})).json
        self.assertEqual((a["ok"], a["saved"], a["failed"][0]["file"]), (True, ["local:Garden/a.png"], "b.heic"))
        fake(maxUploadMB=1)
        self.refused(post("/upload?name=big.jpg", b"\0" * 3 * 1024 * 1024), 413, "the limit is 1 MB")
        a = post("/library/move?album=Yard&key=" + q("local:Garden/IMG_1.jpg")).json
        self.assertEqual(a["key"], "local:Yard/IMG_1.jpg")
        self.assertTrue(post("/library/delete?key=" + q(a["key"])).json["ok"])
        self.refused(post("/library/delete?key=" + q(a["key"])), 404)
        self.assertTrue(ask("DELETE", "/library/delete?key=" + q("local:Garden/a.png")).json["ok"])
        post("/library/delete?key=" + q("local:Scenes/small_worlds.py#snow_globe"))         # one file with two scenes: both go
        self.assertNotIn("small_worlds.py", get("/library.json").body.decode())


class BadDays(Case):
    """What POST /_test can ask for beyond the gates."""

    def test_no_answer(self):
        fake(silent=2)
        for _ in range(2):
            with self.assertRaises(ConnectionError):
                get("/control?action=next")
        self.assertIsNone(media()["move"])

    def test_the_lost_answer(self):
        fake(lose=1)
        self.assertEqual(get("/state").status, 200)                 # (only a change's answer is lost)
        with self.assertRaises(ConnectionError):
            get("/control?action=next&once=t9")
        move = media()["move"]
        again = get("/control?action=next&once=t9").json            # the same tap: answered now, not done twice
        self.assertEqual((again["move"]["id"], media()["move"]["id"]), (move["id"], move["id"]))
        log = [r for r in get("/_test/log").json["requests"] if r["path"] == "/control"]
        self.assertEqual([(r["status"], r["changed"]) for r in log], [(None, True), (200, False)])

    def test_loss_and_waits_come_from_the_seed(self):
        def run(seed):
            fake(reset=True, seed=seed, loss=0.4)
            got = []
            for _ in range(20):
                try:
                    got.append(get("/health").status)
                except ConnectionError:
                    got.append(None)
            return got
        a = run(5)
        self.assertEqual(run(5), a)
        self.assertNotEqual(run(6), a)
        self.assertTrue(None in a and 200 in a)
        fake(reset=True, delay=0.3)
        t = time.time()
        get("/health")
        self.assertGreaterEqual(time.time() - t, 0.3)

    def test_gone(self):
        fake(gone=0.5)
        with self.assertRaises(ConnectionError):
            get("/state")

        def back():
            try:
                return get("/state").status == 200
            except ConnectionError:
                return False
        until(back)

    def test_each_word_a_newer_server_can(self):
        self.assertNotIn("can", get("/state").json["app"])
        on = "/control?action=screen&on=1"
        self.assertIsNone(get("/preview.png?w=1080").headers["X-EO2-Key"])
        self.assertEqual(len(get("/preview.png?w=1080").body), len(get("/preview.png?w=270").body))
        get(on)                                                     # without the word on= is not read: it turns over
        until(lambda: not media()["screenOn"])
        for word in ("sharp", "screen", "anyhost", "showfor", "uploadonce", "large", "coverrow"):
            fake(reset=True, can=[word])
            app = get("/state").json["app"]
            self.assertEqual((app["id"], app["can"]), ("eo2-1a2b", [word]))
            self.assertEqual(get("/preview.png?w=1080").headers["X-EO2-Key"], "local:Quiet%20shores/low-tide.jpg" if word == "sharp" else None)
            self.assertEqual(get("/state", headers={"Host": "10.0.0.7"}).status, 200 if word == "anyhost" else 421)
            post("/show?seconds=11&key=" + q(OTHER))
            until(current(OTHER))
            self.assertEqual(media()["nextRotationInSeconds"] < 12, word == "showfor")
            self.assertEqual([post("/upload?once=upload-1&album=G&name=a.jpg", b"abc").json["saved"] for _ in range(2)],
                             [["local:G/a.jpg"], ["local:G/a.jpg" if word == "uploadonce" else "local:G/a-2.jpg"]])
            large = [get("/thumb?f=webp&s=960&key=" + q(FIRST)) for _ in range(2)]
            self.assertEqual([a.headers["X-EO2-Thumb"] for a in large], ["pending" if word == "large" else None, None])
            self.assertEqual(large[0].body, get("/thumb?f=webp&key=" + q(FIRST)).body)        # the small one, until it is made
            self.assertEqual(large[1].body == get("/file?key=" + q(FIRST)).body, word == "large")
            row = [get("/cover?f=webp&shape=row&" + keys) for keys in ("k0=" + q(FIRST), "k0=%s&k1=%s&k2=%s" % (q(FIRST), q(OTHER), q(FIRST)))]
            self.assertEqual([a.status for a in row], [200, 200] if word == "coverrow" else [400, 400])
            if word == "coverrow":
                self.assertEqual({struct.unpack(">II", a.body[16:24]) for a in row}, {(384, 224)})
                self.assertEqual(get("/cover?shape=round&k0=" + q(FIRST)).status, 400)
            if word == "screen":
                self.refused(get("/control?action=screen&on=yes"), 400)
                get(on)
                time.sleep(0.6)
                self.assertIs(media()["screenOn"], True)
        fake(reset=True, can=["large"], pin="1234")
        self.refused(get("/thumb?f=webp&s=960&key=" + q(FIRST)), 401)
        self.refused(get("/thumb?f=webp&s=960&key=" + q("local:Web/weather_board.web.json")), 401)
        self.assertEqual(get("/thumb?f=webp&s=160&key=" + q(FIRST)).status, 200)
        fake(reset=True, can=["sharp"])
        self.assertGreater(len(get("/preview.png?w=1080").body), len(get("/preview.png?w=270").body))
        fake(note="Hello")
        self.assertIsNone(get("/preview.png?w=270").headers["X-EO2-Key"])
        fake(can=None)
        self.assertNotIn("id", get("/state").json["app"])

    def test_the_list_of_clips(self):
        self.assertEqual(get("/clips.json").status, 404)
        self.assertNotIn("cartridge", get("/arcade/cartridges").json["cartridges"][0])
        fake(can=["clips"])
        a = get("/clips.json")
        clips = a.json["clips"]
        waves, boats = "local:Scenes/paper_waves.py#paper_waves", "local:Scenes/small_worlds.py#paper_boats"
        self.assertEqual((clips[waves][3], clips[boats][3]), (0, 1))
        self.assertNotIn(FIRST, clips)
        carts = get("/arcade/cartridges").json["cartridges"]
        self.assertIn("local:Scenes/corner_arcade.py#corner_arcade@" + carts[0]["cartridge"], clips)
        for key, (version, size, ms, cells) in clips.items():
            b = get("/clip.webp?key=%s&v=%s" % (q(key), version))
            self.assertEqual((b.status, len(b.body), b.body[8:12], len(version)), (200, size, b"WEBP", 8))
            self.assertIn("immutable", b.headers["Cache-Control"])
        self.assertEqual(get("/clip.webp?v=1&key=" + q(FIRST)).status, 404)
        self.assertEqual(get("/clips.json", headers={"If-None-Match": a.headers["ETag"]}).status, 304)
        fake(restart=0.1)
        until(lambda: get("/arcade/cartridges").status == 200)
        self.assertEqual([c["cartridge"] for c in get("/arcade/cartridges").json["cartridges"]], [c["cartridge"] for c in carts])
        fake(pin="1234")
        self.refused(get("/clips.json"), 401)

    def test_an_uploads_id(self):
        fake(can=["uploadonce"], busy={"path": "/upload", "times": 1})
        path = "/upload?album=Garden&name=a.jpg&once="
        self.refused(post(path + "u1", b"a photo"), 503)
        self.refused(post(path + "u1", b"a photo"), 400)
        self.assertEqual(post(path + "upload-1", b"a photo").json["saved"], ["local:Garden/a.jpg"])

    def test_a_cut_upload(self):
        a = cut_upload("/upload?album=Garden&name=cut.jpg", b"half a photo", 5000)
        self.assertEqual((a["ok"], a["saved"]), (True, ["local:Garden/cut.jpg"]))
        sizes = {f["key"]: f["size"] for a in get("/library.json").json["albums"] for f in a["files"]}
        self.assertEqual(sizes["local:Garden/cut.jpg"], 12)
        fake(can=["uploadonce"])
        self.assertIs(cut_upload("/upload?album=Garden&name=cut2.jpg&once=upload-7", b"half a photo", 5000)["ok"], False)
        self.assertEqual(post("/upload?album=Garden&name=cut2.jpg&once=upload-7", b"a photo").json["saved"], ["local:Garden/cut2.jpg"])

    def test_a_restart(self):
        fake(can=["uploadonce"])
        cart = get("/arcade/cartridges").json["cartridges"][0]["id"]
        first = get("/control?action=brightness&once=r1").json
        photo = post("/upload?album=G&name=a.jpg&once=upload-2", b"abc").json
        last = get("/control?action=next").json["move"]["id"]
        level = get("/ambient").json["panelBrightness"]
        fake(restart=0.6)
        self.assertIs(get("/state").json["app"]["starting"], True)
        self.refused(get("/library.json"), 503, "starting")
        until(lambda: get("/library.json").status == 200)
        self.assertEqual(get("/control?action=brightness&once=r1").json, first)
        self.assertNotEqual(get("/ambient").json["panelBrightness"], level)                 # forgotten: done a second time
        self.assertEqual(post("/upload?album=G&name=a.jpg&once=upload-2", b"abc").json, photo)    # kept
        self.assertNotEqual(get("/arcade/cartridges").json["cartridges"][0]["id"], cart)
        self.assertGreater(get("/control?action=next").json["move"]["id"], last)

    def test_one_path_only(self):
        fake(silent={"path": "/favourite", "times": 1}, lose={"path": "/less", "times": 1}, busy={"path": "/hold", "times": 1})
        self.assertEqual((get("/state").status, get("/library.json").status, get("/control?action=next").status), (200, 200, 200))
        with self.assertRaises(ConnectionError):
            post("/favourite?on=1&key=" + q(OTHER))
        self.assertNotIn(OTHER, [f["key"] for f in get("/favourites").json["favourites"]])
        with self.assertRaises(ConnectionError):
            post("/less?on=1&key=" + q(OTHER))
        self.refused(post("/hold?seconds=60&key=" + q(FIRST)), 503)
        self.assertEqual([post(p + q(OTHER)).status for p in ("/favourite?key=", "/less?key=", "/hold?key=")], [200] * 3)
        less = [f for a in get("/library.json").json["albums"] for f in a["files"] if f["key"] == OTHER][0]["less"]
        self.assertIs(less, True)

    def test_game_note_music_and_nothing(self):
        fake(game=True)
        m = media()
        self.assertEqual((m["game"]["games"], m["game"]["done"], m["game"]["leftSeconds"]), (3, 1, 240))
        self.assertIs(m["current"]["games"], True)
        fake(reset=True, note="Back at six")
        self.assertEqual(get("/state").json["pixel"]["text"], "Back at six")
        fake(reset=True, music=True)
        self.assertIs(get("/state").json["nowPlaying"]["takeover"]["showing"], True)
        self.assertTrue(post("/nowplaying/dismiss").json["ok"])
        self.assertIs(get("/state").json["nowPlaying"]["takeover"]["showing"], True)
        until(lambda: not get("/state").json["nowPlaying"]["takeover"]["showing"])
        fake(reset=True, notice=True)
        self.fields(media()["notice"], {"kind": WORD, "id": WORD, "remainingSeconds": NUMBER})
        fake(reset=True, noCartridges=True)
        self.assertEqual(get("/arcade/cartridges").json["cartridges"], [])
        fake(reset=True, empty=True)
        m = media()
        self.assertNotIn("current", m)
        self.assertEqual((m["rotationAssets"], m["upNext"]), (0, None))
        self.assertEqual(get("/library.json").json["albums"], [])
        self.assertEqual([g for w in get("/collection.json").json["wings"] for g in w["galleries"]], [])
        self.assertEqual(get("/control?action=next").status, 200)
        self.assertEqual(get("/preview.png").status, 200)

    def test_other_groups(self):
        before = {g["name"] for w in get("/collection.json").json["wings"] for g in w["galleries"]}
        fake(groups="other")
        wings = get("/collection.json").json["wings"]
        self.assertEqual(len(wings), 6)
        self.assertFalse({w["id"] for w in wings} & {"pictures", "living", "games", "clocks"})
        self.assertTrue(any(len(w["name"]) > 40 for w in wings))
        self.assertTrue(any("line" not in w for w in wings))
        self.assertTrue(any(not w["galleries"] for w in wings))
        self.assertEqual({g["name"] for w in wings for g in w["galleries"]}, before)
        for w in wings:
            for g in w["galleries"]:
                self.assertEqual(g["wing"], w["id"])
        ids = {w["id"] for w in wings}
        self.assertLessEqual({f["wing"] for a in get("/library.json").json["albums"] for f in a["files"] if "wing" in f}, ids)
        self.assertLessEqual({p["wing"] for p in get("/playlists").json["playlists"]}, ids)

    def test_a_reset(self):
        first = get("/library.json").json["albums"]
        post("/hide?key=" + q(FIRST))
        post("/upload?name=x.png", b"abc")
        get("/control?action=next")
        fake(reset=True, pin="1234")
        self.assertEqual(get("/library.json?pin=1234").json["albums"], first)
        self.assertTrue(current(FIRST)())
        self.assertIsNone(media()["move"])
        self.assertEqual(fake(reset=True)["pin"], None)
        self.assertEqual(get("/_test/log").json["requests"], [])

    def test_a_mistake_changes_nothing(self):
        a = ask("POST", "/_test", {"pin": "1234", "nonsense": 1}, {})
        self.refused(a, 400, "nonsense")
        self.assertIsNone(get("/_test").json["pin"])

    def test_the_log(self):
        get("/state")
        post("/favourite?on=1&key=" + q(OTHER))
        self.assertEqual(get("/_test/log").json["requests"], [
            {"method": "GET", "path": "/state", "query": {}, "status": 200, "changed": False},
            {"method": "POST", "path": "/favourite", "query": {"on": "1", "key": OTHER}, "status": 200, "changed": True}])

    def test_the_command_line(self):
        p, port = start("--pin", "4711", "--groups", "other", "--can", "sharp,showfor", "--delay", "0-0.01", "--note", "Hello", "--game")
        try:
            c = get("/_test", port=port).json
            self.assertEqual((c["pin"], c["groups"], c["can"], c["delay"], c["note"], c["game"]["done"]),
                             ("4711", "other", ["sharp", "showfor"], [0, 0.01], "Hello", 1))
            ask("POST", "/_test", {"pin": None}, {}, port)
            self.assertEqual(ask("POST", "/_test", {"reset": True}, {}, port).json["pin"], "4711")
        finally:
            stop(p)

    def test_two_requests_on_one_connection(self):
        with socket.create_connection(("127.0.0.1", PORT), 5) as s:
            s.sendall(b"GET /health HTTP/1.1\r\nHost: localhost\r\n\r\n" * 2)
            got = b""
            while got.count(b"\r\n\r\nok") < 2:
                more = s.recv(4096)
                self.assertTrue(more)
                got += more


# ---- the recorded documents: ci/fixtures/ --------------------------------------------------------------------------------------------

FIXTURES = os.path.join(HERE, "fixtures")
# what the app reads (notes to the app's types: a dict is an object, [x] a list of x, {"*": x} an object by id). In all recorded documents
# together each of these is there and not null at least once: a name misspelt in the app would decode too, and nobody would see it.
BRIEF = {k: 1 for k in ("key", "title", "type", "thumb", "favourite")}
CREDIT = {k: 1 for k in ("title", "artist", "date", "credit", "licence", "link")}
MOVE = {k: 1 for k in ("id", "action", "key", "title", "thumb", "favourite", "state", "error")}
HOLD = {"loops": 1, "seconds": 1, "games": 1}
READ = {
    "state": {
        "app": {k: 1 for k in ("version", "name", "pinSet", "setupPending", "starting", "phase", "id", "can")},
        "media": {"screenOn": 1, "rotationAssets": 1, "nextRotationInSeconds": 1, "notice": 1, "upNext": BRIEF, "move": MOVE,
                  "current": dict({k: 1 for k in ("key", "title", "originalFileName", "album", "gallery", "medium", "byHand", "games", "caps",
                                                  "mtime", "favourite", "less", "hidden", "holdText", "whenText")}, hold=HOLD, credit=CREDIT,
                                  filter={"id": 1, "name": 1, "scope": 1, "note": 1}),
                  "game": {"games": 1, "done": 1, "leftSeconds": 1}, "history": {"back": 1, "forward": 1},
                  "playlist": {"selected": 1, "intervalMinutes": 1, "shuffleMode": 1}},
        "pixel": {k: 1 for k in ("active", "text", "style", "effect", "remainingSeconds")},
        "ambient": {"available": 1, "panelBrightness": 1, "settings": {"autoBrightness": 1}},
        "capabilities": {"lightSensor": 1, "brightnessButton": 1},
        "progress": {"busy": 1, "items": [{k: 1 for k in ("id", "key", "seconds", "progress", "remainingSeconds")}]},
        "nowPlaying": {"takeover": {"showing": 1}}, "update": {"available": 1, "version": 1}},
    "library": {"albums": [{"name": 1, "files": [dict({k: 1 for k in (
        "key", "name", "title", "type", "mtime", "size", "error", "medium", "favourite", "less", "hidden", "games", "caps", "needsConfirm",
        "when", "twinOf", "layoutOf")}, credit={k: 1 for k in CREDIT if k != "title"}, hold=HOLD)]}]},
    "collection": {"wings": [{"id": 1, "name": 1, "line": 1, "galleries": [dict({k: 1 for k in (
        "name", "count", "onWall", "auto", "folder", "keys", "intervalMinutes", "look")}, covers=[{"key": 1, "t": 1}])]}]},
    "filters": {"families": [{"id": 1, "name": 1}], "filters": [{"id": 1, "name": 1, "family": 1, "desc": 1}], "current": 1,
                "effects": {"*": {"applies": 1, "note": 1}}},
    "notes": {"styles": [{"id": 1, "name": 1, "desc": 1}], "effects": [{"id": 1, "name": 1, "desc": 1}], "style": 1, "effect": 1},
    "cartridges": {"cartridges": [{k: 1 for k in ("title", "system", "systemName", "state", "how", "play", "id", "cartridge")}]},
    "clips": {"clips": {"*": 1}},
    "arcade": {"playing": 1, "asked": {"id": 1, "state": 1, "msg": 1}},
    "settings": {"name": 1, "intervalMinutes": 1, "quietHours": 1, "web": {"extraHosts": 1}},
    "clip": {"moves": 1, "again": 1, "clip": {k: 1 for k in ("url", "ms", "loops", "bytes", "pixel", "box", "mask")}},
    "upload": {"saved": 1, "failed": [{"file": 1, "error": 1}], "album": 1, "msg": 1},
    "answer": {"ok": 1, "msg": 1, "queued": 1, "favourite": 1, "less": 1, "hidden": 1,
               "move": {k: 1 for k in MOVE if k not in ("action", "state", "error")}}}


def recorded():
    """Every document of ci/fixtures/, made by the server as it is now: (its name, the document). The word before the first "-" is its kind."""
    key = {n: q(k) for n, k in (("first", FIRST), ("other", OTHER), ("globe", "local:Scenes/small_worlds.py#snow_globe"),
                                ("waves", "local:Scenes/paper_waves.py#paper_waves"), ("harbour", "local:Quiet shores/harbour.jpg"))}

    def state():
        return get("/state").json
    fake(reset=True, build=0)
    yield "state", state()
    yield "library", get("/library.json").json
    yield "collection", get("/collection.json").json
    yield "filters", get("/filters.json").json
    yield "notes", get("/notes").json
    yield "cartridges", get("/arcade/cartridges").json
    yield "arcade", get("/arcade/play").json
    yield "answer-heart", post("/favourite?on=1&key=" + key["other"]).json
    yield "answer-refused", get("/control?action=previous").json
    post("/hold?seconds=900&key=" + key["other"])
    post("/when?parts=evening&dates=season:winter&key=" + key["other"])
    fake(can=["sharp", "anyhost", "screen", "showfor", "uploadonce"])
    yield "settings", post("/settings.json", {"name": "Hall", "quietHours": ["23:00-07:00"], "web": {"extraHosts": ["frame.example"]}}).json
    yield "answer-show", post("/show?key=" + key["other"]).json
    until(current(OTHER))
    yield "state-by-hand", state()
    get("/control?action=previous")
    until(current(FIRST))
    yield "state-went-back", state()
    post("/hold?loops=3&key=" + key["waves"])
    yield "library-changed", get("/library.json").json
    get("/show?key=" + key["harbour"])
    until(current("local:Quiet shores/harbour.jpg"))
    yield "state-artist", state()
    fake(failShow="The file is damaged")
    get("/show?key=" + key["waves"])
    until(lambda: media()["move"]["state"] == "failed")
    yield "state-failed", state()
    fake(build=30)
    get("/show?key=" + key["waves"])
    until(lambda: media()["move"]["state"] == "building")
    yield "state-building", state()
    fake(build=0, update="1.5.0")
    until(current("local:Scenes/paper_waves.py#paper_waves"))
    yield "state-loops", state()
    get("/show?key=" + key["globe"])
    until(current("local:Scenes/small_worlds.py#snow_globe"))
    yield "clip-again", get("/clip.json?wall=1&key=" + key["globe"]).json
    yield "clip-dots", get("/clip.json?wall=1&key=" + key["globe"]).json
    yield "clip", get("/clip.json?key=" + key["waves"]).json
    post("/arcade/play?id=" + get("/arcade/cartridges").json["cartridges"][0]["id"])
    until(lambda: get("/arcade/play").json["asked"]["state"] == "playing")
    yield "arcade-playing", get("/arcade/play").json
    yield "state-arcade", state()
    yield "upload", post("/upload?album=Garden&name=photo-20260102-030405-1a2b.jpg&once=upload-1", b"a photo").json
    yield "upload-heic", post("/upload?album=Garden&name=photo.heic", b"a photo").json
    fake(reset=True, game=True)
    yield "state-game", state()
    fake(reset=True, note="Back at six")
    yield "state-note", state()
    fake(reset=True, music=True)
    yield "state-music", state()
    fake(reset=True, notice=True)
    yield "state-notice", state()
    fake(reset=True, starting=True)
    yield "state-starting", state()
    fake(reset=True, starting=0.6)
    yield "answer-queued", until(lambda: next((a.json for a in [get("/show?key=" + key["other"])] if a.status == 200), None))
    fake(reset=True, groups="other")
    yield "collection-other", get("/collection.json").json
    fake(reset=True, empty=True)
    yield "state-empty", state()
    yield "library-empty", get("/library.json").json
    yield "collection-empty", get("/collection.json").json
    fake(reset=True, can=["clips"])
    yield "cartridges-clips", get("/arcade/cartridges").json
    yield "clips", get("/clips.json").json
    fake(reset=True)


def records_of(pack):
    """{hash of the key: (time, picture)} of a pack, in its order."""
    assert pack[:8] == b"EO2PACK1", pack[:20]
    (count,), at, out = struct.unpack(">I", pack[8:12]), 12, {}
    while at < len(pack):
        name, (t, n) = pack[at:at + 8], struct.unpack(">IH", pack[at + 8:at + 14])
        out[name] = (t, pack[at + 14:at + 14 + n])
        at += 14 + n
    assert len(out) == count and at == len(pack)
    return out


def hash_of(key):
    return hashlib.sha1(key.encode("utf-8")).digest()[:8]


class Pack(Case):
    """/pictures.pack: all soft pictures in one answer."""
    PATH = "/pictures.pack"

    def setUp(self):
        super().setUp()
        fake(can=["pack"])

    def test_every_piece_with_a_picture_is_in_it(self):
        a = get(self.PATH, headers={})
        self.assertEqual((a.status, a.headers["Content-Type"]), (200, "application/octet-stream"))
        self.assertEqual((a.headers["X-EO2-Pack-From"], a.headers["X-EO2-Pack-Size"]), ("0", str(len(a.body))))
        got = records_of(a.body)
        self.assertEqual(next(iter(got)), hash_of(FIRST))
        files = [p for album in get("/library.json").json["albums"] for p in album["files"]]
        lacking = [p["key"] for p in files if hash_of(p["key"]) not in got]
        self.assertGreater(len(got), 20)
        self.assertLess(len(lacking), 4, lacking)
        for p in files:
            t, data = got.get(hash_of(p["key"]), (int(p["mtime"]), b"RIFF    WEBP"))
            self.assertEqual((t, data[:4], data[8:12]), (int(p["mtime"]), b"RIFF", b"WEBP"))
            self.assertLess(len(data), 2000)

    def test_it_goes_on_where_it_was(self):
        whole = get(self.PATH)
        name = whole.headers["X-EO2-Pack"]
        a = get("%s?v=%s&from=5000" % (self.PATH, name))
        self.assertEqual((a.headers["X-EO2-Pack-From"], a.headers["X-EO2-Pack-Size"]), ("5000", str(len(whole.body))))
        self.assertEqual(a.body, whole.body[5000:])
        for query in ("v=other&from=5000", "v=%s&from=%d" % (name, len(whole.body)), "v=%s&from=-3" % name, "from=5000"):
            a = get("%s?%s" % (self.PATH, query))
            self.assertEqual((a.headers["X-EO2-Pack-From"], a.body), ("0", whole.body), query)

    def test_its_name_changes_with_the_pictures(self):
        before = get(self.PATH)
        fake(pendingThumbs=30)
        after = get(self.PATH)
        self.assertEqual(len(records_of(after.body)), 0)
        self.assertNotEqual(before.headers["X-EO2-Pack"], after.headers["X-EO2-Pack"])

    def test_without_the_word_there_is_none(self):
        fake(can=["large"])
        self.assertEqual(get(self.PATH).status, 404)

    def test_it_needs_the_pin(self):
        fake(pin="1234")
        self.refused(get(self.PATH, headers={}), 401, "PIN required")
        self.assertEqual(get(self.PATH, headers={"X-EO2-PIN": "1234"}).status, 200)

    def test_nothing_new(self):
        whole = get(self.PATH)
        etag = whole.headers["ETag"]
        self.assertEqual(etag, '"%s"' % whole.headers["X-EO2-Pack"])
        a = get(self.PATH, headers={"If-None-Match": etag})
        self.assertEqual((a.status, a.body, a.headers["ETag"]), (304, b"", etag))
        self.assertEqual(get(self.PATH, headers={"If-None-Match": '"other"'}).body, whole.body)
        fake(pendingThumbs=30)
        self.assertEqual(get(self.PATH, headers={"If-None-Match": etag}).status, 200)

    def test_it_stays_as_it_was(self):
        fake(pendingThumbs=30, packStays=True)
        old = get(self.PATH)
        fake(pendingThumbs=0)
        self.assertEqual(get(self.PATH, headers={"If-None-Match": old.headers["ETag"]}).status, 304)
        fake(packStays=False)
        self.assertGreater(len(get(self.PATH).body), len(old.body))

    def test_with_more_of_them(self):
        few = records_of(get(self.PATH).body)
        fake(packMore=50)
        many = records_of(get(self.PATH).body)
        self.assertEqual(len(many), len(few) + 50)
        self.assertEqual(list(many)[:len(few)], list(few))

    def test_not_built_yet(self):
        fake(busy={"path": self.PATH, "times": 1})
        a = get(self.PATH)
        self.refused(a, 503)
        self.assertEqual((a.json["busy"], a.headers["Retry-After"]), (True, "2"))
        self.assertEqual(get(self.PATH).status, 200)

    def test_it_is_cut_as_often_as_asked_for(self):
        fake(packCut={"after": 3000, "times": 2})
        for _ in range(2):
            with self.assertRaises(http.client.IncompleteRead) as cut:
                get(self.PATH)
            self.assertEqual(len(cut.exception.partial), 3000)
        self.assertEqual(get(self.PATH).status, 200)

    def test_a_slow_one_holds_nobody_up(self):
        fake(packSpeed=100)
        c = http.client.HTTPConnection("127.0.0.1", PORT, timeout=10)
        c.request("GET", self.PATH)
        r = c.getresponse()
        self.assertEqual(r.read(8), b"EO2PACK1")
        since = time.time()
        self.assertEqual(get("/state").status, 200)
        fake(packSpeed=0)
        self.assertEqual(8 + len(r.read()), int(r.headers["X-EO2-Pack-Size"]))
        self.assertLess(time.time() - since, 3)
        c.close()


def missing(wanted, documents, where):
    """The names in `wanted` that no document has with a value."""
    if wanted == 1:
        return [] if any(d is not None for d in documents) else [where]
    if isinstance(wanted, list):
        return missing(wanted[0], [x for d in documents if isinstance(d, list) for x in d], where + "[]")
    documents = [d for d in documents if isinstance(d, dict)]
    if "*" in wanted:
        return missing(wanted["*"], [x for d in documents for x in d.values()], where + ".*")
    return [m for k, w in wanted.items() for m in missing(w, [d.get(k) for d in documents], where + "." + k)]


def shape(o):
    """A document's names and kinds, without its values: what must not differ between a recorded document and the server's."""
    if isinstance(o, dict):
        return {k: shape(v) for k, v in o.items()}
    if isinstance(o, list):
        return sorted({json.dumps(shape(x), sort_keys=True) for x in o})
    return "number" if isinstance(o, NUMBER) and not isinstance(o, bool) else type(o).__name__


class Fixtures(Case):
    def documents(self):
        out = {}
        for n in sorted(os.listdir(FIXTURES)):
            with open(os.path.join(FIXTURES, n), encoding="utf-8") as f:
                out[n[:-5]] = json.load(f)
        return out

    def test_everything_the_app_reads_is_in_them(self):
        docs = self.documents()
        lacking = [m for kind, wanted in READ.items()
                   for m in missing(wanted, [d for n, d in docs.items() if n.split("-")[0] == kind], kind)]
        self.assertEqual(lacking, [])

    def test_they_are_what_the_server_says(self):
        docs, now = self.documents(), dict(recorded())
        self.assertEqual(sorted(docs), sorted(now))
        for n in docs:
            self.assertEqual(shape(docs[n]), shape(now[n]), n + ": record them anew")


def record():
    setUpModule()
    try:
        os.makedirs(FIXTURES, exist_ok=True)
        for n in os.listdir(FIXTURES):
            os.remove(os.path.join(FIXTURES, n))
        for n, o in recorded():
            with open(os.path.join(FIXTURES, n + ".json"), "w", encoding="utf-8") as f:
                json.dump(o, f, indent=1, ensure_ascii=False)
                f.write("\n")
    finally:
        tearDownModule()


if __name__ == "__main__":
    record() if sys.argv[1:] == ["record"] else unittest.main()
