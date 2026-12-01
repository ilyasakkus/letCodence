import LetCodenceCore
import SwiftUI

struct WorkspaceView: View {
    @Bindable var viewModel: EditorViewModel
    @State private var selectedFile: String? = "Scratchpad.swift"

    private let workspaceFiles = [
        "Scratchpad.swift",
        "letcodence-core (Rust)",
        "BYOK AI Katmanı",
    ]

    var body: some View {
        NavigationSplitView {
            List(workspaceFiles, id: \.self, selection: $selectedFile) { item in
                Label(
                    item,
                    systemImage: item.hasSuffix(".swift") ? "swift" : "cpu"
                )
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
            .listStyle(.sidebar)
        } detail: {
            VStack(spacing: 0) {
                EditorHeaderBar(viewModel: viewModel)
                Divider()

                NativeCodeEditorView(viewModel: viewModel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                StatusBarView(viewModel: viewModel)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.loadStarterTemplate()
                } label: {
                    Label("Örnek Kod", systemImage: "doc.text")
                }
                .help("Başlangıç Merhaba Dünya kodunu yükle")

                Button {
                    viewModel.clearBuffer()
                } label: {
                    Label("Temizle", systemImage: "trash")
                }
                .help("Metin tamponunu sıfırla")
            }
        }
    }
}

private struct EditorHeaderBar: View {
    var viewModel: EditorViewModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "swift")
                .foregroundStyle(.orange)
            Text("Scratchpad.swift")
                .font(.system(size: 12.5, weight: .semibold))

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(.green)
                    .frame(width: 7, height: 7)
                Text("Rust Rope Satır Sayısı: \(viewModel.lineCount)")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.6), in: Capsule())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

private struct StatusBarView: View {
    var viewModel: EditorViewModel

    var body: some View {
        HStack(spacing: 16) {
            Label(viewModel.engineVersion, systemImage: "gearshape.2.fill")
                .foregroundStyle(.secondary)

            Text(viewModel.statusMessage)
                .foregroundStyle(.secondary)

            Spacer()

            Text("Konum \(viewModel.cursorLine):\(viewModel.cursorColumn)")
            Text("Satır: \(viewModel.lineCount)")
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
            Text("Karakter: \(viewModel.charCount)")
            Text("\(viewModel.byteCount) B")
            Text("UTF-8")
        }
        .font(.system(size: 11.5, design: .monospaced))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

struct AiSettingsView: View {
    @Bindable var viewModel: EditorViewModel

    var body: some View {
        Form {
            Section("BYOK (Bring Your Own Key) Sağlayıcı Ayarları") {
                Picker("Sağlayıcı Türü", selection: $viewModel.selectedProvider) {
                    Text("Yerel Ollama").tag(AiProviderKind.ollama)
                    Text("OpenAI Uyumlu API").tag(AiProviderKind.openAiCompatible)
                }
                .onChange(of: viewModel.selectedProvider) { _, newValue in
                    if newValue == .ollama {
                        viewModel.aiBaseUrl = "http://localhost:11434/v1"
                        viewModel.aiModel = "qwen2.5-coder:7b"
                    } else {
                        viewModel.aiBaseUrl = "https://api.openai.com/v1"
                        viewModel.aiModel = "gpt-4o-mini"
                    }
                }

                TextField("Base URL", text: $viewModel.aiBaseUrl)
                TextField("Model Adı", text: $viewModel.aiModel)
                SecureField("API Anahtarı (Ollama için opsiyonel)", text: $viewModel.aiApiKey)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 240)
        .padding()
    }
}
