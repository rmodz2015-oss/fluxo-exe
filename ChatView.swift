import SwiftUI

struct ChatView: View {
    @Binding var style: Style
    @Binding var markers: [Double]
    @AppStorage("apiKey") private var key = ""   // solo para uso personal
    @State private var text = ""
    @State private var log: [String] = ["IA: Dime cómo quieres el edit, ej. “más agresivo y sin blanco y negro”."]
    @State private var busy = false

    var body: some View {
        VStack {
            SecureField("Tu API key de Anthropic", text: $key).textFieldStyle(.roundedBorder)
            ScrollView { ForEach(log.indices, id: \.self) { Text(log[$0]).frame(maxWidth: .infinity, alignment: .leading).padding(4) } }
            HStack {
                TextField("Escribe…", text: $text).textFieldStyle(.roundedBorder)
                Button("Enviar") { Task { await send() } }.disabled(busy || text.isEmpty || key.isEmpty)
            }
        }.padding()
    }

    struct Answer: Codable { let reply: String; let style: Style; let markers: [Double] }

    func send() async {
        let msg = text; text = ""; log.append("Tú: " + msg); busy = true; defer { busy = false }
        do {
            let current = String(data: try JSONEncoder().encode(style), encoding: .utf8)!
            let system = """
            Eres el asistente de ReCut, editor de highlights de Free Fire. No ves el video. \
            Estilo actual: \(current). Marcadores en segundos: \(markers). \
            Límites: zoom 1-2, shake 0-40, saturation 0.8-2. \
            Responde SOLO JSON: {"reply": "texto corto en español", "style": {todos los campos}, "markers": [..]}
            """
            let raw = try await Auto.claude(key: key, system: system, content: msg)
            guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}") else { log.append("IA: " + raw); return }
            let ans = try JSONDecoder().decode(Answer.self, from: Data(raw[a...b].utf8))
            style = ans.style; markers = ans.markers.sorted(); log.append("IA: " + ans.reply)
        } catch { log.append("Error: " + error.localizedDescription) }
    }
}
