import AVFoundation
import CoreGraphics
import CoreText

/// Films a circle that goes round, with the seconds in the middle, so that a picture shows
/// whether video plays and where it is. Usage: make-clip OUT [WIDTH HEIGHT SECONDS HUE]
@main
struct MakeClip {
    static func main() async throws {
        let wanted = CommandLine.arguments.dropFirst(2).compactMap { Double($0) }
        let width = wanted.count > 0 ? Int(wanted[0]) : 1280, height = wanted.count > 1 ? Int(wanted[1]) : 720
        let rate = 10, seconds = wanted.count > 2 ? Int(wanted[2]) : 180, hue = wanted.count > 3 ? wanted[3] : 0.48
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let middle = CGPoint(x: Double(width) / 2, y: Double(height) / 2), reach = Double(min(width, height))
        for frame in 0..<(rate * seconds) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }
            var made: CVPixelBuffer?
            guard let pool = frames.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let buffer = made else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )!
            context.setFillColor(color(hue, 0.8, 0.32))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // The edges, to see whether something is cut off
            context.setStrokeColor(color(hue, 0.4, 0.8))
            context.setLineWidth(12)
            context.stroke(CGRect(x: 6, y: 6, width: width - 12, height: height - 12))
            let angle = Double(frame) / Double(rate) * 1.5
            context.setFillColor(CGColor(red: 1, green: 0.72, blue: 0.30, alpha: 1))
            context.fillEllipse(in: CGRect(x: middle.x + cos(angle) * reach * 0.3 - reach * 0.12, y: middle.y + sin(angle) * reach * 0.3 - reach * 0.12, width: reach * 0.24, height: reach * 0.24))
            let text = NSAttributedString(string: String(format: "%.1f", Double(frame) / Double(rate)), attributes: [
                kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Menlo-Bold" as CFString, reach * 0.16, nil),
                kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            ])
            let line = CTLineCreateWithAttributedString(text)
            context.textPosition = CGPoint(x: middle.x - CTLineGetTypographicBounds(line, nil, nil, nil) / 2, y: middle.y - reach * 0.05)
            CTLineDraw(line, context)
            CVPixelBufferUnlockBaseAddress(buffer, [])
            frames.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(rate)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    static func color(_ hue: Double, _ saturation: Double, _ value: Double) -> CGColor {
        func part(_ n: Double) -> Double {
            let k = (n + hue * 6).truncatingRemainder(dividingBy: 6)
            return value - value * saturation * max(0, min(k, 4 - k, 1))
        }
        return CGColor(red: part(5), green: part(3), blue: part(1), alpha: 1)
    }
}
