import SwiftUI
import AVKit
import PhotosUI

struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { r in
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
            try FileManager.default.copyItem(at: r.file, to: u)
            return Movie(url: u)
        }
    }
}

struct ContentView: View {
    @State private var pick: PhotosPickerItem?
    @State private var url: URL?
    @State private var music: URL?
    @State private var markers: [Double] = []
    @State private var style = Style()
    @State private var player = AVPlayer()
    @State private var status = ""
    @State private var busy = false
    @State private var showMusic = false
    @State private var showChat = false
    @State private var refPick: PhotosPickerItem?
    @AppStorage("apiKey") private var key = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VideoPlayer(player: player).frame(height: 340).clipShape(RoundedRectangle(cornerRadius: 16))
                    PhotosPicker("Importar clip", selection: $pick, matching: .videos).buttonStyle(.borderedProminent)
                    Button(music == nil ? "Añadir música" : "Cambiar música") { showMusic = true }
                    if url != nil {
                        HStack {
                            Button("Ver original") { if let url { play(AVPlayerItem(url: url)) } }
                            Button("🎯 Marcar kill") { markers.append(player.currentTime().seconds); markers.sort() }
                                .buttonStyle(.borderedProminent)
                        }
                        Button("Detectar kills") {
                            job { if let url { markers = try await Auto.kills(url: url); status = "\(markers.count) kills. Revisa las marcas." } }
                        }.disabled(busy)
                        Button("Ajustar marcas al beat") {
                            job { if let music { markers = Auto.snap(markers, to: try await Auto.beats(url: music), slow: style.slow); status = "Marcas ajustadas" } }
                        }.disabled(busy || music == nil)
                        PhotosPicker("Copiar estilo de referencia", selection: $refPick, matching: .videos).disabled(key.isEmpty || busy)
                        if key.isEmpty { Text("Pon tu API key en Chat IA para copiar estilos").font(.caption) }
                        Toggle("Transición con giro", isOn: $style.spin)
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(markers.indices, id: \.self) { i in
                                    Button(String(format: "%.1fs ✕", markers[i])) { markers.remove(at: i) }.buttonStyle(.bordered)
                                }
                            }
                        }
                        Text("Marca sobre el video original").font(.caption).foregroundStyle(.secondary)
                        LabeledContent("Zoom") { Slider(value: $style.zoom, in: 1...2) }
                        LabeledContent("Shake") { Slider(value: $style.shake, in: 0...40) }
                        LabeledContent("Color") { Slider(value: $style.saturation, in: 0.8...2) }
                        Toggle("Blanco y negro antes de la kill", isOn: $style.bw)
                        Toggle("Cámara lenta", isOn: $style.slow)
                        Toggle("Flash", isOn: $style.flash)
                        Toggle("Desenfoque", isOn: $style.blur)
                        HStack {
                            Button("Vista previa") { run(save: false) }
                            Button("Exportar") { run(save: true) }.buttonStyle(.borderedProminent)
                        }.disabled(busy)
                    }
                    if busy { ProgressView() }
                    Text(status).font(.footnote)
                }.padding()
            }
            .navigationTitle("ReCut")
            .toolbar { Button("Chat IA") { showChat = true } }
            .tint(.pink)
            .sheet(isPresented: $showChat) { ChatView(style: $style, markers: $markers) }
            .fileImporter(isPresented: $showMusic, allowedContentTypes: [.audio]) { result in
                guard let src = try? result.get(), src.startAccessingSecurityScopedResource() else { return }
                defer { src.stopAccessingSecurityScopedResource() }
                let dst = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).\(src.pathExtension)")
                if (try? FileManager.default.copyItem(at: src, to: dst)) != nil { music = dst }
            }
            .onChange(of: refPick) { _, item in
                job {
                    guard let ref = try await item?.loadTransferable(type: Movie.self) else { return }
                    style = try await Auto.style(from: ref.url, current: style, key: key); status = "Estilo copiado"
                }
            }
            .onChange(of: pick) { _, item in
                Task {
                    busy = true; defer { busy = false }
                    if let m = try? await item?.loadTransferable(type: Movie.self) {
                        url = m.url; markers = []; play(AVPlayerItem(url: m.url))
                    } else { status = "No pude abrir ese video" }
                }
            }
        }
    }

    func job(_ work: @escaping @MainActor () async throws -> Void) {
        busy = true; status = "Trabajando…"
        Task { @MainActor in
            defer { busy = false }
            do { try await work(); if status == "Trabajando…" { status = "" } } catch { status = error.localizedDescription }
        }
    }

    func play(_ item: AVPlayerItem) { player.replaceCurrentItem(with: item); player.play() }

    func run(save: Bool) {
        guard let url else { return }
        busy = true; status = ""
        Task {
            defer { busy = false }
            do {
                let (comp, video) = try await Editor.build(url: url, music: music, markers: markers, style: style)
                if save { try await Editor.export(comp, video); status = "Guardado en Fotos ✅" }
                else { let item = AVPlayerItem(asset: comp); item.videoComposition = video; play(item) }
            } catch { status = error.localizedDescription }
        }
    }
}
