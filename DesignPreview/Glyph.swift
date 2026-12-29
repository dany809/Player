//  Glyph.swift
//  Yattee
//
//  Small optical-size drawings keep the transport legible in the SwiftUI
//  preview runtime, including symbols absent from its system font.

import Foundation
import SwiftUI

enum Mark: Equatable {
    case play, pause, next, previous, down, right, heart, saved, close
    case waveform, playlist, download, search, settings, volume, speaker
    case shuffle, loop, add, video, airplay, queue, moon, share, equalizer
}

struct Glyph: View {
    let mark: Mark
    let side: CGFloat
    let color: Color

    init(_ mark: Mark, _ side: CGFloat, _ color: Color) {
        self.mark = mark
        self.side = side
        self.color = color
    }

    private func pt(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: side * x / 24, y: side * y / 24)
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
        let s = side / 24
        return CGRect(x:(x - r)*s, y:(y - r)*s, width:2*r*s, height:2*r*s)
    }

    private func shape(_ p: inout Path, _ xy: [Double]) {
        p.move(to: pt(xy[0],xy[1]))
        for index in stride(from: 2, to: xy.count, by: 2) {
            p.addLine(to: pt(xy[index],xy[index + 1]))
        }
    }

    private var symbol: Path {
        Path { p in
            switch mark {
            case .play:
                p.move(to: pt(5,4))
                p.addQuadCurve(to: pt(8,2.6), control: pt(5,1))
                p.addLine(to: pt(21,10.6))
                p.addQuadCurve(to: pt(21,13.4), control: pt(23,12))
                p.addLine(to: pt(8,21.4))
                p.addQuadCurve(to: pt(5,20), control: pt(5,23))
                p.closeSubpath()
            case .pause:
                for x in [4.4,14.2] {
                    let s = side/24
                    p.addRoundedRect(in:CGRect(x:x*s,y:2.3*s,width:5.4*s,height:19.4*s),cornerSize:CGSize(width:s*1.35,height:s*1.35))
                }
            case .next, .previous:
                let a = mark == .next ? 4.0 : 20.0
                let b = 24 - a
                shape(&p,[a,3,b,12,a,21])
                let edge = mark == .next ? 17.6 : 3.6
                shape(&p,[edge,3,edge+2.8,3,edge+2.8,21,edge,21])
            case .down: shape(&p,[4,8.5,12,16,20,8.5])
            case .right: shape(&p,[9,5,16,12,9,19])
            case .close:
                shape(&p,[5,5,19,19])
                shape(&p,[19,5,5,19])
            case .saved, .heart:
                p.move(to:pt(12,21))
                p.addCurve(to:pt(2,9),control1:pt(8,18),control2:pt(2,13.6))
                p.addCurve(to:pt(12,5.5),control1:pt(2,3),control2:pt(8,1))
                p.addCurve(to:pt(22,9),control1:pt(16,1),control2:pt(22,3))
                p.addCurve(to:pt(12,21),control1:pt(22,13.6),control2:pt(16,18))
            case .waveform, .equalizer:
                for i in 0..<5 {
                    let h = [3.0,7,10,5,2][i]
                    let x = 2 + 5 * Double(i)
                    shape(&p,[x,12-h,x,12+h])
                }
            case .playlist:
                shape(&p,[2,5,16,5])
                shape(&p,[2,10,13,10])
                shape(&p,[2,15,10,15])
                p.addEllipse(in:circle(15.5,18,2.7))
                shape(&p,[18,18,18,9,22,8])
            case .download:
                p.addEllipse(in:circle(12,12,10))
                shape(&p,[12,6.8,12,17])
                shape(&p,[8,13,12,17,16,13])
            case .search:
                p.addEllipse(in:circle(10.5,10.5,7.6))
                shape(&p,[16,16,21.5,21.5])
            case .settings:
                for i in 0...32 {
                    let r = [10.5,10.5,8.25,8.25][i%4]
                    let angle = Double(i) * Double.pi / 16 - 0.098
                    let pos = pt(12+r*cos(angle),12+r*sin(angle))
                    if i == 0 { p.move(to:pos) } else { p.addLine(to:pos) }
                }
                p.addEllipse(in:circle(12,12,3.6))
            case .volume, .speaker:
                shape(&p,[2,9,6,9,11,4.5,11,19.5,6,15,2,15,2,9])
                if mark == .volume {
                    p.move(to:pt(15,8))
                    p.addQuadCurve(to:pt(15,16),control:pt(19,12))
                    p.move(to:pt(18,5))
                    p.addQuadCurve(to:pt(18,19),control:pt(25,12))
                }
            case .shuffle:
                shape(&p,[2,5,5,5,8.6,9.3])
                shape(&p,[2,19,6,19,17,5,22,5])
                shape(&p,[19,2,22,5,19,8])
                shape(&p,[14.8,15.4,17.8,19,22,19])
                shape(&p,[19,16,22,19,19,22])
            case .loop:
                p.move(to:pt(3,13))
                p.addQuadCurve(to:pt(8,5),control:pt(2,5))
                p.addLine(to:pt(19,5))
                shape(&p,[16,2,19,5,16,8])
                p.move(to:pt(21,11))
                p.addQuadCurve(to:pt(16,19),control:pt(22,19))
                p.addLine(to:pt(5,19))
                shape(&p,[8,16,5,19,8,22])
            case .add:
                shape(&p,[12,3,12,21])
                shape(&p,[3,12,21,12])
            case .video:
                shape(&p,[2,5,15,5,15,19,2,19,2,5])
                shape(&p,[15,10,22,6,22,18,15,14])
            case .airplay:
                shape(&p,[5,17,2,17,2,4,22,4,22,17,19,17])
                shape(&p,[5.7,21,12,13.6,18.3,21,5.7,21])
            case .queue:
                for i in 0..<3 {
                    let y = 5 + Double(i)*7
                    shape(&p,[2,y,3,y])
                    shape(&p,[8,y,22,y])
                }
            case .moon:
                p.move(to:pt(10,2))
                p.addCurve(to:pt(22,15.5),control1:pt(7,11),control2:pt(15,18))
                p.addCurve(to:pt(10,2),control1:pt(15,29),control2:pt(-6,18))
            case .share:
                shape(&p,[7,9,4,9,4,22,20,22,20,9,17,9])
                shape(&p,[12,15,12,1.5])
                shape(&p,[7.7,5.8,12,1.5,16.3,5.8])
            }
        }
    }

    var body: some View {
        ZStack {
            switch mark {
            case .saved, .next, .previous, .pause, .play:
                symbol.fill(color)
            default:
                let line = mark == .equalizer || mark == .waveform || mark == .right ? 2.6 : 1.9
                symbol.stroke(color, style:StrokeStyle(lineWidth:side*line/24,lineCap:.round,lineJoin:.round))
            }
        }.frame(width:side,height:side)
    }
}
