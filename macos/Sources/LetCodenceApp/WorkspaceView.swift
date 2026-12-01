import LetCodenceCore
import SwiftUI

struct WorkspaceView: View {
    @Bindable var state: IdeState

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                MainIdeHeaderBar(state: state)
                Rectangle().fill(IdeTheme.border).frame(height: 1)

                HStack(spacing: 0) {
                    LeftToolStrip(state: state)
                    Rectangle().fill(IdeTheme.border).frame(width: 1)

                    if let leftTool = state.activeLeftTool {
                        LeftToolWindowPane(state: state, tool: leftTool)
                            .frame(width: 265)
                        Rectangle().fill(IdeTheme.border).frame(width: 1)
                    }

                    VStack(spacing: 0) {
                        EditorTabsAndCanvas(state: state)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if let bottomTool = state.activeBottomTool {
                            Rectangle().fill(IdeTheme.border).frame(height: 1)
                            BottomToolWindowPane(state: state, tool: bottomTool)
                                .frame(height: 190)
                        }
                    }

                    if state.isRightAiVisible {
                        Rectangle().fill(IdeTheme.border).frame(width: 1)
                        RightAiToolPane(state: state)
                            .frame(width: 300)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle().fill(IdeTheme.border).frame(height: 1)
                IdeStatusBar(state: state)
            }
            .background(IdeTheme.windowBg)
            .preferredColorScheme(.dark)

            if state.isGoToFilePresented {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { state.isGoToFilePresented = false }
                GoToFileOverlay(state: state)
            }

            if state.isFindInFilesPresented {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { state.isFindInFilesPresented = false }
                FindInFilesOverlay(state: state)
            }
        }
    }
}

// MARK: - Top JetBrains Main Header Toolbar

private struct MainIdeHeaderBar: View {
    @Bindable var state: IdeState

    var body: some View {
        HStack(spacing: 12) {
            // Project badge + Open Folder action
            Button {
                state.openFolderDialog()
            } label: {
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(IdeTheme.accentBlue)
                        .frame(width: 20, height: 20)
                        .overlay(
                            Text(String(state.projectName.prefix(1)).uppercased())
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        )
                    Text(state.projectName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(IdeTheme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(IdeTheme.textSecondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(IdeTheme.elevatedBg, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("Open Project Folder (⌘O)")

            // Git branch widget
            if !state.gitBranch.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 11))
                        .foregroundStyle(IdeTheme.accentBlue)
                    Text(state.gitBranch)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(IdeTheme.textPrimary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(IdeTheme.elevatedBg.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
            }

            Spacer()

            // Search Everywhere / Go to File trigger pill
            Button {
                state.presentGoToFile()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdeTheme.textSecondary)
                    Text("Go to File or Symbol…")
                        .font(.system(size: 12))
                        .foregroundStyle(IdeTheme.textSecondary)
                    Spacer(minLength: 24)
                    Text("⌘⇧O")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(IdeTheme.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(IdeTheme.windowBg, in: RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(width: 270)
                .background(IdeTheme.windowBg, in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(IdeTheme.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Spacer()

            // Run Configuration Selector + Play Button
            HStack(spacing: 6) {
                if state.isSnapshotMode {
                    RunConfigPillLabel(title: shortRunLabel(state.selectedRunCommand))
                } else {
                    Menu {
                        ForEach(state.presetRunCommands, id: \.self) { cmd in
                            Button(cmd) {
                                state.selectedRunCommand = cmd
                            }
                        }
                    } label: {
                        RunConfigPillLabel(title: shortRunLabel(state.selectedRunCommand))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Button {
                    state.executeCommand(state.selectedRunCommand)
                } label: {
                    Image(systemName: state.isRunningCommand ? "hourglass" : "play.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(IdeTheme.runGreen)
                        .frame(width: 26, height: 24)
                        .background(IdeTheme.elevatedBg, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Run Selected Task (⌃R)")
            }

            Rectangle()
                .fill(IdeTheme.border)
                .frame(width: 1, height: 16)

            // Layout Panel Toggles
            HStack(spacing: 4) {
                HeaderIconToggle(
                    icon: "sidebar.left",
                    isActive: state.activeLeftTool != nil,
                    help: "Toggle Left Tool Window (⌘1)"
                ) {
                    state.activeLeftTool = (state.activeLeftTool == nil) ? .project : nil
                }

                HeaderIconToggle(
                    icon: "rectangle.bottomhalf.inset.filled",
                    isActive: state.activeBottomTool != nil,
                    help: "Toggle Terminal / Find Panel (⌘4)"
                ) {
                    state.activeBottomTool = (state.activeBottomTool == nil) ? .terminal : nil
                }

                HeaderIconToggle(
                    icon: "sparkles",
                    isActive: state.isRightAiVisible,
                    help: "Toggle BYOK AI Assistant"
                ) {
                    state.isRightAiVisible.toggle()
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(IdeTheme.panelBg)
    }

    private func shortRunLabel(_ cmd: String) -> String {
        if cmd.hasPrefix("cargo test") { return "cargo test" }
        if cmd.hasPrefix("cargo check") { return "cargo check" }
        if cmd.hasPrefix("git status") { return "git status" }
        if cmd.contains("build-rust") { return "build-rust.sh" }
        return String(cmd.prefix(18))
    }
}

private struct RunConfigPillLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 11))
                .foregroundStyle(IdeTheme.accentBlue)
            Text(title)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(IdeTheme.textPrimary)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(IdeTheme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(IdeTheme.elevatedBg, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Uses native `ScrollView` interactively and direct layout during `ImageRenderer` snapshots.
private struct AdaptiveVerticalScroll<Content: View>: View {
    let isSnapshot: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        if isSnapshot {
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: 0) {
                    content()
                }
                .frame(width: geo.size.width, alignment: .topLeading)
            }
            .clipped()
        } else {
            ScrollView {
                content()
            }
        }
    }
}

private struct HeaderIconToggle: View {
    let icon: String
    let isActive: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5))
                .foregroundStyle(isActive ? IdeTheme.accentBlue : IdeTheme.textSecondary)
                .frame(width: 26, height: 24)
                .background(
                    isActive ? IdeTheme.accentBlue.opacity(0.16) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Left Vertical Tool Window Strip

private struct LeftToolStrip: View {
    @Bindable var state: IdeState

    var body: some View {
        VStack(spacing: 6) {
            RailButton(
                icon: "folder",
                isActive: state.activeLeftTool == .project,
                tooltip: "Project Explorer (⌘1)"
            ) {
                state.activeLeftTool = (state.activeLeftTool == .project) ? nil : .project
            }

            RailButton(
                icon: "list.bullet.indent",
                isActive: state.activeLeftTool == .structure,
                tooltip: "Structure / AST Symbols (⌘7)"
            ) {
                state.activeLeftTool = (state.activeLeftTool == .structure) ? nil : .structure
            }

            RailButton(
                icon: "text.magnifyingglass",
                isActive: state.isFindInFilesPresented,
                tooltip: "Find in Files (⌘⇧F)"
            ) {
                state.presentFindInFiles()
            }

            RailButton(
                icon: "terminal",
                isActive: state.activeBottomTool == .terminal,
                tooltip: "Integrated Terminal (⌘4)"
            ) {
                state.activeBottomTool = (state.activeBottomTool == .terminal) ? nil : .terminal
            }

            Spacer()

            if state.isSnapshotMode {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(IdeTheme.textSecondary)
                    .frame(width: 28, height: 28)
            } else {
                SettingsLink {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14))
                        .foregroundStyle(IdeTheme.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Settings / BYOK AI (⌘,)")
            }
        }
        .padding(.vertical, 8)
        .frame(width: 38)
        .background(IdeTheme.railBg)
    }
}

private struct RailButton: View {
    let icon: String
    let isActive: Bool
    let tooltip: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .leading) {
                if isActive {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(IdeTheme.accentBlue)
                        .frame(width: 3, height: 18)
                        .offset(x: -4)
                }
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? IdeTheme.textPrimary : IdeTheme.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(
                        isActive ? IdeTheme.elevatedBg : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
            }
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }
}

// MARK: - Left Tool Window (Project Explorer & Structure Outline)

private struct LeftToolWindowPane: View {
    @Bindable var state: IdeState
    let tool: LeftSidebarTool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tool.rawValue.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(IdeTheme.textSecondary)

                Spacer()

                if tool == .project {
                    Button {
                        state.promptNewFile()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(IdeTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("New File (⌘N)")

                    Button {
                        _ = try? state.workspace?.refreshIndex()
                        state.rebuildTreeRows()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                            .foregroundStyle(IdeTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 6)
                    .help("Refresh File Tree")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)

            Rectangle().fill(IdeTheme.border).frame(height: 1)

            switch tool {
            case .project:
                ProjectExplorerList(state: state)
            case .structure:
                StructureOutlineList(state: state)
            }
        }
        .background(IdeTheme.panelBg)
    }
}

private struct ProjectExplorerList: View {
    @Bindable var state: IdeState

    var body: some View {
        AdaptiveVerticalScroll(isSnapshot: state.isSnapshotMode) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(state.treeRows) { row in
                    let isSelected = (state.selectedTreePath == row.node.path)
                    let iconMeta = IdeTheme.fileIcon(
                        languageId: row.node.languageId,
                        isDir: row.node.isDir,
                        isExpanded: row.isExpanded
                    )

                    HStack(spacing: 5) {
                        if row.node.isDir {
                            Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(IdeTheme.textSecondary)
                                .frame(width: 12)
                        } else {
                            Spacer().frame(width: 12)
                        }

                        Image(systemName: iconMeta.symbol)
                            .font(.system(size: 12))
                            .foregroundStyle(iconMeta.color)
                            .frame(width: 15)

                        Text(row.node.name)
                            .font(.system(size: 12.5))
                            .foregroundStyle(gitFileColor(row.node.gitStatus))
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if !row.node.gitStatus.isEmpty && !row.node.isDir {
                            Text(row.node.gitStatus)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(gitFileColor(row.node.gitStatus))
                        }
                    }
                    .padding(.leading, CGFloat(row.depth) * 14 + 8)
                    .padding(.trailing, 8)
                    .frame(height: 23)
                    .contentShape(Rectangle())
                    .background(
                        isSelected ? IdeTheme.selectionBg : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .onTapGesture {
                        state.selectedTreePath = row.node.path
                        state.toggleDirectory(row.node)
                    }
                    .contextMenu {
                        if row.node.isDir {
                            Button("New File Here…") {
                                state.promptNewFile(inDirectory: row.node.path)
                            }
                        } else {
                            Button("Open") {
                                state.openFile(at: row.node.path)
                            }
                        }
                        Divider()
                        Button("Reveal in Finder") {
                            state.revealInFinder(row.node.path)
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
    }

    private func gitFileColor(_ status: String) -> Color {
        switch status {
        case "M": return IdeTheme.gitModified
        case "U", "A": return IdeTheme.gitUntracked
        default: return IdeTheme.textPrimary
        }
    }
}

private struct StructureOutlineList: View {
    @Bindable var state: IdeState

    var body: some View {
        if let tab = state.activeTab {
            if tab.symbols.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 24))
                        .foregroundStyle(IdeTheme.textMuted)
                    Text("No AST symbols in \(tab.title)")
                        .font(.system(size: 12))
                        .foregroundStyle(IdeTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AdaptiveVerticalScroll(isSnapshot: state.isSnapshotMode) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(tab.symbols.enumerated()), id: \.offset) { _, sym in
                            let badge = IdeTheme.symbolBadge(for: sym.kind)
                            let isCurrent = (tab.activeSymbol?.line == sym.line && tab.activeSymbol?.name == sym.name)

                            HStack(spacing: 6) {
                                Circle()
                                    .fill(badge.color.opacity(0.22))
                                    .frame(width: 16, height: 16)
                                    .overlay(
                                        Text(badge.letter)
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(badge.color)
                                    )

                                Text(sym.name)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(IdeTheme.textPrimary)
                                    .lineLimit(1)

                                Spacer()

                                Text(":\(sym.line)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(IdeTheme.textMuted)
                            }
                            .padding(.leading, CGFloat(sym.depth) * 14 + 8)
                            .padding(.trailing, 8)
                            .frame(height: 23)
                            .contentShape(Rectangle())
                            .background(
                                isCurrent ? IdeTheme.selectionBg : Color.clear,
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                            .onTapGesture {
                                tab.jumpToLine(sym.line)
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 6)
                }
            }
        } else {
            Text("No active file")
                .font(.system(size: 12))
                .foregroundStyle(IdeTheme.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Center Multi-Tab Editor + Breadcrumbs

private struct EditorTabsAndCanvas: View {
    @Bindable var state: IdeState

    var body: some View {
        VStack(spacing: 0) {
            if state.tabs.isEmpty {
                EmptyEditorWelcome(state: state)
            } else {
                // Multi-Document Tab Strip
                HStack(spacing: 0) {
                    ForEach(state.tabs) { tab in
                            let isActive = (state.activeTab?.id == tab.id)
                            let iconMeta = IdeTheme.fileIcon(languageId: tab.languageId, isDir: false)

                            HStack(spacing: 7) {
                                Image(systemName: iconMeta.symbol)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(iconMeta.color)

                                Text(tab.title)
                                    .font(.system(size: 12, weight: isActive ? .medium : .regular))
                                    .foregroundStyle(isActive ? IdeTheme.textPrimary : IdeTheme.textSecondary)

                                if tab.isDirty {
                                    Circle()
                                        .fill(IdeTheme.accentBlue)
                                        .frame(width: 6, height: 6)
                                }

                                Button {
                                    state.closeTab(tab.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(IdeTheme.textMuted)
                                        .frame(width: 14, height: 14)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 33)
                            .background(isActive ? IdeTheme.windowBg : IdeTheme.panelBg)
                            .overlay(alignment: .bottom) {
                                if isActive {
                                    Rectangle()
                                        .fill(IdeTheme.accentBlue)
                                        .frame(height: 2.5)
                                }
                            }
                            .overlay(alignment: .trailing) {
                                Rectangle()
                                    .fill(IdeTheme.border)
                                    .frame(width: 1)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                state.activeTabID = tab.id
                                state.selectedTreePath = tab.path
                            }
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 33)
                .background(IdeTheme.panelBg)

                Rectangle().fill(IdeTheme.border).frame(height: 1)

                if let active = state.activeTab {
                    // Breadcrumbs Bar
                    HStack(spacing: 5) {
                        ForEach(Array(active.breadcrumbComponents.enumerated()), id: \.offset) { idx, part in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(IdeTheme.textMuted)
                            }
                            Text(part)
                                .font(.system(
                                    size: 11,
                                    weight: idx == active.breadcrumbComponents.count - 1 ? .medium : .regular,
                                    design: idx == active.breadcrumbComponents.count - 1 ? .monospaced : .default
                                ))
                                .foregroundStyle(
                                    idx == active.breadcrumbComponents.count - 1
                                        ? IdeTheme.textPrimary
                                        : IdeTheme.textSecondary
                                )
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 24)
                    .background(IdeTheme.windowBg)

                    Rectangle().fill(IdeTheme.border.opacity(0.6)).frame(height: 1)

                    if state.isSnapshotMode {
                        Rectangle()
                            .fill(IdeTheme.windowBg)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        NativeCodeEditorView(tab: active)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .background(IdeTheme.windowBg)
    }
}

private struct EmptyEditorWelcome: View {
    var state: IdeState

    var body: some View {
        VStack(spacing: 14) {
            Text("LetCodence")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(IdeTheme.textPrimary)

            VStack(alignment: .leading, spacing: 8) {
                ShortcutHintRow(label: "Go to File", shortcut: "⌘⇧O") { state.presentGoToFile() }
                ShortcutHintRow(label: "Find in Files", shortcut: "⌘⇧F") { state.presentFindInFiles() }
                ShortcutHintRow(label: "Open Project Folder", shortcut: "⌘O") { state.openFolderDialog() }
                ShortcutHintRow(label: "New File", shortcut: "⌘N") { state.promptNewFile() }
            }
            .padding(16)
            .background(IdeTheme.panelBg, in: RoundedRectangle(cornerRadius: 8))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ShortcutHintRow: View {
    let label: String
    let shortcut: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .foregroundStyle(IdeTheme.textSecondary)
                Spacer(minLength: 32)
                Text(shortcut)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(IdeTheme.accentBlue)
            }
            .font(.system(size: 12.5))
            .frame(width: 240)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bottom Tool Window (Integrated Terminal & Find Results)

private struct BottomToolWindowPane: View {
    @Bindable var state: IdeState
    let tool: BottomPanelTool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ForEach(BottomPanelTool.allCases, id: \.self) { item in
                    let active = (tool == item)
                    Button {
                        state.activeBottomTool = item
                    } label: {
                        Text(item == .findResults ? "Find (\(state.searchMatches.count))" : item.rawValue)
                            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? IdeTheme.textPrimary : IdeTheme.textSecondary)
                            .padding(.vertical, 5)
                            .overlay(alignment: .bottom) {
                                if active {
                                    Rectangle().fill(IdeTheme.accentBlue).frame(height: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    state.activeBottomTool = nil
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(IdeTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .help("Hide Panel")
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(IdeTheme.panelBg)

            Rectangle().fill(IdeTheme.border).frame(height: 1)

            switch tool {
            case .terminal:
                VStack(spacing: 0) {
                    AdaptiveVerticalScroll(isSnapshot: state.isSnapshotMode) {
                        Text(state.terminalLog)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(IdeTheme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }

                    Rectangle().fill(IdeTheme.border).frame(height: 1)

                    HStack(spacing: 8) {
                        Text("$")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(IdeTheme.runGreen)
                        if state.isSnapshotMode {
                            Text("cargo test --manifest-path core/Cargo.toml --lib")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(IdeTheme.textSecondary)
                            Spacer()
                        } else {
                            TextField("Enter command (e.g., cargo check, git status)…", text: $state.terminalInput)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(IdeTheme.textPrimary)
                                .onSubmit {
                                    let cmd = state.terminalInput
                                    state.terminalInput = ""
                                    state.executeCommand(cmd)
                                }
                        }
                        if state.isRunningCommand {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(IdeTheme.panelBg)
                }
                .background(IdeTheme.windowBg)

            case .findResults:
                if state.searchMatches.isEmpty {
                    Text("No search results. Press ⌘⇧F to search across workspace files.")
                        .font(.system(size: 12))
                        .foregroundStyle(IdeTheme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(IdeTheme.windowBg)
                } else {
                    AdaptiveVerticalScroll(isSnapshot: state.isSnapshotMode) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(state.searchMatches.enumerated()), id: \.offset) { _, hit in
                                HStack(spacing: 8) {
                                    Text("\(hit.relativePath):\(hit.lineNumber)")
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(IdeTheme.accentBlue)
                                    Text(hit.linePreview)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(IdeTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    state.openFile(at: hit.path, jumpToLine: hit.lineNumber)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .background(IdeTheme.windowBg)
                }
            }
        }
    }
}

// MARK: - Right BYOK AI Assistant Panel

private struct RightAiToolPane: View {
    @Bindable var state: IdeState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "sparkles")
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdeTheme.accentBlue)
                Text("AI ASSISTANT (BYOK)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(IdeTheme.textSecondary)
                Spacer()
                Text(state.aiModel)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(IdeTheme.textMuted)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(IdeTheme.panelBg)

            Rectangle().fill(IdeTheme.border).frame(height: 1)

            AdaptiveVerticalScroll(isSnapshot: state.isSnapshotMode) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(state.aiChat) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.isUser ? "You" : "LetCodence AI")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(entry.isUser ? IdeTheme.accentBlue : IdeTheme.runGreen)
                            Text(entry.text)
                                .font(.system(size: 12))
                                .foregroundStyle(IdeTheme.textPrimary)
                                .textSelection(.enabled)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            entry.isUser ? IdeTheme.elevatedBg : IdeTheme.windowBg,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                    }
                }
                .padding(10)
            }
            .background(IdeTheme.panelBg)

            Rectangle().fill(IdeTheme.border).frame(height: 1)

            VStack(spacing: 6) {
                if state.isSnapshotMode {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.square.fill")
                            .foregroundStyle(IdeTheme.accentBlue)
                            .font(.system(size: 12))
                        Text("Include active file context")
                            .font(.system(size: 11))
                            .foregroundStyle(IdeTheme.textSecondary)
                        Spacer()
                    }
                } else {
                    Toggle("Include active file context", isOn: $state.includeActiveFileInPrompt)
                        .font(.system(size: 11))
                        .foregroundStyle(IdeTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 6) {
                    if state.isSnapshotMode {
                        Text("Ask about this file…")
                            .font(.system(size: 12))
                            .foregroundStyle(IdeTheme.textMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                            .background(IdeTheme.windowBg, in: RoundedRectangle(cornerRadius: 6))
                    } else {
                        TextField("Ask about this file…", text: $state.aiInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(IdeTheme.textPrimary)
                            .padding(6)
                            .background(IdeTheme.windowBg, in: RoundedRectangle(cornerRadius: 6))
                            .onSubmit { state.sendAiMessage() }
                    }

                    Button {
                        state.sendAiMessage()
                    } label: {
                        Image(systemName: state.isAiBusy ? "hourglass" : "arrow.up.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(IdeTheme.accentBlue)
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isAiBusy)
                }
            }
            .padding(10)
            .background(IdeTheme.panelBg)
        }
    }
}

// MARK: - Bottom IntelliJ Status Bar

private struct IdeStatusBar: View {
    var state: IdeState

    var body: some View {
        HStack(spacing: 14) {
            if !state.gitBranch.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 10))
                    Text(state.gitBranch)
                }
                .foregroundStyle(IdeTheme.textSecondary)
            }

            Text(state.statusText)
                .foregroundStyle(IdeTheme.textSecondary)
                .lineLimit(1)

            Spacer()

            if let tab = state.activeTab {
                Text("\(tab.cursorLine):\(tab.cursorColumn)")
                Text("\(tab.lineCount) lines")
                Text(tab.lineEnding)
                Text("UTF-8")
                Text("4 spaces")
                HStack(spacing: 4) {
                    Circle()
                        .fill(IdeTheme.runGreen)
                        .frame(width: 6, height: 6)
                    Text("\(tab.languageName) (Tree-sitter)")
                        .foregroundStyle(IdeTheme.textPrimary)
                }
            }

            Text(state.engineVersion)
                .foregroundStyle(IdeTheme.textMuted)
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(IdeTheme.textSecondary)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(IdeTheme.panelBg)
    }
}
