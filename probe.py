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
F={"songs":"II","videos":"IQ","albums":"IY","artists":"Ig"}
for q in ("nova scotia","עומר אדם"):
    a=ask("search",{"query":q}); print("==== no filter",q); skeleton(a.get("contents",{}),0,9)
    for c in find("musicCardShelfRenderer",a)[:1]: show("card",c,5000)
for kind,code in F.items():
    p="EgWKAQ"+code+"AWoMEA4QChADEAQQCRAF"
    a=ask("search",{"query":"daft punk discovery" if kind!="artists" else "daft punk","params":p}); print("====",kind); skeleton(a.get("contents",{}),0,9)
    rows=find("musicResponsiveListItemRenderer",a); print("rows",len(rows))
    for r in rows[:2]: show("row",r,4200)
    shelf=find("musicShelfRenderer",a)
    for s in shelf[:1]:
        show("continuations",s.get("continuations"),600)
        for i in s.get("contents",[])[-1:]:
            if "continuationItemRenderer" in i: show("contItem",i,800)
