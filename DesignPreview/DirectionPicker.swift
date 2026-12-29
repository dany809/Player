//  DirectionPicker.swift
//  Yattee
//
//  Preview-only cover page. Start with one lightweight choice before
//  asking the WebAssembly renderer to lay out a full library.

import SwiftUI

struct DirectionPicker: View {
    let width: CGFloat
    let height: CGFloat
    let choose: (Int) -> Void

    var body: some View {
        let panel = width - 40
        let h = min(171, max(96, (height - 242) / 3))
        let top = max(4, (height - 3 * h - 223) * 0.5)
        return ZStack {
            ink(0x121315).ignoresSafeArea()
            ScrollView(.vertical, showsIndicators:false) {
                ZStack(alignment:.topLeading) {
                    Glyph(.waveform,22,ink(0xF5F0E6))
                    Text("PLAYER    /    DESIGN PREVIEW").font(.system(size:11,weight:.bold))
                        .tracking(1.6).foregroundColor(.white.opacity(0.78)).offset(x:34,y:5)
                    Text("Home & Now Playing")
                        .font(.system(size:width < 375 ? 24 : 30,weight:.bold)).foregroundColor(.white)
                        .offset(y:38)
                    ForEach(0..<3) { index in
                        Button { choose(index) } label: {
                            option(index, w:panel,h:h)
                        }.offset(y:104+CGFloat(index)*(h+14))
                    }
                    Text("Tap a cover or the mini player to open Now Playing. Switch designs at the top.")
                        .font(.system(size:14)).foregroundColor(.white.opacity(0.72))
                        .frame(width:panel,alignment:.leading).offset(y:3*h+157)
                }
                .frame(width:panel,height:3*h+223,alignment:.topLeading)
                .padding(.top,top)
            }.frame(width:width,height:height)
        }
        .buttonStyle(.plain)
    }

    private func option(_ index: Int, w: CGFloat, h: CGFloat) -> some View {
        let cover = min(h, w * 0.42)
        let color = ink([0xFFE7D4,0x231E1B,0xD3FF6B][index])
        let track = [0,3,5][index]
        return ZStack(alignment:.leading) {
            ink([0x3E2029,0xF7F2E5,0x24282A][index])
            Sleeve(track:track,width:cover,height:h)
            Text(["A","B","C"][index]).font(.system(size:12,weight:.bold,design:.monospaced))
                .foregroundColor(color.opacity(0.75)).offset(x:cover+17,y:-23)
            Text(["Afterglow","Folio","SIGNAL"][index])
                .font(.system(size:w < 320 ? 19 : 24,weight:index == 2 ? .black : .bold,
                              design:index == 1 ? .serif : .default))
                .foregroundColor(color).offset(x:cover+16,y:8)
            Glyph(.right,16,color).offset(x:w-30,y:8)
        }.frame(width:w,height:h)
        .clipShape(RoundedRectangle(cornerRadius:15))
        .contentShape(Rectangle())
    }
}
