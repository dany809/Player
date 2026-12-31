"""A small made-up YouTube Music, for the pictures and the tests.

Answers the way the real one does, boxes in boxes, so that the app reads it with
the code that reads the real one.
"""
HOST = "http://127.0.0.1:8123/"

# id: name, audience, cover
ARTISTS = {
    "UCnova": ("Nova Lane", "1.2M monthly audience", 0),
    "UClanterns": ("The Lanterns", "640K monthly audience", 1),
    "UCmira": ("Mira Sol", "2.4M monthly audience", 2),
    "UCotto": ("Otto Reyes", "88K monthly audience", 3),
    "UChalden": ("Halden", "212K monthly audience", 4),
    "UCnoa": ("נועה לב", "310K monthly audience", 5),
    "UCkestrel": ("Kestrel & Co.", "95K monthly audience", 6),
    "UCjuno": ("Juno Park", "1.9M monthly audience", 7),
    "UCyoav": ("יואב שחר", "74K monthly audience", 8),
    "UCama": ("Ama Bright", "530K monthly audience", 9),
    "UCpolar": ("Polar Arcade", "41K monthly audience", 10),
    "UCidris": ("Idris Vale", "17K monthly audience", 11),
    "UCmarlowe": ("Marlowe", "3.1M monthly audience", 12),
}
# Songs can credit an artist by another name than their own page has
OTHER_NAMES = {"UCnoa": "Noa Lev"}
# id: title, kind, year, artist, cover
ALBUMS = {
    "MPREbharbour": ("Harbour Lights", "Album", "2024", "UClanterns", 1),
    "MPREbmill": ("Live at the Old Mill", "Album", "2022", "UClanterns", 8),
    "MPREbpier": ("North Pier", "Album", "2020", "UClanterns", 12),
    "MPREbferry": ("Ferry Song", "Single", "2025", "UClanterns", 10),
    "MPREbsalt": ("Salt Letters", "EP", "2021", "UClanterns", 13),
    "MPREbhours": ("Small Hours", "Album", "2023", "UCnova", 0),
    "MPREbsuit": ("Second Hand Suit", "Album", "2019", "UCkestrel", 6),
    "MPREbmaps": ("מפות", "Album", "2024", "UCnoa", 5),
    "MPREbsky": ("Copper Sky", "Single", "2025", "UCmira", 2),
    "MPREbbridge": ("גשר מעל המים", "Album", "2018", "UCyoav", 8),
    "MPREbgreen": ("Greenhouse", "Album", "2021", "UCjuno", 7),
    "MPREbplain": ("Plain Speech", "EP", "2022", "UCama", 9),
    "MPREbwinter": ("Low Winter Sun", "Album", "2017", "UCidris", 11),
    "MPREbhome": ("Rooms by the Sea", "Album", "2020", "UCmarlowe", 12),
}
# title, artist, album, seconds. The number of a song is its place here.
SONGS = [
    ("Paper Moon", "UCnova", "MPREbhours", 214),
    ("Rock & Roll Lullaby (Don't Stop)", "UCkestrel", "MPREbsuit", 201),
    ("כל הדרכים מובילות אלייך הביתה כשהלילה יורד על העיר", "UCnoa", "MPREbmaps", 224),
    ("1 HOUR of Paper Moon | Sleep Mix", "UCnova", "MPREbhours", 3605),
    ("Slow Harbour", "UClanterns", "MPREbharbour", 187),
    ("Copper Sky", "UCmira", "MPREbsky", 236),
    ("אם תחזרי אליי לפני שהחורף ייגמר, אולי עוד נספיק לרקוד", "UCyoav", "MPREbbridge", 187),
    ("Marigold", "UCjuno", "MPREbgreen", 193),
    ("Say It Plain", "UCama", "MPREbplain", 169),
    ("Low Winter Sun", "UCidris", "MPREbwinter", 276),
    ("Half a World Away From the Place We Used to Call Home", "UCmarlowe", "MPREbhome", 243),
    ("Tidewater (Live at the Old Mill)", "UClanterns", "MPREbmill", 305),
    # The rest of an album
    ("Lamplight", "UClanterns", "MPREbharbour", 201),
    ("Rope and Tackle", "UClanterns", "MPREbharbour", 164),
    ("Gulls", "UClanterns", "MPREbharbour", 142),
    ("A Boat Called Tomorrow", "UClanterns", "MPREbharbour", 253),
    ("Half Tide", "UClanterns", "MPREbharbour", 218),
    ("What the Fog Keeps", "UClanterns", "MPREbharbour", 279),
    ("Last Ferry Home", "UClanterns", "MPREbharbour", 331),
    ("Ferry Song", "UClanterns", "MPREbferry", 176),
    ("Salt Letters", "UClanterns", "MPREbsalt", 190),
]
FOUND = range(12)
# Songs with a music video, which has a number like the song's
FILMED = [0, 1, 2, 4, 5, 6, 7, 10, 12]


def words(*runs):
    return {"runs": [run if isinstance(run, dict) else {"text": run} for run in runs]}


def link(text, id):
    return {"text": text, "navigationEndpoint": {"browseEndpoint": {"browseId": id}}}


DOT = {"text": " • "}


def cover(n, sides=(60, 120)):
    return {"musicThumbnailRenderer": {"thumbnail": {"thumbnails": [
        {"url": f"{HOST}cover{n}=w{side}-h{side}-l90-rj", "width": side, "height": side} for side in sides]}}}


def still(id):
    """A frame of a video, as wide as it is filmed."""
    return {"musicThumbnailRenderer": {"thumbnail": {"thumbnails": [{"url": f"{HOST}vi/{id}/hq720.jpg", "width": 400, "height": 225}]}}}


def play(id, kind):
    return {"watchEndpoint": {"videoId": id, "watchEndpointMusicSupportedConfigs": {"watchEndpointMusicConfig": {"musicVideoType": "MUSIC_VIDEO_TYPE_" + kind}}}}


def columns(*parts):
    return [{"musicResponsiveListItemFlexColumnRenderer": {"text": words(*part) if part else {}}} for part in parts]


def clock(seconds):
    hours, rest = divmod(seconds, 3600)
    return f"{hours}:{rest // 60:02d}:{rest % 60:02d}" if hours else f"{rest // 60}:{rest % 60:02d}"


def by(artist):
    return link(ARTISTS[artist][0], artist)


def song_id(n):
    return "find%07d" % n


def video_id(n):
    return "clip%07d" % n


def row(id, kind, picture, *parts, length=None):
    item = {
        "playlistItemData": {"videoId": id}, "thumbnail": picture, "flexColumns": columns(*parts),
        "overlay": {"musicItemThumbnailOverlayRenderer": {"content": {"musicPlayButtonRenderer": {"playNavigationEndpoint": play(id, kind)}}}},
    }
    if length:
        item["fixedColumns"] = [{"musicResponsiveListItemFixedColumnRenderer": {"text": words(length)}}]
    return {"musicResponsiveListItemRenderer": item}


def found_song(n):
    title, artist, album, seconds = SONGS[n]
    return row(song_id(n), "ATV", cover(ALBUMS[album][4]), [title], [by(artist), DOT, link(ALBUMS[album][0], album), DOT, clock(seconds)], ["12M plays"])


def listed_song(n):
    """As in the list of all songs of an artist"""
    title, artist, album, seconds = SONGS[n]
    return row(song_id(n), "ATV", cover(ALBUMS[album][4]), [title], [by(artist)], ["12M plays"], [link(ALBUMS[album][0], album)], length=clock(seconds))


def found_video(n):
    title, artist, _, seconds = SONGS[n]
    return row(video_id(n), "OMV", still(video_id(n)), [f"{ARTISTS[artist][0]} - {title} (Official Video)"], [by(artist), DOT, "8.1M views", DOT, clock(seconds + 9)])


def place(id, picture, *parts):
    return {"musicResponsiveListItemRenderer": {"thumbnail": picture, "flexColumns": columns(*parts), "navigationEndpoint": {"browseEndpoint": {"browseId": id}}}}


def found_artist(id):
    name, audience, n = ARTISTS[id]
    return place(id, cover(n), [OTHER_NAMES.get(id, name)], ["Artist", DOT, audience])


def found_album(id):
    title, kind, year, artist, n = ALBUMS[id]
    return place(id, cover(n), [title], [kind, DOT, by(artist), DOT, year])


def tile(title, under, picture, target):
    return {"musicTwoRowItemRenderer": {"title": words(title), "subtitle": words(*under), "thumbnailRenderer": picture, "navigationEndpoint": target}}


def album_tile(id):
    title, kind, year, _, n = ALBUMS[id]
    return tile(title, [year] if kind == "Album" else [kind, DOT, year], cover(n, (226, 544)), {"browseEndpoint": {"browseId": id}})


def shelf(title, tiles, everything=None):
    header = {"title": words(title)}
    if everything:
        header["moreContentButton"] = {"buttonRenderer": {"navigationEndpoint": {"browseEndpoint": {"browseId": everything, "params": title}}}}
    return {"musicCarouselShelfRenderer": {"header": {"musicCarouselShelfBasicHeaderRenderer": header}, "contents": tiles}}


def results(rows, more=None):
    found = {"contents": rows}
    if more:
        found["continuations"] = [{"nextContinuationData": {"continuation": more}}]
    return {"contents": {"tabbedSearchResultsRenderer": {"tabs": [{"tabRenderer": {"content": {"sectionListRenderer": {"contents": [{"musicShelfRenderer": found}]}}}}]}}}


def named(query, name):
    return any(word in name.lower() for word in query.lower().split() if len(word) > 2)


def search(body):
    if "continuation" in body:
        return {"continuationContents": {"musicShelfContinuation": {"contents": [found_song(n) for n in range(12, len(SONGS))]}}}
    query, tab = body.get("query", ""), body.get("params", "")[6:8]
    if "nothing" in query.lower():
        return {"contents": {"sectionListRenderer": {"contents": [{"itemSectionRenderer": {"contents": [{"messageRenderer": {"text": words("No results found")}}]}}]}}}
    # What fits the words comes first, and then everything else.
    def sort(items, name):
        return sorted(items, key=lambda item: not named(query, name(item)))
    if tab == "IQ":
        return results([found_video(n) for n in sort(FILMED, lambda n: SONGS[n][0] + " " + ARTISTS[SONGS[n][1]][0])])
    if tab == "Ig":
        return results([found_artist(id) for id in sort(ARTISTS, lambda id: ARTISTS[id][0])])
    if tab == "IY":
        return results([found_album(id) for id in sort(ALBUMS, lambda id: ALBUMS[id][0] + " " + ARTISTS[ALBUMS[id][3]][0])])
    songs = range(len(SONGS)) if "harbour" in query.lower() else FOUND
    # The only song of this album is known as a video, not as a song.
    hidden = 10 if "rooms by the sea" in query.lower() else None
    return results([found_song(n) for n in songs if n != hidden], more="more" if songs == FOUND else None)


def hints(body):
    text = body.get("input", "").lower()
    searches = [name.lower() for name, _, _ in ARTISTS.values() if name.lower().startswith(text)]
    searches += [title.lower() for title, *_ in SONGS if text in title.lower() and "hour of" not in title.lower()]
    people = [id for id, (name, _, _) in ARTISTS.items() if text and name.lower().startswith(text)]
    return {"contents": [
        {"searchSuggestionsSectionRenderer": {"contents": [
            {"searchSuggestionRenderer": {"suggestion": words(name), "navigationEndpoint": {"searchEndpoint": {"query": name}}}} for name in searches[:6]]}},
        {"searchSuggestionsSectionRenderer": {"contents": [place(id, cover(ARTISTS[id][2]), [ARTISTS[id][0]], [ARTISTS[id][1]]) for id in people[:2]]}},
    ]}


def queued(n, id):
    """A song as it stands in a queue."""
    title, artist, album, seconds = SONGS[n]
    return {"playlistPanelVideoRenderer": {
        "videoId": id, "title": words(title), "lengthText": words(clock(seconds)),
        "longBylineText": words(by(artist), DOT, link(ALBUMS[album][0], album), DOT, ALBUMS[album][2]),
        "thumbnail": {"thumbnails": [{"url": f"{HOST}cover{ALBUMS[album][4]}=w544-h544-l90-rj", "width": 544, "height": 544}]},
        "navigationEndpoint": play(id, "ATV" if id.startswith("find") else "OMV"),
    }}


def queue(body):
    """What is known about songs, by their IDs. One that is gone spoils it all."""
    items = []
    for id in body.get("videoIds", []):
        n = int(id[4:]) if id[4:].isdigit() else -1
        if not id.startswith(("find", "clip")) or not 0 <= n < len(SONGS):
            return None
        items.append({"content": queued(n, id)})
    return {"queueDatas": items}


def radio(body):
    """Songs that go with one of the library or a real one, which comes first itself. One lasts an hour."""
    id = body.get("videoId", "")
    if not id.startswith("demo") and id not in ("fXFLjct5agw", "dQw4w9WgXcQ", "uPudE8nDog0"):
        return None
    itself = {"playlistPanelVideoRenderer": {"videoId": id, "title": words("Itself"), "lengthText": words("3:20"), "longBylineText": words(by("UCnova")), "navigationEndpoint": play(id, "ATV")}}
    first = sum(map(ord, id))
    return {"contents": {"playlistPanelRenderer": {"contents": [itself] + [queued(n, song_id(n)) for n in ((first + i) % len(SONGS) for i in range(len(SONGS)))]}}}


def artist_page(id):
    name, audience, n = ARTISTS[id]
    songs = [k for k in range(len(SONGS)) if SONGS[k][1] == id and SONGS[k][3] < 3000]
    songs += [k for k in FOUND if k not in songs and SONGS[k][3] < 3000][:max(0, 3 - len(songs))]
    own = [a for a in ALBUMS if ALBUMS[a][3] == id]
    albums, singles = [a for a in own if ALBUMS[a][1] == "Album"], [a for a in own if ALBUMS[a][1] != "Album"]
    films = [k for k in FILMED if SONGS[k][1] == id]
    sections = [{"musicShelfRenderer": {
        "title": words("Top songs"), "bottomEndpoint": {"browseEndpoint": {"browseId": "VLOLAK" + id}},
        "contents": [row(song_id(k), "ATV", cover(ALBUMS[SONGS[k][2]][4]), [SONGS[k][0]], [by(id)], ["12M plays"], [link(ALBUMS[SONGS[k][2]][0], SONGS[k][2])]) for k in songs[:5]],
    }}]
    if albums:
        sections.append(shelf("Albums", [album_tile(a) for a in albums], "MPAD" + id))
    if singles:
        sections.append(shelf("Singles & EPs", [album_tile(a) for a in singles]))
    if films:
        sections.append(shelf("Videos", [tile(SONGS[k][0], [by(id), DOT, "8.1M views"], still(video_id(k)), play(video_id(k), "OMV")) for k in films]))
    others = [a for a in ARTISTS if a != id][:7]
    sections.append(shelf("Fans might also like", [
        tile(ARTISTS[a][0], [ARTISTS[a][1]], cover(ARTISTS[a][2], (226, 544)), {"browseEndpoint": {"browseId": a}}) for a in others]))
    header = {"title": words(OTHER_NAMES.get(id, name)), "monthlyListenerCount": words(audience), "thumbnail": {"musicThumbnailRenderer": {"thumbnail": {"thumbnails": [
        {"url": f"{HOST}wide{n}=w{w}-h{h}-p-l90-rj", "width": w, "height": h} for w, h in ((540, 225), (1440, 600), (1920, 800))]}}}}
    return {"header": {"musicImmersiveHeaderRenderer": header}, "contents": {"singleColumnBrowseResultsRenderer": {"tabs": [
        {"tabRenderer": {"content": {"sectionListRenderer": {"contents": sections}}}}]}}}


def album_page(id):
    title, kind, year, artist, n = ALBUMS[id]
    songs = [k for k in range(len(SONGS)) if SONGS[k][2] == id and SONGS[k][3] < 3000]
    # A track that has a music video comes as that video.
    rows = [row(video_id(k) if k in FILMED else song_id(k), "OMV" if k in FILMED else "ATV", cover(n), [SONGS[k][0]], [], ["12M plays"], length=clock(SONGS[k][3])) for k in songs]
    header = {
        "title": words(title), "subtitle": words(kind, DOT, year), "straplineTextOne": words(by(artist)), "thumbnail": cover(n, (226, 544)),
        "buttons": [{"musicPlayButtonRenderer": {"playNavigationEndpoint": {"watchPlaylistEndpoint": {"playlistId": "OLAK5uy_" + id}}}}],
    }
    return {"contents": {"twoColumnBrowseResultsRenderer": {
        "secondaryContents": {"sectionListRenderer": {"contents": [{"musicShelfRenderer": {"contents": rows}}]}},
        "tabs": [{"tabRenderer": {"content": {"sectionListRenderer": {"contents": [{"musicResponsiveHeaderRenderer": header}]}}}}],
    }}}


def browse(body):
    id = body.get("browseId", "")
    if id in ARTISTS:
        return artist_page(id)
    if id in ALBUMS:
        return album_page(id)
    if id.startswith("VLOLAK"):
        songs = [n for n in range(len(SONGS)) if SONGS[n][1] == id[6:] and SONGS[n][3] < 3000]
        return {"contents": {"x": {"musicPlaylistShelfRenderer": {"contents": [listed_song(n) for n in songs or FOUND]}}}}
    if id.startswith("MPAD"):
        return {"contents": {"x": {"gridRenderer": {"items": [album_tile(a) for a in ALBUMS if ALBUMS[a][3] == id[4:] and ALBUMS[a][1] == "Album"]}}}}
    return None


def answer(path, body):
    """An answer, or None when there is no such thing."""
    asked = path.partition("/youtubei/v1/")[2]
    return {"search": search, "browse": browse, "music/get_queue": queue, "next": radio, "music/get_search_suggestions": hints}.get(asked, lambda _: None)(body)
