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

a=ask("browse",{"browseId":"MPREb_7ltM34kr0mH"}); print("== album rows")
def cols(r): return [txt(c.get("musicResponsiveListItemFlexColumnRenderer",{}).get("text")) for c in r.get("flexColumns",[])]+["FIX"]+[txt(c.get("musicResponsiveListItemFixedColumnRenderer",{}).get("text")) for c in r.get("fixedColumns",[])]
for r in find("musicResponsiveListItemRenderer",a): print("  ",(r.get("playlistItemData") or {}).get("videoId"),(find("musicVideoType",r) or [""])[0][-3:],cols(r),txt(r.get("index")))
h=find("musicResponsiveHeaderRenderer",a)[0]; print("play ids",find("playlistId",h.get("buttons"))[:3])
# a compilation and a Hebrew album
q=ask("search",{"query":"now that's what i call music","params":"EgWKAQIYAWoMEA4QChADEAQQCRAF"}); r=find("musicResponsiveListItemRenderer",q)[:3]; print([cols(x) for x in r],[ (find("browseId",x.get("navigationEndpoint",{})) or [""])[0] for x in r])
q=ask("search",{"query":"omer adam","params":"EgWKAQIYAWoMEA4QChADEAQQCRAF"}); r=find("musicResponsiveListItemRenderer",q); print([cols(x) for x in r[:12]]); id=(find("browseId",r[0].get("navigationEndpoint",{})) or [""])[0]
a=ask("browse",{"browseId":id}); print("== hebrew album",id)
for r in find("musicResponsiveListItemRenderer",a): print("  ",(r.get("playlistItemData") or {}).get("videoId"),(find("musicVideoType",r) or [""])[0][-3:],cols(r),txt(r.get("index")), r.get("musicItemRendererDisplayPolicy"))
h=find("musicResponsiveHeaderRenderer",a)[0]; print(txt(h["title"]),"|",txt(h["subtitle"]),"|",txt(h.get("straplineTextOne")),"|",txt(h.get("secondSubtitle")))
# all songs of an artist
a=ask("browse",{"browseId":"VLOLAK5uy_lNVBcjNtiCwq-n95uoxJ-Gd4vsfMkyZNs","params":"ggMCCAI%3D"}); print("== all songs"); skeleton({k:v for k,v in a.items() if k in("contents","header")},0,9)
rr=find("musicResponsiveListItemRenderer",a); print(len(rr)); [print("  ",(r.get("playlistItemData") or {}).get("videoId"),(find("musicVideoType",r) or [""])[0][-3:],cols(r)) for r in rr[:4]]; print("cont",[k for k in ("nextContinuationData","continuationItemRenderer") if find(k,a)], json.dumps(slim((find("continuationItemRenderer",a) or [None])[-1]))[:500])
# columns of an artist's top songs
a=ask("browse",{"browseId":"UCRr1xG_2WIDs18a6cIiCxeA"}); print("== top songs"); [print("  ",cols(r),[ (find("browseId",c) or [""])[0] for c in r["flexColumns"]]) for r in find("musicShelfRenderer",a)[0]["contents"] for r in [r["musicResponsiveListItemRenderer"]]]
print("== lookup of uploads"); panel(ask("music/get_queue",{"videoIds":["khnokW3Mw24","a5uQMwRMHcs","dQw4w9WgXcQ","XwxLwG2_Sxk","fXFLjct5agw","sTwmZksK8Ww"]}))
print("== a deleted one"); panel(ask("music/get_queue",{"videoIds":["khnokW3Mw24","aaaaaaaaaaa"]})); panel(ask("music/get_queue",{"videoIds":["aaaaaaaaaaa"]}))
print("== topic channel page"); 
def rows(a):
    for r in find("musicResponsiveListItemRenderer",a):
        cols=[txt(c.get("musicResponsiveListItemFlexColumnRenderer",{}).get("text")) for c in r.get("flexColumns",[])]
        kind=(find("musicVideoType",r) or [""])[0].replace("MUSIC_VIDEO_TYPE_",""); pt=(find("pageType",r.get("navigationEndpoint",{})) or [""])[0]
        print("  ",(r.get("playlistItemData") or {}).get("videoId"),kind,pt,cols, bool(r.get("badges")), r.get("musicItemRendererDisplayPolicy"))

def page(id):
    a=ask("browse",{"browseId":id}); hd=a.get("header") or {}; print("  header",list(hd.keys()), [txt(v.get("title")) for v in hd.values() if isinstance(v,dict)],[txt(v.get("monthlyListenerCount") or v.get("subscriptionButton",{}).get("subscribeButtonRenderer",{}).get("subscriberCountText")) for v in hd.values() if isinstance(v,dict)])
    for s in find("musicShelfRenderer",a): print("   shelf",txt(s.get("title")),len(s.get("contents",[])))
    for s in find("musicCarouselShelfRenderer",a): print("   row",txt((s["header"]["musicCarouselShelfBasicHeaderRenderer"]).get("title")),len(s["contents"]))
for id in ("UC38IQsAvIsxxjztdMZQtwHA","UCwobzUc3z-0PrFpoRxNszXQ","UCSJ4gkVC6NrvII8umztf0Ow","UCaaaaaaaaaaaaaaaaaaaaaa"): page(id)
a=ask("search",{"query":"daft punk instant crush","params":SONGS}); kk=find("watchEndpoint",find("musicResponsiveListItemRenderer",a)[0])[:1]; show("w",kk)
