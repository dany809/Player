//  Sleeves.swift
//  Yattee
//
//  Original vector sleeves for the design study. Each illustration is drawn
//  in a unit square so the same art can be used at thumbnail and poster size.

import Foundation
import SwiftUI

struct Sleeve: View {
    let track: Int
    let width: CGFloat
    let height: CGFloat
    var radius: CGFloat = 0
    var detail: Bool { width >= 190 }
    var record: DemoTrack { catalog[track] }

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: width * x, y: height * y)
    }

    private func dot(_ x: Double, _ y: Double, _ diameter: Double) -> CGRect {
        let side = min(width, height) * diameter
        return CGRect(x: x * width - side / 2, y: y * height - side / 2, width: side, height: side)
    }

    private func disc(_ x: Double, _ y: Double, _ size: Double, _ color: Int) -> some View {
        Path { p in p.addEllipse(in: dot(x, y, size)) }.fill(ink(color))
    }

    private func polygon(_ points: [Double], _ color: Int) -> some View {
        Path { p in
            p.move(to: point(points[0], points[1]))
            for i in stride(from: 2, to: points.count, by: 2) {
                p.addLine(to: point(points[i], points[i + 1]))
            }
            p.closeSubpath()
        }.fill(ink(color))
    }

    var body: some View {
        ZStack {
            ink(record.paper)
            switch track {
            case 0:
                if width < 80 {
                    disc(0.56,0.41,0.49,record.light)
                    polygon([0,0.33,0.56,0.63,1,0.25,1,1,0,1],0xAD3641)
                    polygon([0,0.39,0.52,0.71,1,0.46,1,1,0,1],0x53243B)
                    polygon([0,0.6,0.52,0.79,1,0.63,1,1,0,1],record.deep)
                } else { dusk }
            case 1:
                if width < 80 {
                    disc(0.5,0.50,0.80,0x59478A)
                    disc(0.5,0.50,0.62,0x9881DB)
                    disc(0.5,0.50,0.4,0x332466)
                    disc(0.5,0.50,0.19,record.light)
                } else { resonance }
            case 2:
                if width < 80 {
                    disc(0.47,0.40,0.75,0xE02337)
                    disc(0.47,0.40,0.49,0xB40C28)
                    disc(0.47,0.40,0.17,0x371823)
                    polygon([0.47,0.76,0.35,1,0.28,1],0x28221C)
                } else { bloom }
            case 3:
                if width < 80 {
                    disc(0.44,0.4,0.49,0xD4FCFF)
                    polygon([0,0.42,0.5,0.59,1,0.38,1,0.64,0,0.64],0x102979)
                    polygon([0.725,0.675,0.722,0.495,0.65,0.675],0xF2EDCA)
                } else { tide }
            case 4:
                if width < 80 {
                    disc(0.638,0.57,0.59,0xFFE5AD)
                    polygon([0,0.75,1,0.75,1,1,0,1],0xF55D22)
                    polygon([0.22,1,0.33,0.31,0.147,1],0x211D2C)
                    polygon([0.03,0.12,0.33,0.28,0.34,0.01,0.37,0.24,0.68,0.06,0.41,0.3,0.63,0.43,0.34,0.35,0,0.56,0.27,0.30],0x211D2C)
                } else { palmera }
            default: orbit
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Afterlight

    // Interpolate rough, overlapping ridgelines from a handful of summits.
    private func ridge(_ peaks: [Double], _ rough: Double, _ color: Int) -> some View {
        let samples = detail ? 116 : 38
        return Path { p in
            p.move(to: point(0, 1))
            for i in 0...samples {
                let x = Double(i) / Double(samples)
                let position = x * Double(peaks.count - 1)
                let j = min(peaks.count - 2, Int(position))
                let y = peaks[j] + (position - Double(j)) * (peaks[j + 1] - peaks[j])
                let phase = 108 * x + peaks[0] * 53
                let offset = sin(phase) + 0.57 * sin(phase * 2.6) + 0.6 * sin(phase * 5.6)
                p.addLine(to: point(x, y + offset * rough))
            }
            p.addLine(to: point(1, 1))
            p.closeSubpath()
        }.fill(ink(color))
    }

    private var dusk: some View {
        ZStack {
            LinearGradient(colors: [ink(0x421F3B), ink(0xC6444C), ink(0xFD7141),
                                    ink(0xFFB755), ink(0xEA523B), ink(0x471F40)],
                           startPoint: .top, endPoint: .bottom)
            disc(0.56, 0.411, 0.62, 0xFF8C44).opacity(0.15)
            disc(0.56, 0.411, 0.542, 0xFFAA4D).opacity(0.19)
            disc(0.56, 0.411, 0.487, record.light)
            Path { p in
                for i in 0..<(detail ? 40 : 9) {
                    let x = Double((i * 281) % 953) / 953
                    let y = Double((i * i * 23 + 71) % 311) / 1024
                    p.addEllipse(in: dot(x, y, Double(1 + (i % 3)) * 0.0014))
                }
            }.fill(ink(0xFFE2B2).opacity(0.76))
            Path { p in
                for i in 0..<8 {
                    let x = Double((i * 91) % 113) / 113 - 0.13
                    let y = 0.28 + Double(i) / 62
                    p.move(to: point(x, y))
                    p.addLine(to: point(x + 0.18, y - 0.006))
                    p.addLine(to: point(x + 0.31, y))
                    p.addLine(to: point(x + 0.09, y + 0.002))
                    p.closeSubpath()
                }
            }.fill(ink(0xFFB16C).opacity(0.45))
            ridge([0.34,0.31,0.38,0.39,0.43,0.5,0.53,0.48,0.52,0.44,0.38,0.36,0.26], 0.005, 0xE46948)
            ridge([0.28,0.39,0.43,0.51,0.55,0.54,0.58,0.55,0.57,0.49,0.47,0.38,0.33], 0.006, 0xB74040)
            ridge([0.37,0.46,0.48,0.57,0.58,0.64,0.65,0.62,0.56,0.54,0.47,0.46,0.4], 0.006, 0x802D40)
            ridge([0.50,0.51,0.56,0.63,0.67,0.66,0.69,0.69,0.63,0.62,0.57,0.52], 0.004, 0x53243B)
            lake
            ridge([0.52,0.59,0.62,0.696,0.73,0.77,0.78,0.75,0.7,0.67,0.596], 0.004, 0x351C30)
            ridge([0.66,0.72,0.76,0.75,0.782,0.771,0.74,0.724,0.724,0.76,0.8,0.75,0.7], 0.004, record.deep)
            traveler
            flock
        }
    }

    private var lake: some View {
        ZStack {
            polygon([0.22,0.69,0.81,0.69,0.74,0.78,0.25,0.78], 0xC55651)
            Path { p in
                for i in 0..<14 {
                    let y = 0.691 + 0.0037 * Double(i)
                    let x = 0.56 + 0.042 * sin(Double(i)*3.4)
                    let dx = 0.025 + 0.021 * sin(Double(i)*1.6)
                    p.move(to: point(x - dx, y))
                    p.addLine(to: point(x + dx, y))
                }
            }.stroke(ink(0xFFCE83),lineWidth: height * 0.0019)
        }
    }

    private var traveler: some View {
        ZStack {
            disc(0.615, 0.625, 0.021, 0x1C1320)
            polygon([0.61,0.63,0.6,0.645,0.591,0.697,0.597,0.7,0.592,0.738,0.6,0.738,
                     0.615,0.694,0.626,0.736,0.635,0.736,0.628,0.695,0.637,0.694,0.631,0.65,0.623,0.634], 0x1C1320)
            Path { p in
                p.move(to: point(0.62, 0.634))
                p.addCurve(to: point(0.492,0.614),control1: point(0.565,0.601),control2: point(0.536,0.646))
                p.addCurve(to: point(0.62,0.643),control1: point(0.524,0.662),control2: point(0.568,0.612))
                p.closeSubpath()
            }.fill(ink(0xFF5535))
        }
    }

    private var flock: some View {
        Path { p in
            for i in 0..<7 {
                let n = Double(i)
                let x = 0.21 + n * 0.041
                let y = 0.319 - n * 0.012 + 0.021 * sin(n * 19.8)
                let s = 0.014 + 0.006 * sin(n)
                p.move(to: point(x - s, y - s * 0.6))
                p.addQuadCurve(to: point(x, y), control: point(x, y - s * 0.5))
                p.addQuadCurve(to: point(x + s, y - s), control: point(x, y - s * 0.66))
                p.addLine(to: point(x, y + s * 0.32))
                p.closeSubpath()
            }
        }.fill(ink(0x391E31))
    }

    // MARK: - Phase Shift

    private var resonance: some View {
        ZStack {
            disc(0.48,0.5,0.8,0x332466)
            Path { p in
                let steps = detail ? 27 : 12
                for i in 0...steps {
                    let t = Double(i) / Double(steps) * 2 * Double.pi
                    for j in 0...32 {
                        let a = Double(j) / 32 * 2 * Double.pi
                        let r = 0.312 + 0.121 * sin(a * 3 - t) + 0.044 * cos(t * 2 + a)
                        let pt = point(0.5 + r * cos(a) + 0.064 * sin(t), 0.5 + r * sin(a) + 0.07 * cos(t))
                        if j == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
            }.stroke(ink(0xC7B8FF), lineWidth: width * (detail ? 0.003 : 0.005))
            disc(0.50,0.50,0.171,0xF2EBFF)
        }
    }

    // MARK: - Soft Bloom

    private var bloom: some View {
        ZStack {
            Path { p in
                p.move(to: point(0.45,0.45))
                p.addCurve(to: point(0.28,1.1),control1: point(0.51,0.67),control2: point(0.17,0.88))
                p.addCurve(to: point(0.45,0.45),control1: point(0.265,0.82),control2: point(0.54,0.66))
                p.move(to: point(0.332,0.81))
                p.addQuadCurve(to: point(0.965,0.615),control:point(0.685,0.855))
                p.addQuadCurve(to: point(0.332,0.81),control:point(0.455,0.935))
                p.move(to: point(0.31,0.855))
                p.addQuadCurve(to: point(-0.08,0.59),control:point(0.1,0.86))
                p.addQuadCurve(to: point(0.31,0.855),control:point(0.235,0.61))
            }.fill(ink(0x28221C))
            petals(0.39, 0xE02337, 0)
            petals(0.31, 0xB40C28, 0.25)
            petals(0.21, 0xEA2634, 0.4)
            disc(0.46,0.39,0.174,0x371823)
            Path { p in
                for i in 0..<(detail ? 35 : 16) {
                    let a = Double(i) * 2.399
                    let r = (detail ? 0.0144 : 0.021) * sqrt(Double(i))
                    p.addEllipse(in: dot(0.46 + r * cos(a),0.39 + r * sin(a),0.009))
                }
            }.fill(ink(0xFF9A62))
        }
    }

    private func petals(_ radius: Double, _ color: Int, _ phase: Double) -> some View {
        Path { p in
            for i in 0..<11 {
                let theta = Double(i) * 0.5712 + phase
                let r = radius * (1.0 + 0.17 * sin(9.2 * theta))
                let base = point(0.46, 0.39)
                let edge1 = theta - 0.37
                let edge2 = theta + 0.43
                p.move(to:base)
                p.addCurve(to:point(0.46+r*cos(theta),0.39+r*sin(theta)),
                           control1:point(0.46+0.33*r*cos(edge1),0.39+0.33*r*sin(edge1)),
                           control2:point(0.46+r*cos(edge1),0.39+r*sin(edge1)))
                p.addCurve(to:base,
                           control1:point(0.46+1.19*r*cos(edge2),0.39+1.19*r*sin(edge2)),
                           control2:point(0.46+0.67*r*cos(edge2),0.39+0.67*r*sin(edge2)))
                p.closeSubpath()
            }
        }.fill(ink(color))
    }

    // MARK: - Blue Hour

    private var tide: some View {
        ZStack {
            LinearGradient(colors:[ink(0x090E51),ink(0x1A51C8),ink(0xAAF0FB)], startPoint:.top, endPoint:.bottom)
            disc(0.44,0.4,0.49,0xD4FCFF)
            ridge([0.51,0.55,0.56,0.54,0.56,0.53,0.51,0.49,0.42,0.375], 0.004, 0x1755B0)
            ridge([0.46,0.51,0.58,0.59,0.61,0.6,0.56,0.55,0.5], 0.004, 0x102979)
            polygon([0,0.62,1,0.62,1,1,0,1],0x103EC7)
            Path { p in
                for i in 0..<36 {
                    let n = Double(i)
                    let x = 0.44 + 0.10 * sin(n*6.8) + n * 0.001 * cos(n*11.1)
                    let y = 0.623 + n * 0.011
                    let r = 0.05 + 0.04 * cos(n*8.4)
                    p.move(to: point(x - r,y))
                    p.addLine(to: point(x + r,y))
                }
            }.stroke(ink(0xA8EAFF),lineWidth:height * 0.005)
            polygon([0.725,0.675,0.722,0.495,0.65,0.675],0xF2EDCA)
            polygon([0.735,0.675,0.735,0.518,0.779,0.675],0xF2EDCA)
            polygon([0.63,0.687,0.792,0.687,0.773,0.705,0.65,0.705],0x131948)
        }
    }

    // MARK: - Palmera and Orbit

    private var palmera: some View {
        ZStack {
            disc(0.638,0.57,0.59,0xFFE5AD)
            polygon([0,0.75,1,0.75,1,1,0,1],0xF55D22)
            Path { p in
                for i in 0..<10 {
                    let y = 0.756 + Double(i) * 0.023
                    p.move(to: point(0, y))
                    p.addLine(to: point(1,y))
                }
            }.stroke(ink(0xFFD854),lineWidth:height * 0.005)
            Path { p in
                p.move(to: point(0.22,1))
                p.addQuadCurve(to: point(0.338,0.31),control:point(0.29,0.6))
                p.addQuadCurve(to: point(0.147,1),control:point(0.245,0.66))
                for i in 0...8 {
                    let a = Double(i) * 0.715
                    let dx = cos(a) * 0.39
                    let dy = sin(a) * 0.357
                    for j in 0...12 {
                        let t = Double(j) / 12
                        let x = 0.33 + t * dx
                        let y = 0.31 + t * dy + 0.205 * t * (t - 1)
                        let l = 0.097 * sin(t * 3.14)
                        p.move(to:point(x,y))
                        p.addQuadCurve(to: point(x + dx * 0.24, y + l + dy * 0.19),
                                       control:point(x + dx * 0.17, y + dy * 0.13))
                        p.addLine(to: point(x - dx * 0.104, y - dy * 0.104))
                        p.closeSubpath()
                    }
                }
            }.fill(ink(0x211D2C))
        }
    }

    private var orbit: some View {
        ZStack {
            Path { p in
                for i in 0..<19 {
                    let n = Double(i)
                    p.addEllipse(in: dot(0.158 + n * 0.038,0.50 + 0.235 * sin(0.344 * n),0.26))
                }
            }.stroke(ink(record.deep), lineWidth:width * 0.014)
            disc(0.27,0.26,0.2,0x171D12)
            disc(0.73,0.745,0.2,0xFD692B)
        }
    }
}
