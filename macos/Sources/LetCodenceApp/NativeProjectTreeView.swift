import AppKit
import LetCodenceCore
import SwiftUI

/// High-performance native AppKit `NSTableView` Project Explorer tree.
/// Guarantees deterministic rendering and instant 120 Hz scrolling across macOS 14+.
struct NativeProjectTreeView: NSViewRepresentable {
    var state: IdeState
    var treeRevision: Int
    var selectedPath: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 272, height: 600))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedRed: 0.169, green: 0.176, blue: 0.188, alpha: 1.0)

        let tableView = NSTableView(frame: scrollView.bounds)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.backgroundColor = NSColor(calibratedRed: 0.169, green: 0.176, blue: 0.188, alpha: 1.0)
        tableView.selectionHighlightStyle = .regular
        tableView.allowsEmptySelection = true
        tableView.focusRingType = .none

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("FileTreeColumn"))
        column.resizingMask = .autoresizingMask
        column.width = 268
        tableView.addTableColumn(column)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.action = #selector(Coordinator.handleSingleClick(_:))

        let menu = NSMenu()
        menu.delegate = context.coordinator
        tableView.menu = menu

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.reload(from: state, revision: treeRevision, selectedPath: selectedPath)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coord = context.coordinator
        coord.state = state
        if coord.lastRevision != treeRevision || coord.rows.count != state.treeRows.count {
            coord.reload(from: state, revision: treeRevision, selectedPath: selectedPath)
        } else if coord.lastSelectedPath != selectedPath {
            coord.syncSelection(selectedPath: selectedPath)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var state: IdeState
        weak var tableView: NSTableView?
        var rows: [TreeRow] = []
        var lastRevision: Int = -1
        var lastSelectedPath: String?
        private var isSyncingSelection = false

        init(state: IdeState) {
            self.state = state
        }

        func reload(from ideState: IdeState, revision: Int, selectedPath: String?) {
            self.rows = ideState.treeRows
            self.lastRevision = revision
            tableView?.reloadData()
            syncSelection(selectedPath: selectedPath)
        }

        func syncSelection(selectedPath: String?) {
            lastSelectedPath = selectedPath
            guard let tv = tableView else { return }
            isSyncingSelection = true
            defer { isSyncingSelection = false }

            if let selectedPath, let idx = rows.firstIndex(where: { $0.node.path == selectedPath }) {
                tv.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            } else {
                tv.deselectAll(nil)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            IdeTreeRowView()
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard rows.indices.contains(row) else { return nil }
            let item = rows[row]
            let id = NSUserInterfaceItemIdentifier("ProjectTreeCell")
            let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? ProjectTreeCellView)
                ?? ProjectTreeCellView(identifier: id)
            cell.configure(with: item)
            return cell
        }

        @objc func handleSingleClick(_ sender: NSTableView) {
            guard !isSyncingSelection else { return }
            let clicked = sender.clickedRow
            guard rows.indices.contains(clicked) else { return }
            let row = rows[clicked]
            state.selectedTreePath = row.node.path
            state.toggleDirectory(row.node)
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let tv = tableView else { return }
            let rowIdx = tv.clickedRow >= 0 ? tv.clickedRow : tv.selectedRow

            if rows.indices.contains(rowIdx) {
                let target = rows[rowIdx].node
                if target.isDir {
                    let newItem = NSMenuItem(title: "New File in '\(target.name)'…", action: #selector(ctxNewFile(_:)), keyEquivalent: "")
                    newItem.target = self
                    newItem.representedObject = target.path
                    menu.addItem(newItem)
                } else {
                    let openItem = NSMenuItem(title: "Open '\(target.name)'", action: #selector(ctxOpenFile(_:)), keyEquivalent: "")
                    openItem.target = self
                    openItem.representedObject = target.path
                    menu.addItem(openItem)
                }
                menu.addItem(.separator())
                let reveal = NSMenuItem(title: "Reveal in Finder", action: #selector(ctxReveal(_:)), keyEquivalent: "")
                reveal.target = self
                reveal.representedObject = target.path
                menu.addItem(reveal)
            } else {
                let newRoot = NSMenuItem(title: "New File…", action: #selector(ctxNewRootFile), keyEquivalent: "")
                newRoot.target = self
                menu.addItem(newRoot)
            }
        }

        @objc private func ctxNewFile(_ sender: NSMenuItem) {
            guard let dir = sender.representedObject as? String else { return }
            state.promptNewFile(inDirectory: dir)
        }

        @objc private func ctxNewRootFile() {
            state.promptNewFile()
        }

        @objc private func ctxOpenFile(_ sender: NSMenuItem) {
            guard let path = sender.representedObject as? String else { return }
            state.openFile(at: path)
        }

        @objc private func ctxReveal(_ sender: NSMenuItem) {
            guard let path = sender.representedObject as? String else { return }
            state.revealInFinder(path)
        }
    }
}

/// Native AppKit `NSTableView` for the Tree-sitter AST Structure Tool Window (`⌘7`).
struct NativeStructureListView: NSViewRepresentable {
    var tab: EditorTab
    var highlightRevision: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(tab: tab)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 272, height: 600))
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedRed: 0.169, green: 0.176, blue: 0.188, alpha: 1.0)

        let tableView = NSTableView(frame: scrollView.bounds)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.backgroundColor = NSColor(calibratedRed: 0.169, green: 0.176, blue: 0.188, alpha: 1.0)
        tableView.focusRingType = .none

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("StructureColumn"))
        column.resizingMask = .autoresizingMask
        column.width = 268
        tableView.addTableColumn(column)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.action = #selector(Coordinator.rowClicked(_:))

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.reload(from: tab, revision: highlightRevision)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coord = context.coordinator
        if coord.currentTabID != tab.id || coord.lastRevision != highlightRevision {
            coord.reload(from: tab, revision: highlightRevision)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var tab: EditorTab
        var currentTabID: UUID
        var symbols: [SymbolItem] = []
        var lastRevision: Int = -1
        weak var tableView: NSTableView?

        init(tab: EditorTab) {
            self.tab = tab
            self.currentTabID = tab.id
        }

        func reload(from targetTab: EditorTab, revision: Int) {
            self.tab = targetTab
            self.currentTabID = targetTab.id
            self.symbols = targetTab.symbols
            self.lastRevision = revision
            tableView?.reloadData()
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            symbols.count
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            IdeTreeRowView()
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard symbols.indices.contains(row) else { return nil }
            let sym = symbols[row]
            let id = NSUserInterfaceItemIdentifier("StructureCell")
            let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? StructureCellView)
                ?? StructureCellView(identifier: id)
            cell.configure(with: sym)
            return cell
        }

        @objc func rowClicked(_ sender: NSTableView) {
            let idx = sender.clickedRow
            guard symbols.indices.contains(idx) else { return }
            tab.jumpToLine(symbols[idx].line)
        }
    }
}

@MainActor
private final class IdeTreeRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let inset = bounds.insetBy(dx: 5, dy: 1)
        NSColor(calibratedRed: 0.180, green: 0.263, blue: 0.431, alpha: 1.0).setFill()
        NSBezierPath(roundedRect: inset, xRadius: 5, yRadius: 5).fill()
    }
}

@MainActor
private final class ProjectTreeCellView: NSTableCellView {
    private let chevronView = NSImageView()
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private var leadingConstraint: NSLayoutConstraint!

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        self.identifier = identifier

        chevronView.translatesAutoresizingMaskIntoConstraints = false
        iconView.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        nameLabel.lineBreakMode = .byTruncatingTail

        statusLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)
        statusLabel.alignment = .right

        addSubview(chevronView)
        addSubview(iconView)
        addSubview(nameLabel)
        addSubview(statusLabel)

        leadingConstraint = chevronView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10)
        NSLayoutConstraint.activate([
            leadingConstraint,
            chevronView.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevronView.widthAnchor.constraint(equalToConstant: 11),
            chevronView.heightAnchor.constraint(equalToConstant: 11),

            iconView.leadingAnchor.constraint(equalTo: chevronView.trailingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 15),
            iconView.heightAnchor.constraint(equalToConstant: 15),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -4),

            statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusLabel.widthAnchor.constraint(equalToConstant: 16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(with row: TreeRow) {
        leadingConstraint.constant = CGFloat(row.depth) * 14 + 10

        if row.node.isDir {
            let sym = row.isExpanded ? "chevron.down" : "chevron.right"
            let cfg = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
            chevronView.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg)
            chevronView.contentTintColor = NSColor(calibratedWhite: 0.62, alpha: 1.0)
            chevronView.isHidden = false
        } else {
            chevronView.image = nil
            chevronView.isHidden = true
        }

        let (symName, nsTint) = Self.nsFileIcon(languageId: row.node.languageId, isDir: row.node.isDir)
        let iconCfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        iconView.image = NSImage(systemSymbolName: symName, accessibilityDescription: nil)?
            .withSymbolConfiguration(iconCfg)
        iconView.contentTintColor = nsTint

        nameLabel.stringValue = row.node.name
        let textColor = Self.gitNSColor(row.node.gitStatus)
        nameLabel.textColor = textColor

        if !row.node.isDir && !row.node.gitStatus.isEmpty {
            statusLabel.stringValue = row.node.gitStatus
            statusLabel.textColor = textColor
            statusLabel.isHidden = false
        } else {
            statusLabel.stringValue = ""
            statusLabel.isHidden = true
        }
    }

    private static func gitNSColor(_ status: String) -> NSColor {
        switch status {
        case "M":
            return NSColor(calibratedRed: 0.85, green: 0.66, blue: 0.35, alpha: 1.0)
        case "U", "A":
            return NSColor(calibratedRed: 0.45, green: 0.73, blue: 0.47, alpha: 1.0)
        case "D":
            return NSColor(calibratedRed: 0.90, green: 0.42, blue: 0.42, alpha: 1.0)
        default:
            return NSColor(calibratedRed: 0.86, green: 0.87, blue: 0.89, alpha: 1.0)
        }
    }

    private static func nsFileIcon(languageId: String, isDir: Bool) -> (String, NSColor) {
        if isDir {
            return ("folder.fill", NSColor(calibratedRed: 0.49, green: 0.62, blue: 0.78, alpha: 1.0))
        }
        switch languageId {
        case "rust":
            return ("gearshape.2.fill", NSColor(calibratedRed: 0.87, green: 0.52, blue: 0.33, alpha: 1.0))
        case "swift":
            return ("swift", NSColor(calibratedRed: 0.94, green: 0.42, blue: 0.24, alpha: 1.0))
        case "python":
            return ("chevron.left.forwardslash.chevron.right", NSColor(calibratedRed: 0.35, green: 0.68, blue: 0.92, alpha: 1.0))
        case "typescript", "tsx":
            return ("t.square.fill", NSColor(calibratedRed: 0.24, green: 0.56, blue: 0.93, alpha: 1.0))
        case "javascript":
            return ("j.square.fill", NSColor(calibratedRed: 0.93, green: 0.80, blue: 0.25, alpha: 1.0))
        case "go":
            return ("g.square.fill", NSColor(calibratedRed: 0.25, green: 0.78, blue: 0.88, alpha: 1.0))
        case "java", "kotlin":
            return ("cup.and.saucer.fill", NSColor(calibratedRed: 0.88, green: 0.48, blue: 0.32, alpha: 1.0))
        case "toml", "yaml", "json":
            return ("slider.horizontal.3", NSColor(calibratedRed: 0.56, green: 0.75, blue: 0.54, alpha: 1.0))
        case "bash":
            return ("terminal.fill", NSColor(calibratedRed: 0.44, green: 0.78, blue: 0.55, alpha: 1.0))
        case "markdown":
            return ("doc.richtext", NSColor(calibratedRed: 0.64, green: 0.58, blue: 0.88, alpha: 1.0))
        case "html", "css":
            return ("globe", NSColor(calibratedRed: 0.90, green: 0.48, blue: 0.42, alpha: 1.0))
        default:
            return ("doc.text", NSColor(calibratedWhite: 0.62, alpha: 1.0))
        }
    }
}

@MainActor
private final class StructureCellView: NSTableCellView {
    private let badgeLabel = NSTextField(labelWithString: "")
    private let nameLabel = NSTextField(labelWithString: "")
    private let lineLabel = NSTextField(labelWithString: "")
    private var leadingConstraint: NSLayoutConstraint!

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        self.identifier = identifier

        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        lineLabel.translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .bold)
        badgeLabel.alignment = .center

        nameLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        nameLabel.textColor = NSColor(calibratedRed: 0.86, green: 0.87, blue: 0.89, alpha: 1.0)
        nameLabel.lineBreakMode = .byTruncatingTail

        lineLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        lineLabel.textColor = NSColor(calibratedWhite: 0.48, alpha: 1.0)
        lineLabel.alignment = .right

        addSubview(badgeLabel)
        addSubview(nameLabel)
        addSubview(lineLabel)

        leadingConstraint = badgeLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10)
        NSLayoutConstraint.activate([
            leadingConstraint,
            badgeLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeLabel.widthAnchor.constraint(equalToConstant: 16),

            nameLabel.leadingAnchor.constraint(equalTo: badgeLabel.trailingAnchor, constant: 6),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: lineLabel.leadingAnchor, constant: -6),

            lineLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            lineLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            lineLabel.widthAnchor.constraint(equalToConstant: 38),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(with sym: SymbolItem) {
        leadingConstraint.constant = CGFloat(sym.depth) * 14 + 10
        let (letter, color) = Self.badgeMeta(sym.kind)
        badgeLabel.stringValue = letter
        badgeLabel.textColor = color
        nameLabel.stringValue = sym.name
        lineLabel.stringValue = ":\(sym.line)"
    }

    private static func badgeMeta(_ kind: SymbolKind) -> (String, NSColor) {
        switch kind {
        case .struct: return ("S", NSColor(calibratedRed: 0.42, green: 0.68, blue: 0.94, alpha: 1.0))
        case .class: return ("C", NSColor(calibratedRed: 0.85, green: 0.62, blue: 0.34, alpha: 1.0))
        case .enum: return ("E", NSColor(calibratedRed: 0.72, green: 0.54, blue: 0.88, alpha: 1.0))
        case .interface: return ("I", NSColor(calibratedRed: 0.45, green: 0.78, blue: 0.52, alpha: 1.0))
        case .impl: return ("T", NSColor(calibratedRed: 0.44, green: 0.74, blue: 0.78, alpha: 1.0))
        case .function: return ("f", NSColor(calibratedRed: 0.82, green: 0.56, blue: 0.43, alpha: 1.0))
        case .method: return ("m", NSColor(calibratedRed: 0.34, green: 0.66, blue: 0.96, alpha: 1.0))
        case .property: return ("p", NSColor(calibratedRed: 0.78, green: 0.49, blue: 0.73, alpha: 1.0))
        case .constant: return ("k", NSColor(calibratedRed: 0.20, green: 0.72, blue: 0.75, alpha: 1.0))
        case .module, .file: return ("M", NSColor(calibratedWhite: 0.65, alpha: 1.0))
        }
    }
}
