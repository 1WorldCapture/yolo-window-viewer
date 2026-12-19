import Foundation

struct Detection: Decodable {
    let x, y, w, h, score: CGFloat
    let label: String
    var caption: String?
    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    func title(iconName: String?) -> String {
        caption.flatMap { $0.isEmpty ? nil : $0 } ?? iconName ?? label
    }
    var percent: String { "\(Int((score * 100).rounded()))%" }
}

struct Request: Encodable {
    let model: String
    let threshold: Double
    let caption: Bool
    let limit: Int
    let length: Int
    let paced: Bool
}

struct Response: Decodable {
    let items: [Detection]?
    let captions: [String]?
    let offset, ms: Int?
    let error, code, device: String?
    let done, ready: Bool?
}

// Requests are serialized. A cancelled session is discarded, never reused.
final class Backend {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let queue = DispatchQueue(label: "WindowLens.inference", qos: .userInitiated)

    init(root: URL) throws {
        let python = root.appendingPathComponent(".venv/bin/python")
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            throw LensError(.missingRuntime)
        }
        process.executableURL = python
        process.arguments = ["-B", "-m", "engine.worker"]
        process.currentDirectoryURL = root
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        try process.run()
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }

    deinit { stop() }

    func run(snapshot: Snapshot, region: CGRect, model: String, threshold: Double,
             caption: Bool, limit: Int, paced: Bool = false) -> AsyncThrowingStream<Response, Error> {
        AsyncThrowingStream { stream in
            queue.async { [self] in
                do {
                    let bytes = try snapshot.png(region: region)
                    let request = Request(model: model, threshold: threshold, caption: caption,
                                          limit: limit, length: bytes.count, paced: paced)
                    var header = try JSONEncoder().encode(request)
                    header.append(10)
                    let file = input.fileHandleForWriting
                    try file.write(contentsOf: header)
                    try file.write(contentsOf: bytes)
                    try readResponses(stream)
                    stream.finish()
                } catch {
                    stream.finish(throwing: error)
                }
            }
        }
    }

    // The worker only asks for this byte when it is ready to read it.
    func continueCaptions(_ proceed: Bool) throws {
        try input.fileHandleForWriting.write(contentsOf: Data([proceed ? 1 : 0]))
    }

    private func readResponses(_ stream: AsyncThrowingStream<Response, Error>.Continuation) throws {
        var buffer = Data()
        // A fixed-length Foundation read can wait for the next request on a live pipe.
        while true {
            let chunk = output.fileHandleForReading.availableData
            guard !chunk.isEmpty else { break }
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 10) {
                let response = try JSONDecoder().decode(Response.self, from: buffer[..<end])
                buffer.removeSubrange(...end)
                if let error = response.error {
                    switch response.code {
                    case "missing_weights": throw LensError(.missingWeights)
                    case "unsupported_model": throw LensError(.unsupportedModel)
                    default: throw LensError(error)
                    }
                }
                stream.yield(response)
                if response.done == true { return }
            }
        }
        throw LensError(.workerStopped)
    }
}
