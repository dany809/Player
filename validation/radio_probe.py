"""Asks YouTube Music which songs go with a song, and prints what comes back.

The app asks the same question for Shuffle, Related Songs and You May Like.
Run it to see whether YouTube still answers in the shape the app expects.
"""
import json
import sys
import time
import urllib.error
import urllib.request

MUSIC = "https://music.youtube.com/youtubei/v1/next?prettyPrint=false"
VIDEO = "https://www.youtube.com/youtubei/v1/next?prettyPrint=false"
AGENT = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
         "(KHTML, like Gecko) Version/18.5 Safari/605.1.15")


def ask(url, body, origin):
    request = urllib.request.Request(url, data=json.dumps(body).encode(), headers={
        "Content-Type": "application/json", "User-Agent": AGENT, "Origin": origin,
        "X-Origin": origin, "Cookie": "SOCS=CAI",
    })
    start = time.time()
    try:
        with urllib.request.urlopen(request, timeout=15) as answer:
            data = json.load(answer)
            return data, answer.status, time.time() - start
    except urllib.error.HTTPError as error:
        return {"error": error.read()[:300].decode("utf-8", "replace")}, error.code, time.time() - start


def panels(node, found):
    """Every song of the list in order, without the video twins of songs."""
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "playlistPanelVideoRenderer":
                found.append(value)
            elif key != "counterpart":
                panels(value, found)
    elif isinstance(node, list):
        for value in node:
            panels(value, found)
    return found


def text(value):
    if not value:
        return ""
    return value.get("simpleText") or "".join(run.get("text", "") for run in value.get("runs", []))


def show(label, found):
    print(f"  {label}: {len(found)} songs")
    for song in found[:14]:
        kind = (song.get("navigationEndpoint", {}).get("watchEndpoint", {})
                .get("watchEndpointMusicSupportedConfigs", {}).get("watchEndpointMusicConfig", {}).get("musicVideoType", "-"))
        by = text(song.get("longBylineText")) or text(song.get("shortBylineText"))
        print(f"    {song.get('videoId')}  {text(song.get('lengthText')):>8}  {kind.replace('MUSIC_VIDEO_TYPE_', ''):<6} {text(song.get('title'))[:60]}  |  {by[:60]}")


def music_body(video, radio=True):
    body = {
        "context": {"client": {"clientName": "WEB_REMIX", "clientVersion": time.strftime("1.%Y%m%d.01.00", time.gmtime()),
                               "hl": "en"}, "user": {}},
        "enablePersistentPlaylistPanel": True, "isAudioOnly": True, "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
        "videoId": video, "playlistId": "RDAMVM" + video,
    }
    if radio:
        body["params"] = "wAEB"
    return body


def video_body(video):
    return {
        "context": {"client": {"clientName": "WEB", "clientVersion": "2.20260708.00.00", "hl": "en"}},
        "videoId": video, "playlistId": "RD" + video,
    }


def first(node, key):
    """The first value stored under a key, wherever it is."""
    if isinstance(node, dict):
        if key in node:
            return node[key]
        node = list(node.values())
    if isinstance(node, list):
        for value in node:
            found = first(value, key)
            if found is not None:
                return found
    return None


def lookup(query):
    """The video that YouTube lists first for some words."""
    data, _, _ = ask("https://www.youtube.com/youtubei/v1/search?prettyPrint=false", {
        "context": {"client": {"clientName": "WEB", "clientVersion": "2.20260708.00.00", "hl": "en"}}, "query": query,
    }, "https://www.youtube.com")
    video = first(data.get("contents", {}), "videoRenderer") or {}
    print(f"\n'{query}' is {video.get('videoId')}: {text(video.get('title'))} ({text(video.get('lengthText'))})")
    return video.get("videoId")


def main():
    seeds = sys.argv[1:] or ["dQw4w9WgXcQ"]
    detailed = False
    for seed in seeds:
        if " " in seed:
            seed = lookup(seed)
            if not seed:
                continue
        print("Seed", seed)
        for radio in (True, False):
            data, status, took = ask(MUSIC, music_body(seed, radio), "https://music.youtube.com")
            found = panels(data.get("contents", {}), [])
            show(f"music radio={radio} HTTP {status} {took:.2f}s", found)
            if not found:
                print("    keys:", list(data)[:8], json.dumps(data)[:300])
            elif not detailed:
                detailed = True
                print("    first entry:", json.dumps(found[min(1, len(found) - 1)])[:2600])
        data, status, took = ask(VIDEO, video_body(seed), "https://www.youtube.com")
        found = panels(data.get("contents", {}), [])
        show(f"video mix HTTP {status} {took:.2f}s", found)
        if not found:
            print("    keys:", list(data)[:8], json.dumps(data)[:300])


main()
