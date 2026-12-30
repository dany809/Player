import json, urllib.request, urllib.parse, datetime, sys
def ask(path, body, query=""):
    client={"clientName":"WEB_REMIX","clientVersion":"1."+datetime.datetime.utcnow().strftime("%Y%m%d")+".01.00","hl":"en"}
    body={"context":{"client":client},**body}
    r=urllib.request.Request("https://music.youtube.com/youtubei/v1/"+path+"?prettyPrint=false"+query,data=json.dumps(body).encode(),headers={
        "Content-Type":"application/json","Origin":"https://music.youtube.com","Cookie":"SOCS=CAI",
        "User-Agent":"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"})
    try:
        t=datetime.datetime.utcnow()
        with urllib.request.urlopen(r,timeout=15) as a:
            d=a.read(); print(f"-- {path} {len(d)} bytes in {(datetime.datetime.utcnow()-t).total_seconds():.2f}s"); return json.loads(d)
    except Exception as e:
        print("FAILED",path,e, getattr(e,'read',lambda:b'')()[:300]); return {}
DROP={"trackingParams","clickTrackingParams","menu","accessibility","accessibilityData","loggingContext","playlistItemData_","badges_","overlay_","responseContext","topbar","itemSectionHeader","accessibilityPlayData","accessibilityPauseData","loggingDirectives","visibility","commandMetadata"}
def slim(v,depth=0):
    if isinstance(v,dict): return {k:slim(x,depth+1) for k,x in v.items() if k not in DROP}
    if isinstance(v,list): return [slim(x,depth+1) for x in v]
    if isinstance(v,str) and len(v)>90: return v[:90]+"…"
    return v
def find(key,v):
    out=[]
    if isinstance(v,dict):
        for k,x in v.items():
            if k==key: out.append(x)
            out+=find(key,x)
    elif isinstance(v,list):
        for x in v: out+=find(key,x)
    return out
def show(label,v,n=2600):
    s=json.dumps(slim(v),ensure_ascii=False); print("##",label,len(s)); print(s[:n])
def skeleton(v,depth=0,limit=7):
    if depth>limit: return
    if isinstance(v,dict):
        for k,x in v.items():
            if k in DROP: continue
            if isinstance(x,(dict,list)):
                extra=f" [{len(x)}]" if isinstance(x,list) else ""
                if "Renderer" in k or k in("contents","header","continuations","tabs","items"): print("  "*depth+k+extra); skeleton(x,depth+1,limit)
                else: skeleton(x,depth,limit) if depth<limit else None
    elif isinstance(v,list):
        for x in v[:3]: skeleton(x,depth,limit)

SONGS="EgWKAQIIAWoMEA4QChADEAQQCRAF"; VIDEOS="EgWKAQIQAWoMEA4QChADEAQQCRAF"; ARTISTS="EgWKAQIgAWoMEA4QChADEAQQCRAF"
def txt(v): return "".join(r.get("text","") for r in (v or {}).get("runs",[]))
def panel(a):
    for q in a.get("queueDatas",[]) or [{"content":c} for c in (find("playlistPanelRenderer",a) or [{}])[0].get("contents",[])]:
        c=q.get("content",{}); w=c.get("playlistPanelVideoWrapperRenderer"); r=c.get("playlistPanelVideoRenderer") or (w or {}).get("primaryRenderer",{}).get("playlistPanelVideoRenderer") or {}
        kind=(find("musicVideoType",r.get("navigationEndpoint",{})) or [""])[0].replace("MUSIC_VIDEO_TYPE_","")
        print("  ",r.get("videoId"),kind,txt(r.get("title")),"|",txt(r.get("longBylineText")),"|",txt(r.get("lengthText")),"| wrapped" if w else "", [ (x["counterpartRenderer"]["playlistPanelVideoRenderer"]["videoId"]) for x in (w or {}).get("counterpart",[])], [t["width"] for t in r.get("thumbnail",{}).get("thumbnails",[])], list(c.keys()))
print("== album as a queue"); panel(ask("music/get_queue",{"playlistId":"OLAK5uy_mz6eafmqdRHSaR4IwG0ll6J6rgv0_ZpGw"}))
print("== top songs as a queue"); a=ask("music/get_queue",{"playlistId":"OLAK5uy_lNVBcjNtiCwq-n95uoxJ-Gd4vsfMkyZNs"}); print(len(a.get("queueDatas",[]))); a["queueDatas"]=a.get("queueDatas",[])[:4]; panel(a)
print("== next, not audio only"); a=ask("next",{"videoId":"khnokW3Mw24","enablePersistentPlaylistPanel":True,"isAudioOnly":False}); panel(a)
print("== next, album list"); a=ask("next",{"playlistId":"OLAK5uy_mz6eafmqdRHSaR4IwG0ll6J6rgv0_ZpGw","enablePersistentPlaylistPanel":True,"isAudioOnly":True}); panel(a)
print("== lookup of uploads"); panel(ask("music/get_queue",{"videoIds":["khnokW3Mw24","a5uQMwRMHcs","dQw4w9WgXcQ","XwxLwG2_Sxk","fXFLjct5agw","sTwmZksK8Ww","xxxxxxxxxxx"]}))
def rows(a):
    for r in find("musicResponsiveListItemRenderer",a):
        cols=[txt(c.get("musicResponsiveListItemFlexColumnRenderer",{}).get("text")) for c in r.get("flexColumns",[])]
        kind=(find("musicVideoType",r) or [""])[0].replace("MUSIC_VIDEO_TYPE_",""); pt=(find("pageType",r.get("navigationEndpoint",{})) or [""])[0]
        print("  ",(r.get("playlistItemData") or {}).get("videoId"),kind,pt,cols, bool(r.get("badges")), r.get("musicItemRendererDisplayPolicy"))
for q in ("daft punk instant crush","עומר אדם פרצופים","omer adam","travis scott fein","asdkjhqweoiuzxcmnb"):
    print("== songs",q); rows(ask("search",{"query":q,"params":SONGS}))
print("== videos"); rows(ask("search",{"query":"daft punk instant crush","params":VIDEOS}))
for q in ("עומר אדם","omer adam","noa kirel"): print("== artists",q); rows(ask("search",{"query":q,"params":ARTISTS}))
def page(id):
    a=ask("browse",{"browseId":id}); print("  header",list((a.get("header") or {}).keys()), txt(((a.get("header") or {}).get("musicImmersiveHeaderRenderer") or (a.get("header") or {}).get("musicVisualHeaderRenderer") or {}).get("title")),[ (x.get("url") or "")[-60:] for x in (find("thumbnails",a.get("header") or {}) or [[]])[0]])
    for s in find("musicShelfRenderer",a): print("   shelf",txt(s.get("title")),len(s.get("contents",[])))
    for s in find("musicCarouselShelfRenderer",a): print("   row",txt((s["header"]["musicCarouselShelfBasicHeaderRenderer"]).get("title")),len(s["contents"]),[txt(x["musicTwoRowItemRenderer"]["title"]) for x in s["contents"][:3] if "musicTwoRowItemRenderer" in x],[txt(x["musicTwoRowItemRenderer"]["subtitle"]) for x in s["contents"][:3] if "musicTwoRowItemRenderer" in x])
print("== a plain channel"); page("UCuAXFkgsw1L7xaCfnd5JJOw")
print("== omer adam"); 
a=ask("search",{"query":"עומר אדם","params":ARTISTS}); ids=[(find("browseId",r.get("navigationEndpoint",{})) or [""])[0] for r in find("musicResponsiveListItemRenderer",a)]; print(ids[:3]); page(ids[0]) if ids else None
print("== discography"); a=ask("browse",{"browseId":"MPADUCRr1xG_2WIDs18a6cIiCxeA","params":"ggMIegYIARoCAQI%3D"}); print(len(find("musicTwoRowItemRenderer",a)),[txt(x["title"]) for x in find("musicTwoRowItemRenderer",a)[:20]])
print("== message"); a=ask("search",{"query":"asdkjhqweoiuzxcmnb","params":SONGS}); show("nothing",a.get("contents"),900)
