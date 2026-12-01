import LetCodenceCore
import SwiftUI

// MARK: - Go to File / Search Everywhere Modal (⌘⇧O)

struct GoToFileOverlay: View {
    @Bindable var state: IdeState
    @FocusState private var isSearchFocused: Bool
    @State private var selectedIndex: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(IdeTheme.accentBlue)

                TextField("Type a file name to navigate (nucleo fuzzy search)…", text: $state.goToFileQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .foregroundStyle(IdeTheme.textPrimary)
                    .focused($isSearchFocused)
                    .onChange(of: state.goToFileQuery) { _, _ in
                        selectedIndex = 0
                        state.updateFuzzyResults()
                    }
                    .onSubmit {
                        openSelectedMatch()
                    }

                Text("ESC")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(IdeTheme.textMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(IdeTheme.windowBg, in: RoundedRectangle(cornerRadius: 4))
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(IdeTheme.panelBg)

            Rectangle().fill(IdeTheme.border).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(state.fuzzyMatches.enumerated()), id: \.offset) { idx, item in
                        let isSelected = (idx == selectedIndex)
                        let iconMeta = IdeTheme.fileIcon(languageId: item.languageId, isDir: false)

                        HStack(spacing: 8) {
                            Image(systemName: iconMeta.symbol)
                                .font(.system(size: 12.5))
                                .foregroundStyle(iconMeta.color)
                                .frame(width: 16)

                            Text(item.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdeTheme.textPrimary)

                            Text(item.relativePath)
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdeTheme.textMuted)
                                .lineLimit(1)

                            Spacer()

                            if item.score > 0 {
                                Text("\(item.score)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(IdeTheme.textMuted)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(
                            isSelected ? IdeTheme.selectionBg : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            state.openFile(at: item.path)
                            state.isGoToFilePresented = false
                        }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 320)
            .background(IdeTheme.windowBg)
        }
        .frame(width: 580)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(IdeTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
        .onAppear { isSearchFocused = true }
        .onKeyPress(.downArrow) {
            if !state.fuzzyMatches.isEmpty {
                selectedIndex = min(selectedIndex + 1, state.fuzzyMatches.count - 1)
            }
            return .handled
        }
        .onKeyPress(.upArrow) {
            selectedIndex = max(selectedIndex - 1, 0)
            return .handled
        }
        .onKeyPress(.escape) {
            state.isGoToFilePresented = false
            return .handled
        }
    }

    private func openSelectedMatch() {
        guard state.fuzzyMatches.indices.contains(selectedIndex) else { return }
        let chosen = state.fuzzyMatches[selectedIndex]
        state.openFile(at: chosen.path)
        state.isGoToFilePresented = false
    }
}

// MARK: - Find in Files Modal (⌘⇧F)

struct FindInFilesOverlay: View {
    @Bindable var state: IdeState
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "text.magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(IdeTheme.accentBlue)

                TextField("Find in workspace files…", text: $state.findQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .foregroundStyle(IdeTheme.textPrimary)
                    .focused($isFocused)
                    .onChange(of: state.findQuery) { _, _ in
                        state.performWorkspaceSearch()
                    }
                    .onSubmit {
                        state.performWorkspaceSearch()
                    }

                Toggle("Cc", isOn: $state.findCaseSensitive)
                    .toggleStyle(.button)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .onChange(of: state.findCaseSensitive) { _, _ in
                        state.performWorkspaceSearch()
                    }

                Toggle(".*", isOn: $state.findUseRegex)
                    .toggleStyle(.button)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .onChange(of: state.findUseRegex) { _, _ in
                        state.performWorkspaceSearch()
                    }

                Button("Pin to Panel") {
                    state.activeBottomTool = .findResults
                    state.isFindInFilesPresented = false
                }
                .font(.system(size: 11.5))
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(IdeTheme.panelBg)

            Rectangle().fill(IdeTheme.border).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(state.searchMatches.enumerated()), id: \.offset) { _, hit in
                        HStack(spacing: 10) {
                            Text("\(hit.relativePath):\(hit.lineNumber)")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IdeTheme.accentBlue)
                                .frame(width: 210, alignment: .leading)
                                .lineLimit(1)

                            Text(hit.linePreview)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(IdeTheme.textPrimary)
                                .lineLimit(1)

                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            state.openFile(at: hit.path, jumpToLine: hit.lineNumber)
                            state.isFindInFilesPresented = false
                        }
                    }
                }
                .padding(6)
            }
            .frame(height: 330)
            .background(IdeTheme.windowBg)
        }
        .frame(width: 660)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(IdeTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
        .onAppear { isFocused = true }
        .onKeyPress(.escape) {
            state.isFindInFilesPresented = false
            return .handled
        }
    }
}

// MARK: - BYOK AI Settings Window (⌘,)

struct AiSettingsView: View {
    @Bindable var state: IdeState

    var body: some View {
        Form {
            Section("BYOK (Bring Your Own Key) AI Provider") {
                Picker("Provider", selection: $state.selectedProvider) {
                    Text("Local Ollama").tag(AiProviderKind.ollama)
                    Text("OpenAI-Compatible API").tag(AiProviderKind.openAiCompatible)
                }
                .onChange(of: state.selectedProvider) { _, newValue in
                    if newValue == .ollama {
                        state.aiBaseUrl = "http://localhost:11434/v1"
                        state.aiModel = "qwen2.5-coder:7b"
                    } else {
                        state.aiBaseUrl = "https://api.openai.com/v1"
                        state.aiModel = "gpt-4o-mini"
                    }
                }

                TextField("Base URL", text: $state.aiBaseUrl)
                TextField("Model Name", text: $state.aiModel)
                SecureField("API Key (optional for Ollama)", text: $state.aiApiKey)
            }

            Section {
                Label(
                    "Keys remain strictly on your Mac — requests execute directly via Rust reqwest + tokio.",
                    systemImage: "lock.shield"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 260)
        .padding()
        .preferredColorScheme(.dark)
    }
}
