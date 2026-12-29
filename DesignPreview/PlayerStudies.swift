//  PlayerStudies.swift
//  Yattee
//
//  Standalone, silent SwiftUI design study. This top strip and all of the
//  temporary state in this target belong only to the comparison.

import SwiftUI

@main
struct PlayerStudies: App {
    var body: some Scene {
        WindowGroup {
            GeometryReader { bounds in
                Study(width: min(bounds.size.width, 520), height: bounds.size.height)
                    .frame(width: bounds.size.width, height: bounds.size.height)
            }
        }
    }
}

struct Study: View {
    let width: CGFloat
    let height: CGFloat
    @State var choosing = true
    @State var style = 0
    @State var expanded = false
    @State var current = 0
    @State var playing = true
    @State var active = true
    @State var saved = [true,true,true,true,false,false]
    @State var fraction: Double = 0.348
    @State var level: Double = 0.64
    @State var mode = 0

    var isPaper: Bool { style == 1 }
    var isSignal: Bool { style == 2 }
    var song: DemoTrack { catalog[current] }
    var bg: Color { ink(isPaper ? 0xF8F5EC : isSignal ? 0x0D0F10 : song.deep) }
    var fg: Color { ink(isPaper ? 0x25231F : 0xFFFBF5) }
    var accent: Color { ink(isPaper ? 0xB64022 : isSignal ? 0xCEFB65 : song.accent) }
    var muted: Color { fg.opacity(isPaper ? 0.70 : 0.67) }
    var edge: CGFloat { width < 360 ? 16 : 21 }
    var inside: CGFloat { width - edge * 2 }
    var pickerHeight: CGFloat { 44 }
    var deckHeight: CGFloat { height - pickerHeight }
    var miniHeight: CGFloat { active ? 76 : 0 }
    var contentHeight: CGFloat { max(90, deckHeight - miniHeight - 62) }
    var barColor: Color {
        if isPaper { return ink(0x262622) }
        if isSignal { return ink(0x222526) }
        return ink(song.accent).opacity(0.15)
    }
    var radius: CGFloat { isPaper ? 2 : isSignal ? 5 : 14 }

    var body: some View {
        if choosing {
            DirectionPicker(width:width,height:height) { selection in
                style = selection
                choosing = false
            }
        } else {
            comparison
        }
    }

    private var comparison: some View {
        ZStack(alignment:.top) {
            bg.ignoresSafeArea()
            directions
            if expanded {
                if deckHeight < 655 {
                    ScrollView(.vertical, showsIndicators:false) { nowPlaying }
                        .frame(width:width,height:deckHeight)
                        .offset(y:pickerHeight)
                } else {
                    nowPlaying.offset(y:pickerHeight)
                        .transition(.move(edge:.bottom).combined(with:.opacity))
                }
            } else {
                home.offset(y:pickerHeight).transition(.opacity)
                if active { mini.offset(y:height - 62 - miniHeight) }
                tabs.offset(y:height - 62)
            }
        }
        .frame(width:width,height:height)
        .foregroundColor(fg)
        .buttonStyle(.plain)
    }

    private var directions: some View {
        ZStack(alignment:.topLeading) {
            ForEach(0..<3) { position in
                let w = width / 3
                Button { style = position } label: {
                    Text(["A   Afterglow", "B   Folio", "C   Signal"][position])
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(style == position ? accent : muted)
                        .frame(width: w, height: pickerHeight)
                        .contentShape(Rectangle())
                }.offset(x:CGFloat(position)*w)
            }
            Rectangle().fill(fg.opacity(0.13)).frame(width:width,height:1).offset(y:pickerHeight-1)
            Rectangle().fill(accent).frame(width:width/3,height:2).offset(x:width*CGFloat(style)/3,y:pickerHeight-2)
        }.frame(width:width,height:pickerHeight)
    }

    func show(_ open: Bool) {
        // The browser viewer lays out both complex trees during interactive
        // transitions. Keep the motion on device where Core Animation runs it.
        #if os(iOS)
        withAnimation(.easeInOut(duration:0.29)) { expanded = open }
        #else
        expanded = open
        #endif
    }

    func select(_ index: Int, open: Bool) {
        if index != current || !active { fraction = 0.0 }
        current = index
        active = true
        playing = true
        if expanded != open { show(open) }
    }

    func step(_ delta: Int) {
        select((current + delta + catalog.count) % catalog.count, open: expanded)
    }

    func heart(_ size: CGFloat, _ color: Color) -> some View {
        Button {
            saved[current].toggle()
        } label: {
            Glyph(saved[current] ? .saved : .heart, size, color)
                .frame(width: 40, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(saved[current] ? "Remove favorite" : "Add favorite")
    }

    // MARK: - Mini player and compact tab bar

    var mini: some View {
        let outer = width - (isSignal ? 26 : 24)
        let small = width < 370
        let imageSide: CGFloat = small ? 40 : 46
        let buttonWidth: CGFloat = small ? 34 : 40
        let infoWidth = outer - buttonWidth * 4 - 16
        let lineColor = isPaper ? ink(0xFF9B71) : accent
        let x = 8 + infoWidth
        return ZStack(alignment:.topLeading) {
            Button { show(true) } label: {
                ZStack(alignment:.topLeading) {
                    Sleeve(track:current, width:imageSide, height:imageSide, radius:isPaper ? 0 : isSignal ? 3 : 10)
                    Text(song.title).font(.system(size:small ? 13 : 15,weight:.semibold))
                        .foregroundColor(.white).lineLimit(1)
                        .offset(x:imageSide+10,y:5)
                    Text(song.artist).font(.system(size:12)).foregroundColor(.white.opacity(0.73))
                        .offset(x:imageSide+10,y:25)
                }
                .frame(width:infoWidth,height:48,alignment:.leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Open Now Playing")
            .offset(x:8,y:7)
            heart(18, saved[current] ? lineColor : .white).offset(x:x,y:9)
            Button { playing.toggle() } label: {
                Glyph(playing ? .pause : .play, 21, .white)
                    .frame(width:buttonWidth, height:44).contentShape(Rectangle())
            }.accessibilityLabel(playing ? "Pause" : "Play").offset(x:x+buttonWidth,y:9)
            Button { step(1) } label: {
                Glyph(.next,20,.white).frame(width:buttonWidth,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Next").offset(x:x+buttonWidth*2,y:9)
            Button { active = false } label: {
                Glyph(.close,16,.white.opacity(0.73)).frame(width:buttonWidth,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Close").offset(x:x+buttonWidth*3,y:9)
            Rectangle().fill(Color.white.opacity(0.15)).frame(width:outer-24,height:2).offset(x:12,y:62)
            Rectangle().fill(lineColor).frame(width:(outer-24)*fraction,height:2).offset(x:12,y:62)
        }
        .frame(width:outer,height:66,alignment:.topLeading)
        .background(barColor)
        .clipShape(RoundedRectangle(cornerRadius:isPaper ? 3 : isSignal ? 9 : 19))
        .frame(width:width,height:miniHeight)
    }

    var tabs: some View {
        let icons: [Mark] = [.waveform,.heart,.playlist,.download,.search]
        let names = ["Home","Favorites","Playlists","Downloads","Search"]
        return ZStack {
            ForEach(0..<5) { n in
                let color = n == 0 ? accent : muted
                ZStack {
                    Glyph(icons[n],21,color).offset(y:-9)
                    Text(names[n]).font(.system(size:width < 355 ? 9 : 10,weight:.medium)).foregroundColor(color).offset(y:12)
                }.offset(x:CGFloat(n-2)*width/5)
            }
        }.frame(width:width,height:62)
    }
}
