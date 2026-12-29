//  Home.swift
//  Yattee
//
//  Three arrangements of the existing Home sections and their track rows.

import SwiftUI

extension Study {
    var home: some View {
        let first: CGFloat = 101
        let block = isSignal ? inside : isPaper ? (inside-14)/2 + 53 : min(298,inside * 0.74)
        let historyY = first + block + (isPaper ? 23 : 15)
        let historyH: CGFloat = isPaper ? 178 : (inside-24)/3 + 46
        let moreY = historyY + historyH + (isPaper ? 62 : 54)
        return ScrollView(.vertical,showsIndicators:false) {
            ZStack(alignment:.topLeading) {
                masthead
                section("Favorites",number:"01").offset(y:62)
                if isSignal {
                    mosaic.offset(y:first)
                } else if isPaper {
                    covers([0,1]).offset(y:first)
                } else {
                    Button { select(0,open:true) } label: {
                        poster(w:inside,h:block)
                    }.offset(x:edge,y:first)
                }
                section("History",number:"02").offset(y:historyY)
                if isPaper {
                    trackList([3,2,4]).offset(y:historyY + 39)
                } else {
                    covers([3,2,5]).offset(y:historyY + 39)
                }
                section("You May Like",number:"03").offset(y:moreY)
                trackList(isPaper ? [5,1] : [4,5]).offset(y:moreY + 39)
            }
            .frame(width:width,height:moreY+175,alignment:.topLeading)
        }.frame(width:width, height:contentHeight)
    }

    private var masthead: some View {
        ZStack(alignment:.leading) {
            if isSignal { Glyph(.equalizer,23,accent) }
            Text(isSignal ? "LISTEN NOW" : "Listen now")
                .font(.system(size:isPaper ? 39 : isSignal ? 26 : 33,
                              weight:isPaper ? .regular : isSignal ? .black : .bold,
                              design:isPaper ? .serif : .default))
                .offset(x:isSignal ? 36 : 0)
            Glyph(.settings,22,fg).offset(x:inside-24)
        }
        .frame(width:inside,height:62,alignment:.leading).offset(x:edge)
    }

    private func section(_ name: String, number: String) -> some View {
        ZStack(alignment:.leading) {
            if isPaper || isSignal {
                Rectangle().fill(fg.opacity(isPaper ? 0.55 : 0.20)).frame(width:inside,height:1).offset(y:-18)
            }
            if isSignal {
                Text(number).foregroundColor(accent)
                    .font(.system(size:12, weight:.bold,design:.monospaced))
            }
            Text(isPaper || isSignal ? name.uppercased() : name)
                .font(.system(size:isPaper ? 12 : isSignal ? 14 : 21,weight:isPaper ? .semibold : .bold))
                .tracking(isPaper ? 1.7 : isSignal ? 0.7 : 0)
                .offset(x:isSignal ? 22 : 0)
            if number != "03" {
                Glyph(.right,14,muted).offset(x:inside-15)
            }
        }.frame(width:inside,height:38,alignment:.leading).offset(x:edge)
    }

    private func covers(_ indices: [Int]) -> some View {
        let gap: CGFloat = isPaper ? 14 : 12
        let side = (inside+gap)/CGFloat(indices.count)-gap
        return ZStack(alignment:.topLeading) {
            ForEach(0..<indices.count, id: \.self) { i in
                let n = indices[i]
                Button { select(n, open:true) } label: {
                    ZStack(alignment:.topLeading) {
                        Sleeve(track:n,width:side,height:side,radius:radius)
                        Text(catalog[n].title)
                            .font(.system(size:isPaper ? 20 : 14,weight:.bold,design:isPaper ? .serif : .default))
                            .lineLimit(1).offset(y:side+7)
                        Text(catalog[n].artist).font(.system(size:12)).foregroundColor(muted)
                            .offset(y:side+(isPaper ? 32 : 26))
                    }.frame(width:side,height:side+46,alignment:.topLeading).contentShape(Rectangle())
                }.accessibilityLabel(catalog[n].title)
                .offset(x:edge+CGFloat(i)*(side+gap))
            }
        }.frame(width:width,height:side+46,alignment:.topLeading)
    }

    private func poster(w: CGFloat, h: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            Sleeve(track:0,width:w,height:h,radius:18)
            Text(catalog[0].title).font(.system(size:25,weight:.bold)).offset(x:16,y:h-62)
            Text(catalog[0].artist).font(.system(size:14,weight:.medium))
                .foregroundColor(.white.opacity(0.78)).offset(x:17,y:h-30)
            Circle().fill(ink(catalog[0].light)).frame(width:44,height:44).offset(x:w-60,y:h-58)
            Glyph(active && playing && current == 0 ? .equalizer : .play,20,ink(catalog[0].deep))
                .offset(x:w-48,y:h-46)
        }.frame(width:w,height:h).contentShape(Rectangle())
    }

    private var mosaic: some View {
        let side = (inside - 8)/2
        return ZStack(alignment:.topLeading) {
            ForEach(0..<4) { n in
                Button { select(n,open:true) } label: {
                    ZStack(alignment:.bottomLeading) {
                        Sleeve(track:n,width:side,height:side,radius:radius)
                        Text(catalog[n].title).font(.system(size:13,weight:.bold))
                            .padding(.horizontal,9).padding(.vertical,6)
                            .background(ink(0x0D0F10).opacity(0.93))
                            .cornerRadius(4).offset(x:9,y:-9)
                    }.frame(width:side,height:side).contentShape(Rectangle())
                }.accessibilityLabel(catalog[n].title)
                .offset(x:edge+CGFloat(n%2)*(side+8),y:CGFloat(n/2)*(side+8))
            }
        }.frame(width:width,height:inside,alignment:.topLeading)
    }

    private func trackList(_ indices:[Int]) -> some View {
        ZStack(alignment:.topLeading) {
            ForEach(0..<indices.count,id: \.self) { i in
                let n = indices[i]
                Button { select(n,open:true) } label: {
                    ZStack(alignment:.leading) {
                        Sleeve(track:n,width:46,height:46,radius:isPaper ? 1 : 7)
                        Text(catalog[n].title)
                            .font(.system(size:isPaper ? 18 : 16,weight:.semibold,design:isPaper ? .serif : .default))
                            .offset(x:58,y:-10)
                        Text(catalog[n].artist).font(.system(size:13)).foregroundColor(muted)
                            .offset(x:58,y:11)
                        Text(clockText(catalog[n].duration))
                            .font(.system(size:12,design:.monospaced)).foregroundColor(muted)
                            .offset(x:inside-34)
                    }.frame(width:inside,height:59,alignment:.leading).contentShape(Rectangle())
                }.accessibilityLabel(catalog[n].title)
                .offset(x:edge,y:CGFloat(i)*59)
            }
        }.frame(width:width,height:CGFloat(indices.count)*59,alignment:.topLeading)
    }
}
