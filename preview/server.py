"""Local stand-in for artwork, lyrics and search while screenshots are taken."""
import http.server, json, pathlib, re, socketserver, sys, time, urllib.parse
import music

ART = pathlib.Path(sys.argv[1])

# Original words, written for these previews.
MOON = """Streetlight hums above the station
Rain is writing on the glass
I keep a seat for your reflection
Every window that I pass

Paper moon, hold on a little longer
Paper moon, the night is nearly through
Fold me in the corner of the morning
I'll be coming home to you

Tickets fading in my pocket
Names of cities I outgrew
All the maps were only paper
Every road was only you"""
GARDEN = """Nothing here is made for keeping
Still we water every pane
Light comes in and light goes sleeping
Leaves its fingerprints like rain

In the glass garden
We grow what we can"""
ROUND = """Asking why the road would ever let me go, I'm still a passenger
Sleeping on the shoulder of a town I never thought I would remember
I don't mind if every other headlight passes by without me
Morning takes the longest way around the hills, so I am following
Nobody has told the river that the bridge is closed for winter
Unforgettably, extraordinarily, irresponsibly late"""
YAREACH = """ירח מלא מעל העיר
ואני עוד מחכה
כל החלונות דולקים
ורק שלך כבוי

תגידי מה נשאר לי
מהלילה הארוך"""


def timed(text, start=62.0, step=4.2):
    out, t = [], start
    for line in text.split("\n"):
        out.append("[%02d:%05.2f] %s" % (int(t // 60), t % 60, line))
        t += step if line else 5.0
    return "\n".join(out)


def by_word(song):
    """The same words the way Lastwave Lyrics sends them, two long notes included."""
    rows, t = [], 62.0
    for line in song["plainLyrics"].split("\n"):
        words, at = [], t
        for word in line.split():
            words.append({"text": word + " ", "start": round(at * 1000)})
            at += 0.16 + 0.07 * len(word)
        if line:
            rows.append({"start": round(t * 1000), "end": round((at + 0.2) * 1000), "text": line, "isBg": False, "words": words})
        t += 4.2 if line else 5.0
    return {"title": song["trackName"], "artist": song["artistName"], "durationMs": song["duration"] * 1000, "syncType": "word", "source": "lastwave", "lines": rows}


SONGS = {
    ("papermoon", "novalane"): dict(trackName="Paper Moon", artistName="Nova Lane", duration=214, plainLyrics=MOON, syncedLyrics=timed(MOON)),
    ("glassgarden", "halden"): dict(trackName="Glass Garden", artistName="Halden", duration=199, plainLyrics=GARDEN, syncedLyrics=None),
    ("longwayround", "bramosei"): dict(trackName="Long Way Round", artistName="Bram Osei", duration=214, plainLyrics=ROUND, syncedLyrics=timed(ROUND, 80)),
    ("ירחמלא", "נועהלב"): dict(trackName="ירח מלא", artistName="נועה לב", duration=224, plainLyrics=YAREACH, syncedLyrics=timed(YAREACH)),
    # As long as the video that plays in the tests
    ("coppersky", "mirasol"): dict(trackName="Copper Sky", artistName="Mira Sol", duration=180, plainLyrics=MOON, syncedLyrics=timed(MOON)),
    # Known here by the artist's English name only. As long as the sound that plays in the tests.
    ("כלהדרכיםמובילותאלייךהביתהכשהלילהיורדעלהעיר", "noalev"): dict(
        trackName="כל הדרכים מובילות אלייך הביתה כשהלילה יורד על העיר", artistName="Noa Lev", duration=180, plainLyrics=YAREACH, syncedLyrics=timed(YAREACH)),
}


# What search finds: name as YouTube sends it, channel, seconds, cover
FOUND = [
    ("Nova Lane - Paper Moon (Official Audio)", "Nova Lane", 214, 0),
    ("Rock &amp; Roll Lullaby (Don&#39;t Stop) [Official Video]", "Kestrel &amp; Co.", 201, 6),
    ("נועה לב - כל הדרכים מובילות אלייך הביתה כשהלילה יורד על העיר (הקליפ הרשמי)", "נועה לב", 224, 5),
    ("1 HOUR of Paper Moon | Sleep Mix", "Sleepy Loops", 3605, 13),
    ("Slow Harbour", "The Lanterns - Topic", 187, 1),
    ("Mira Sol - Copper Sky", "MiraSolVEVO", 236, 2),
    ("יואב שחר ולהקת הגשר - אם תחזרי אליי לפני שהחורף ייגמר, אולי עוד נספיק לרקוד", "יואב שחר - הערוץ הרשמי", 187, 8),
    ("Marigold | Official Visualizer", "Juno Park", 193, 7),
    ("Say It Plain", "Ama Bright - Topic", 169, 9),
    ("Low Winter Sun", "Idris Vale - Topic", 276, 11),
    ("Half a World Away From the Place We Used to Call Home", "Marlowe", 243, 12),
    ("Tidewater (Live at the Old Mill)", "The Lanterns", 305, 8),
]


def snippet(n):
    title, channel, _, cover = FOUND[n]
    art = {"url": f"http://127.0.0.1:8123/art{cover}.jpg", "width": 480, "height": 360}
    return {"title": title, "description": "", "channelId": f"channel{cover}", "channelTitle": channel,
            "liveBroadcastContent": "none", "thumbnails": {"default": art, "medium": art, "high": art}}


def youtube(path, query):
    """The parts of the YouTube Data API that the app uses."""
    if path.endswith("/videos"):
        items = []
        for id in query.get("id", "").split(","):
            n = int(id[4:]) % len(FOUND) if id.startswith("find") else None
            seconds = 200 if n is None else FOUND[n][2]
            hours, rest = divmod(seconds, 3600)
            item = {"id": id, "contentDetails": {"duration": "PT%s%dM%dS" % (f"{hours}H" if hours else "", rest // 60, rest % 60)}}
            if n is not None and "snippet" in query.get("part", ""):
                item["snippet"] = snippet(n)
            items.append(item)
        return 200, {"items": items}
    words = query.get("q", "").lower()
    if "refused" in words:
        return 403, {"error": {"code": 403, "errors": [{"reason": "quotaExceeded"}]}}
    if "slow" in words:
        time.sleep(9)
    if "nothing" in words:
        return 200, {"items": []}
    return 200, {"items": [{"id": {"kind": "youtube#video", "videoId": "find%07d" % n}, "snippet": snippet(n)} for n in range(len(FOUND))]}


def key(text):
    return "".join(c for c in text.lower() if c.isalnum())


# While a test keeps this file, there is no connection.
OFFLINE = pathlib.Path.home() / "Library/Caches/player-taps/offline"


class Handler(http.server.BaseHTTPRequestHandler):
    # Like YouTube, it hangs up on somebody who doesn't go on reading.
    timeout = 25

    def parse_request(self):
        if not super().parse_request():
            return False
        if OFFLINE.exists():
            self.close_connection = True
            return False
        return True

    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        query = {k: v[0] for k, v in urllib.parse.parse_qs(url.query).items()}
        if url.path.startswith("/api/"):
            song = SONGS.get((key(query.get("track_name", "")), key(query.get("artist_name", ""))))
            if url.path == "/api/get":
                close = song and abs(song["duration"] - float(query.get("duration", 0))) <= 2
                return self.reply(200 if close else 404, json.dumps(song if close else {"code": 404, "name": "TrackNotFound"}).encode(), "application/json")
            return self.reply(200, json.dumps([song] if song else []).encode(), "application/json")
        if url.path.startswith("/youtube/v3/"):
            status, answer = youtube(url.path, query)
            return self.reply(status, json.dumps(answer).encode(), "application/json")
        if url.path == "/v1/lyrics":
            song = SONGS.get((key(query.get("title", "")), key(query.get("artist", ""))))
            timed = song and song["syncedLyrics"] and song["trackName"] != "Long Way Round"
            return self.reply(200 if timed else 404, json.dumps(by_word(song) if timed else {"code": 404}).encode(), "application/json")
        file = ART / pathlib.Path(url.path).name
        if url.path == "/flaky.mp4":
            # A video that YouTube refuses the first time
            file, first = ART / "clip.mp4", time.time() - REFUSED[0] > 45
            if first:
                REFUSED[0] = time.time()
                return self.reply(404, b"", "text/plain")
        if url.path in ("/breaks.m4a", "/halts.mp4", "/ends.mp4"):
            # A connection that breaks off after a third of the song or its picture, and can't be picked up for a while, or never
            file, since = ART / ("tone.m4a" if url.path == "/breaks.m4a" else "clip.mp4"), 1 if url.path == "/ends.mp4" else time.time() - BROKEN[0]
            at = int((self.headers.get("Range", "") or "bytes=0-")[6:].partition("-")[0] or 0)
            if since > 300:
                BROKEN[0] = time.time()
            if since > 300 or since < 25:
                if at > file.stat().st_size // 3:
                    return self.reply(403, b"", "text/plain")
                body = file.read_bytes()
                self.send_response(206)
                for name, value in (("Content-Type", "audio/mp4" if file.suffix == ".m4a" else "video/mp4"), ("Accept-Ranges", "bytes"), ("Content-Length", str(len(body) - at)), ("Content-Range", f"bytes {at}-{len(body) - 1}/{len(body)}")):
                    self.send_header(name, value)
                self.end_headers()
                try:
                    self.wfile.write(body[at:len(body) // 3])
                except (BrokenPipeError, ConnectionResetError, TimeoutError):
                    pass
                self.close_connection = True
                return
        if picture := re.match(r"/(cover|wide)(\d+)=", url.path):
            # YouTube Music names the size that it wants.
            file = ART / f"{picture[1]}{picture[2]}.jpg"
        elif frame := re.match(r"/vi/\w{4}(\d{7})/", url.path):
            file = ART / f"art{music.ALBUMS[music.SONGS[int(frame[1]) % len(music.SONGS)][2]][4]}.jpg"
        if file.is_file():
            kind = {".m4a": "audio/mp4", ".mp4": "video/mp4"}.get(file.suffix, "image/jpeg")
            body, wanted = file.read_bytes(), self.headers.get("Range", "")
            if wanted.startswith("bytes="):
                first, _, last = wanted[6:].partition("-")
                first = int(first or 0)
                last = min(int(last or len(body) - 1), len(body) - 1)
                return self.reply(206, body[first:last + 1], kind, f"bytes {first}-{last}/{len(body)}")
            return self.reply(200, body, kind)
        self.reply(404, b"", "text/plain")

    def do_POST(self):
        """YouTube Music. Its search can be slow, or closed, by the words that are searched for."""
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        query = body.get("query", "").lower()
        if "slow song" in query:
            time.sleep(6)
        closed = "refused" in query or "backup" in query
        answer = None if closed else music.answer(self.path.split("?")[0], body)
        self.reply(200 if answer else 403 if closed else 404, json.dumps(answer or {"error": {"code": 403}}).encode(), "application/json")

    def reply(self, status, body, kind, part=None):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Accept-Ranges", "bytes")
        if part:
            self.send_header("Content-Range", part)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass  # The player skipped ahead.
        except TimeoutError:
            print("hung up on", self.path, flush=True)

    def log_message(self, *args):
        print(self.path, args[1], flush=True)


REFUSED = [0.0]
BROKEN = [0.0]


class Server(http.server.ThreadingHTTPServer):
    request_queue_size = 64

    def server_bind(self):
        """Python looks up this Mac's name here, which can take half a minute."""
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


Server(("127.0.0.1", 8123), Handler).serve_forever()
