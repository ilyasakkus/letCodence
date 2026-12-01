import LetCodenceCore
import SwiftUI

struct WorkspaceView: View {
    @Bindable var viewModel: EditorViewModel
    @State private var selectedItem: String? = "Scratchpad.swift"

    private let explorerFiles: [(name: String, icon: String)] = [
        ("Scratchpad.swift", "swift"),
        ("lib.rs", "gearshape.2"),
        ("ai.rs", "sparkles"),
        ("Package.swift", "shippingbox"),
    ]

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedItem) {
                Section("EXPLORER") {
                    ForEach(explorerFiles, id: \.name) { file in
                        Label(file.name, systemImage: file.icon)
                            .tag(file.name)
                    }
                }

                Section("CORE TELEMETRY") {
                    LabeledContent("Buffer", value: "ropey::Rope")
                    LabeledContent("Bridge", value: "UniFFI 0.28")
                    LabeledContent("Lines", value: "\(viewModel.lineCount)")
                    LabeledContent("UTF-8", value: "\(viewModel.byteCount) B")
                }
                .font(.system(size: 11.5))
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 235, max: 290)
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
            .toolbarBackground(.visible, for: .windowToolbar)
        }
        .navigationTitle("Scratchpad.swift")
        .toolbar {
            ToolbarItem(placement: .status) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(.green)
                        .frame(width: 7, height: 7)
                    Text("Rust Rope • \(viewModel.lineCount) lines")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.loadStarterTemplate()
                } label: {
                    Label("Starter Sample", systemImage: "doc.text")
                }
                .help("Reset buffer to starter Swift sample")

                Button {
                    viewModel.clearBuffer()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .help("Clear editor text buffer")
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
            Text("• macOS Native")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(.green)
                    .frame(width: 7, height: 7)
                Text("Rust Rope Lines: \(viewModel.lineCount)")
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
            Label(viewModel.engineVersion, systemImage: "cpu")
                .foregroundStyle(.secondary)

            Text(viewModel.statusMessage)
                .foregroundStyle(.secondary)

            Spacer()

            Text("Ln \(viewModel.cursorLine), Col \(viewModel.cursorColumn)")
            Text("Lines: \(viewModel.lineCount)")
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
            Text("Chars: \(viewModel.charCount)")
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
            Section("BYOK (Bring Your Own Key) AI Provider") {
                Picker("Provider", selection: $viewModel.selectedProvider) {
                    Text("Local Ollama").tag(AiProviderKind.ollama)
                    Text("OpenAI-Compatible API").tag(AiProviderKind.openAiCompatible)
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
                TextField("Model Name", text: $viewModel.aiModel)
                SecureField("API Key (optional for Ollama)", text: $viewModel.aiApiKey)
            }

            Section {
                Label(
                    "Keys remain strictly on your Mac — routed directly via Rust reqwest + tokio.",
                    systemImage: "lock.shield"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 260)
        .padding()
    }
}
