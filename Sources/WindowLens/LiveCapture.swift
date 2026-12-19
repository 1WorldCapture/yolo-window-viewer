import ScreenCaptureKit

// Copy changed frames out of ScreenCaptureKit's small surface pool on the output queue.
struct FrameFilter {
    private var previous: Data?
    private var stride = 0

    mutating func image(_ buffer: CVPixelBuffer, region: CGRect) throws -> CGImage? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            throw LensError(.frameFailed)
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw LensError(.emptyFrame) }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let rect = region.intersection(.unit).scaled(to: CGSize(width: width, height: height))
            .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !rect.isEmpty else { throw LensError(.reselect) }
        if let previous, stride == row, previous.count == row * height {
            let unchanged = previous.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
                guard let old = bytes.baseAddress else { return false }
                for y in Int(rect.minY)..<Int(rect.maxY) {
                    let start = y * row + Int(rect.minX) * 4
                    if memcmp(base + start, old + start, Int(rect.width) * 4) != 0 { return false }
                }
                return true
            }
            if unchanged { return nil }
        }
        let data = Data(bytes: base, count: row * height)
        let info = CGBitmapInfo.byteOrder32Little.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info,
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw LensError(.conversionFailed) }
        previous = data
        stride = row
        return image
    }
}

final class LiveCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private let region: CGRect
    private var filter = FrameFilter()
    private let frames = AsyncThrowingStream<CGImage, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))

    init(region: CGRect) { self.region = region }

    func watch(_ selection: Target, receive: @MainActor (Snapshot) -> Void) async throws {
        let (target, source, config) = try await Snapshot.source(selection)
        try Task.checkCancellation()
        config.minimumFrameInterval = CMTime(value: 1, timescale: 5)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.queueDepth = 3
        let stream = SCStream(filter: source, configuration: config, delegate: self)
        let queue = DispatchQueue(label: "WindowLens.frames", qos: .userInitiated)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        defer { Task { try? await stream.stopCapture() } }
        for try await image in frames.stream {
            try Task.checkCancellation()
            await receive(Snapshot(target: target, image: image))
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        frames.continuation.finish(throwing: error)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let metadata = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = metadata.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let buffer = sample.imageBuffer else { return }
        do {
            if let image = try filter.image(buffer, region: region) { frames.continuation.yield(image) }
        } catch {
            frames.continuation.finish(throwing: error)
        }
    }
}
