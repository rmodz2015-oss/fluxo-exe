import AVFoundation
import Vision
import UIKit

enum Auto {
    // Kills: lee los avisos en pantalla cada 0.5 s
    static func kills(url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        let dur = try await asset.load(.duration).seconds
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
        let words = ["KILL", "ABATE", "BAJA", "ELIMINA", "SHUT DOWN", "WIPEOUT", "HEADSHOT"]
        var found: [Double] = [], last = -10.0
        for t in stride(from: 0.0, to: dur, by: 0.5) {
            let img = try await gen.image(at: Editor.time(t)).image
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            try VNImageRequestHandler(cgImage: img).perform([req])
            let text = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").uppercased()
            if words.contains(where: text.contains) {
                if t - last > 1.5 { found.append(max(0.3, t)) }   // aviso nuevo
                last = t
            }
        }
        return found
    }

    // Beats: subidas fuertes de energía en la música
    static func beats(url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: 22050, AVNumberOfChannelsKey: 1])
        reader.add(out); reader.startReading()
        var energy: [Float] = [], sum: Float = 0, n = 0
        while let buf = out.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buf) {
            var bytes = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count * 2, destination: &bytes)
            for s in bytes {
                let v = Float(s) / 32768; sum += v * v; n += 1
                if n == 1024 { energy.append(sum / 1024); sum = 0; n = 0 }
            }
        }
        var beats: [Double] = []
        for i in energy.indices where i > 20 {
            let avg = energy[(i - 20)..<i].reduce(0, +) / 20
            let t = Double(i) * 1024 / 22050
            if energy[i] > avg * 1.5 && t - (beats.last ?? -1) > 0.3 { beats.append(t) }
        }
        return beats
    }

    // Ajusta cada marca (máx. 0.25 s) para que el golpe caiga en un beat
    static func snap(_ markers: [Double], to beats: [Double], slow: Bool) -> [Double] {
        markers.sorted().enumerated().map { i, m in
            let off = slow ? 0.3 * Double(i + 1) : 0
            guard let b = beats.min(by: { abs($0 - m - off) < abs($1 - m - off) }), abs(b - m - off) < 0.25 else { return m }
            return b - off
        }
    }

    // Estilo de referencia: 16 cuadros analizados por Claude
    static func style(from url: URL, current: Style, key: String) async throws -> Style {
        let asset = AVURLAsset(url: url)
        let dur = try await asset.load(.duration).seconds
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 384, height: 384)
        var content: [[String: Any]] = []
        for i in 0..<16 {
            let img = try await gen.image(at: Editor.time(dur * (Double(i) + 0.5) / 16)).image
            guard let jpg = UIImage(cgImage: img).jpegData(compressionQuality: 0.6) else { continue }
            content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpg.base64EncodedString()]])
        }
        let now = String(data: try JSONEncoder().encode(current), encoding: .utf8)!
        content.append(["type": "text", "text": "Son cuadros de un edit de Free Fire. Imita su estilo. Responde SOLO con este JSON con valores ajustados (zoom 1-2, shake 0-40, saturation 0.8-2): \(now)"])
        let raw = try await claude(key: key, system: "Eres editor de video.", content: content)
        guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}") else { throw URLError(.cannotParseResponse) }
        return try JSONDecoder().decode(Style.self, from: Data(raw[a...b].utf8))
    }

    struct Response: Codable { struct Block: Codable { let type: String; let text: String? }; let content: [Block] }

    static func claude(key: String, system: String, content: Any) async throws -> String {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["model": "claude-sonnet-5-6", "max_tokens": 2000,
            "system": system, "messages": [["role": "user", "content": content]]])
        let (data, http) = try await URLSession.shared.data(for: req)
        guard (http as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.userAuthenticationRequired) }
        return try JSONDecoder().decode(Response.self, from: data).content.compactMap(\.text).joined()
    }
}
