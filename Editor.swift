import AVFoundation
import CoreImage.CIFilterBuiltins
import Photos

struct Style: Codable {
    var zoom = 1.35, shake = 14.0, saturation = 1.35
    var bw = true, slow = true, flash = true, blur = true, spin = true
}

enum Editor {
    static func build(url: URL, music: URL?, markers: [Double], style: Style) async throws -> (AVMutableComposition, AVVideoComposition) {
        let asset = AVURLAsset(url: url)
        let dur = try await asset.load(.duration)
        let comp = AVMutableComposition()
        try await comp.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: asset, at: .zero)
        // Cámara lenta: de atrás hacia adelante para no mover los marcadores anteriores
        var clean: [Double] = []
        for m in markers.sorted() where m >= 0.3 && m - (clean.last ?? -1) > 0.35 { clean.append(m) }
        if style.slow {
            for m in clean.reversed() {
                comp.scaleTimeRange(CMTimeRange(start: time(m - 0.3), duration: time(0.3)), toDuration: time(0.6))
            }
        }
        let hits = clean.enumerated().map { style.slow ? $1 + 0.3 * Double($0 + 1) : $1 }
        if let music, let track = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let song = AVURLAsset(url: music)
            if let src = try await song.loadTracks(withMediaType: .audio).first {
                let length = min(try await song.load(.duration), comp.duration)
                try track.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: src, at: .zero)
            }
        }
        let video = AVMutableVideoComposition(asset: comp) { req in
            let t = req.compositionTime.seconds
            let rect = req.sourceImage.extent
            var img = req.sourceImage.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: style.saturation, kCIInputContrastKey: 1.08])
            if style.bw, hits.contains(where: { t >= $0 - 0.6 && t < $0 }) {
                img = img.applyingFilter("CIColorCube", parameters: ["inputCubeDimension": 32, "inputCubeData": cube])
                    .applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: 1.5, kCIInputRadiusKey: 2])
            }
            if style.spin, let h = hits.first(where: { t >= $0 - 0.15 && t < $0 }) {
                let p = 1 - (h - t) / 0.15
                let turn = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                    .rotated(by: p * 0.5).scaledBy(x: 1 + 0.6 * p, y: 1 + 0.6 * p).translatedBy(x: -rect.midX, y: -rect.midY)
                img = img.clampedToExtent().transformed(by: turn)
                    .applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: 20 * p])
            }
            if let h = hits.first(where: { t >= $0 && t < $0 + 0.4 }) {
                let p = 1 - (t - h) / 0.4   // 1 = golpe, 0 = normal
                let s = 1 + (style.zoom - 1) * p
                let dx = sin(t * 90) * style.shake * p, dy = cos(t * 70) * style.shake * p
                let move = CGAffineTransform(translationX: rect.midX + dx, y: rect.midY + dy)
                    .scaledBy(x: s, y: s).translatedBy(x: -rect.midX, y: -rect.midY)
                img = img.clampedToExtent().transformed(by: move)
                if style.blur { img = img.applyingFilter("CIZoomBlur", parameters: [kCIInputCenterKey: CIVector(x: rect.midX, y: rect.midY), "inputAmount": 12 * p]) }
                if style.flash && t - h < 0.1 { img = img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 1.2]) }
            }
            req.finish(with: img.cropped(to: rect), context: nil)
        }
        return (comp, video)
    }

    static func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    // Todo en gris excepto rosa/morado
    static let cube: Data = {
        var d: [Float] = []
        for b in 0..<32 { for g in 0..<32 { for r in 0..<32 {
            let c = [Float(r) / 31, Float(g) / 31, Float(b) / 31]
            let keep = c[0] > 0.5 && c[2] > 0.4 && c[1] < min(c[0], c[2]) * 0.7
            let gray = (0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]) * 0.75
            d += keep ? c + [1] : [gray, gray, gray, 1]
        } } }
        return d.withUnsafeBufferPointer { Data(buffer: $0) }
    }()

    static func export(_ comp: AVAsset, _ video: AVVideoComposition) async throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mp4")
        guard let s = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { throw URLError(.cannotCreateFile) }
        s.videoComposition = video; s.outputURL = out; s.outputFileType = .mp4
        await s.export()
        if let e = s.error { throw e }
        try await PHPhotoLibrary.shared().performChanges { _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: out) }
    }
}
