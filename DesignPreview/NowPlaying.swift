//  NowPlaying.swift
//  Yattee
//
//  Visual alternatives for the music deck. Controls change the preview
//  fixtures only. The app's player service is never initialized here.

import Foundation
import SwiftUI

extension Study {
    var nowPlaying: some View {
        let extent = max(deckHeight,655)
        let artwork = min(extent - 401, width * 1.03)
        let middle = (extent-345-51)/2+51
        return ZStack {
            playerHeader.offset(y:26 - extent/2)
            if isPaper {
                jacket(space:artwork).offset(y:middle-extent/2)
            } else if isSignal {
                dial(side:min(artwork-8,inside-9)).offset(y:middle-extent/2)
            } else {
                Sleeve(track:current,width:width,height:artwork).offset(y:middle-extent/2)
            }
            metadata.offset(y:extent/2-296)
            timeline.offset(y:extent/2-226)
            transport.offset(y:extent/2-144)
            volume.offset(y:extent/2-73)
            utilityRow.offset(y:extent/2-26)
        }
        .frame(width:width,height:extent)
    }

    private var playerHeader: some View {
        HStack(spacing:0) {
            Button { show(false) } label: {
                Glyph(.down,21,fg).frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Collapse Now Playing")
            Spacer()
            Text(isPaper || isSignal ? "NOW PLAYING" : "Now Playing")
                .font(.system(size:isPaper || isSignal ? 12 : 15,weight:.semibold,
                              design:isSignal ? .monospaced : .default))
                .tracking(isPaper ? 2 : isSignal ? 1.1 : 0)
            Spacer()
            if isPaper {
                heart(22,accent).frame(width:44,height:44)
            } else {
                Glyph(playing ? .equalizer : .pause,16,accent).frame(width:44,height:44)
            }
        }.frame(width:inside+16,height:51)
    }

    // MARK: - The paper sleeve

    private func jacket(space: CGFloat) -> some View {
        let side = min(space - 20,inside * 0.811)
        let record = side * 0.968
        let spread = min(inside-side,side*0.237)
        return ZStack(alignment:.leading) {
            ZStack {
                Circle().fill(ink(0x171718))
                Path { p in
                    for i in 0..<25 {
                        let inset = record * (0.016 + Double(i) * 0.011)
                        p.addEllipse(in:CGRect(x:inset,y:inset,width:record-2*inset,height:record-2*inset))
                    }
                }.stroke(ink(0x494945),lineWidth:0.65)
                Circle().fill(ink(song.paper)).frame(width:record*0.37,height:record*0.37)
            }
            .frame(width:record,height:record)
            .padding(.leading,side+spread-record)
            Sleeve(track:current,width:side,height:side,radius:2)
        }
        .frame(width:side+spread,height:space)
    }

    // MARK: - Radial dial

    private func dial(side: CGFloat) -> some View {
        let inset = side * 0.056
        let label = side - 2 * inset
        return ZStack {
            Circle().fill(ink(0x202325))
            Path { p in
                for i in 0..<120 {
                    let radius = i%10 == 0 ? 0.443 : 0.465
                    let a = Double(i) * Double.pi / 60.0
                    p.move(to:CGPoint(x:side*(0.5+radius*sin(a)),y:side*(0.5-radius*cos(a))))
                    p.addLine(to:CGPoint(x:side*(0.5+0.49*sin(a)),y:side*(0.5-0.49*cos(a))))
                }
            }.stroke(Color.white.opacity(0.39),lineWidth:1.2)
            Sleeve(track:current,width:label,height:label)
                .clipShape(Circle())
            Path { p in
                let n = Int(160 * fraction)
                for i in 0...n {
                    let a = Double(i) * Double.pi / 80
                    let xy = CGPoint(x:side*(0.5+0.498*sin(a)),y:side*(0.5-0.498*cos(a)))
                    if i == 0 { p.move(to:xy) } else { p.addLine(to:xy) }
                }
            }.stroke(accent,lineWidth:3)
            Circle().fill(ink(0x101313)).frame(width:side*0.128,height:side*0.128)
            Circle().fill(accent).frame(width:side*0.038,height:side*0.038)
        }.frame(width:side,height:side)
    }

    private var metadata: some View {
        HStack(spacing:0) {
            if isPaper { Spacer() }
            VStack(alignment:isPaper ? .center : .leading,spacing:3) {
                Text(isSignal ? song.title.uppercased() : song.title)
                    .font(.system(size:isPaper ? 34 : isSignal ? 29 : 30,
                                  weight:isPaper ? .semibold : isSignal ? .black : .bold,
                                  design:isPaper ? .serif : .default))
                    .lineLimit(1)
                Text(song.artist)
                    .font(.system(size:17,weight:.medium))
                    .foregroundColor(isPaper ? accent : muted)
            }
            Spacer()
            if !isPaper { heart(26, saved[current] ? accent : fg) }
        }.frame(width:inside,height:84)
    }

    // MARK: - Transport

    private var timeline: some View {
        let position = Int(Double(song.duration) * fraction)
        return VStack(spacing:0) {
            ZStack(alignment:.leading) {
                if isSignal {
                    pulse(color:fg.opacity(0.31), count:82)
                    pulse(color:accent,count:Int(82 * fraction))
                } else {
                    trackRail(width:inside,value:fraction,filled:isPaper ? fg : accent,thickness:4,thumb:12)
                }
            }
            .frame(width:inside,height:33)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { value in
                fraction = max(0, min(1, value.location.x / inside))
            })
            .accessibilityLabel("Playback position")
            HStack {
                Text(clockText(position))
                Spacer()
                Text("−" + clockText(song.duration-position))
            }
            .font(.system(size:12,weight:.medium,design:.monospaced))
            .foregroundColor(muted)
            .frame(width:inside,height:19)
        }.frame(width:inside,height:64)
    }

    private func pulse(color: Color, count: Int) -> some View {
        Path { p in
            for i in 0..<count {
                let t = Double(i)
                let x = inside * (t + 0.5)/82
                let h = 1.5 + abs(5 * sin(t * 0.57) + 4 * sin(t * 0.13) + 4.6 * sin(t * 2.8))
                p.move(to: CGPoint(x:x,y:16.5-h))
                p.addLine(to: CGPoint(x:x,y:16.5+h))
            }
        }.stroke(color,style:StrokeStyle(lineWidth:2.5,lineCap:.round))
        .frame(width:inside,height:33)
    }

    private func trackRail(width: CGFloat, value: Double, filled: Color,
                           thickness: CGFloat, thumb: CGFloat) -> some View {
        ZStack(alignment:.leading) {
            Capsule().fill(fg.opacity(0.21)).frame(width:width,height:thickness)
            Capsule().fill(filled).frame(width:width*value,height:thickness)
            Circle().fill(filled).frame(width:thumb,height:thumb)
                .offset(x:(width-thumb)*value)
        }.frame(width:width,height:22)
    }

    private var transport: some View {
        let actionInk = isSignal ? accent : fg
        return HStack(spacing:0) {
            Button { mode = mode == 1 ? 0 : 1 } label: {
                Glyph(.shuffle,21,mode == 1 ? accent : muted)
                    .frame(width:40,height:50).contentShape(Rectangle())
            }.accessibilityLabel("Shuffle")
            Spacer()
            Button { step(-1) } label: {
                Glyph(.previous,30,fg).frame(width:46,height:56).contentShape(Rectangle())
            }.accessibilityLabel("Previous")
            Spacer()
            Button { playing.toggle() } label: {
                ZStack {
                    RoundedRectangle(cornerRadius:isSignal ? 18 : 36)
                        .fill(actionInk).frame(width:70,height:70)
                    Glyph(playing ? .pause : .play,30,bg)
                }.contentShape(Rectangle())
            }.accessibilityLabel(playing ? "Pause" : "Play")
            Spacer()
            Button { step(1) } label: {
                Glyph(.next,30,fg).frame(width:46,height:56).contentShape(Rectangle())
            }.accessibilityLabel("Next")
            Spacer()
            Button { mode = mode == 2 ? 0 : 2 } label: {
                Glyph(.loop,21,mode == 2 ? accent : muted)
                    .frame(width:40,height:50).contentShape(Rectangle())
            }.accessibilityLabel("Repeat")
        }.frame(width:inside,height:93)
    }

    private var volume: some View {
        let w = inside - 58
        return HStack(spacing:11) {
            Glyph(.speaker,16,muted)
            trackRail(width:w,value:level,filled:fg.opacity(0.77),thickness:3,thumb:9)
                .frame(width:w,height:40).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged { value in
                    level = max(0, min(1, value.location.x / w))
                })
                .accessibilityLabel("Volume")
            Glyph(.volume,20,muted)
        }.frame(width:inside,height:47)
    }

    private var utilityRow: some View {
        let icons: [Mark] = [.add,.video,.airplay,.queue,.moon,.share]
        return HStack(spacing:0) {
            ForEach(0..<6) { i in
                Glyph(icons[i],20,muted).frame(width:inside/6,height:44)
            }
        }.frame(width:inside,height:57)
    }
}
