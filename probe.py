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

SONGS="EgWKAQIIAWoMEA4QChADEAQQCRAF"
def lines(label,v,n=2600): show(label,v,n)
# suggestions
a=ask("music/get_search_suggestions",{"input":"daft p"}); show("suggest",a.get("contents"),3500)
a=ask("music/get_search_suggestions",{"input":"עומר א"}); show("suggest he",[[ "".join(r["text"] for r in x["suggestion"]["runs"]) for x in find("searchSuggestionRenderer",a)], [x.get("navigationEndpoint") for x in find("searchSuggestionRenderer",a)][:1]],1500)
# continuation
a=ask("search",{"query":"daft punk","params":SONGS}); c=find("nextContinuationData",a)[0]["continuation"]
b=ask("search",{}, "&ctoken="+urllib.parse.quote(c)+"&continuation="+urllib.parse.quote(c)+"&type=next"); print("continuation rows",len(find("musicResponsiveListItemRenderer",b))); skeleton(b,0,6); print([k for k in b]); 
b2=ask("search",{"continuation":c}); print("body continuation rows",len(find("musicResponsiveListItemRenderer",b2)))
print("cover url:",find("thumbnails",a)[0][-1]["url"])
# album
a=ask("browse",{"browseId":"MPREb_7ltM34kr0mH"}); print("==== album"); skeleton({k:v for k,v in a.items() if k in("contents","header")},0,12)
for h in find("musicResponsiveHeaderRenderer",a)[:1]: show("album header",{k:v for k,v in h.items() if k not in("buttons",)},4000)
r=find("musicResponsiveListItemRenderer",a); print("rows",len(r)); show("track",r[0] if r else None,3500)
for x in find("musicCarouselShelfRenderer",a): show("carousel",x.get("header"),700)
show("album microformat",a.get("microformat"),700)
# artist
a=ask("browse",{"browseId":"UCRr1xG_2WIDs18a6cIiCxeA"}); print("==== artist"); skeleton({k:v for k,v in a.items() if k in("contents","header")},0,12)
show("artist header",{k:v for k,v in (find("musicImmersiveHeaderRenderer",a) or find("musicVisualHeaderRenderer",a) or [{}])[0].items() if k not in("subscriptionButton",)},4000)
for s in find("musicShelfRenderer",a):
    show("shelf title",[s.get("title"),s.get("bottomEndpoint"),s.get("bottomText")],900); rr=s.get("contents",[]); print("n",len(rr)); show("shelf row",rr[0],2600)
for s in find("musicCarouselShelfRenderer",a):
    show("carousel head",s.get("header"),1200); it=s.get("contents",[]); print("n",len(it)); show("item",it[0],2200)
# lookup of several songs at once
a=ask("music/get_queue",{"videoIds":["Smi8vAbm_8o","L93-7vRfxNs","dQw4w9WgXcQ"]}); print("==== queue"); show("queue",a.get("queueDatas",[])[:1],3500); print(len(a.get("queueDatas",[])))
# a song with its video
a=ask("next",{"videoId":"Smi8vAbm_8o","playlistId":"RDAMVMSmi8vAbm_8o","params":"wAEB","enablePersistentPlaylistPanel":True,"isAudioOnly":True,"tunerSettingValue":"AUTOMIX_SETTING_NORMAL"})
w=find("playlistPanelVideoWrapperRenderer",a); print("==== wrappers",len(w)); show("counterpart",[x.get("counterpart") for x in w[:1]],3000)
print("tabs",[t.get("tabRenderer",{}).get("title") for t in find("tabs",a)[0]] if find("tabs",a) else None)
