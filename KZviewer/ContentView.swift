import AppKit
import Darwin
import Foundation
import SwiftUI

enum ValueEncoding: String, CaseIterable, Identifiable {
    case utf8 = "UTF-8"
    case hex = "Hex"
    case base64 = "Base64"

    var id: String { rawValue }
}

struct XattrItem: Identifiable, Hashable {
    let name: String
    let size: Int

    var id: String { name }
}

struct FileItem: Identifiable, Hashable {
    let path: String
    let name: String
    let kind: String
    let modifiedAt: Date

    var id: String { path }
}

enum XattrError: LocalizedError {
    case invalidHex
    case invalidBase64
    case utf8Unavailable
    case posix(function: String, code: Int32)

    var errorDescription: String? {
        switch self {
        case .invalidHex:
            return "Hex value is invalid."
        case .invalidBase64:
            return "Base64 value is invalid."
        case .utf8Unavailable:
            return "UTF-8 is unavailable for this attribute value."
        case let .posix(function, code):
            return "\(function) failed: [\(code)] \(String(cString: strerror(code)))"
        }
    }
}

enum XattrService {
    static func list(path: String) throws -> [XattrItem] {
        let names = try listNames(path: path).sorted()
        return try names.map { name in
            let size = try get(path: path, name: name).count
            return XattrItem(name: name, size: size)
        }
    }

    static func get(path: String, name: String) throws -> Data {
        try path.withCString { cPath in
            try name.withCString { cName in
                let length = getxattr(cPath, cName, nil, 0, 0, 0)
                guard length >= 0 else {
                    throw XattrError.posix(function: "getxattr(size)", code: errno)
                }
                var data = Data(count: length)
                let read = data.withUnsafeMutableBytes { buf in
                    getxattr(cPath, cName, buf.baseAddress, length, 0, 0)
                }
                guard read >= 0 else {
                    throw XattrError.posix(function: "getxattr(data)", code: errno)
                }
                return data
            }
        }
    }

    static func set(path: String, name: String, value: Data) throws {
        try path.withCString { cPath in
            try name.withCString { cName in
                let result = value.withUnsafeBytes { buf in
                    setxattr(cPath, cName, buf.baseAddress, value.count, 0, 0)
                }
                guard result == 0 else {
                    throw XattrError.posix(function: "setxattr", code: errno)
                }
            }
        }
    }

    static func remove(path: String, name: String) throws {
        try path.withCString { cPath in
            try name.withCString { cName in
                let result = removexattr(cPath, cName, 0)
                guard result == 0 else {
                    throw XattrError.posix(function: "removexattr", code: errno)
                }
            }
        }
    }

    private static func listNames(path: String) throws -> [String] {
        try path.withCString { cPath in
            let length = listxattr(cPath, nil, 0, 0)
            guard length >= 0 else {
                throw XattrError.posix(function: "listxattr(size)", code: errno)
            }
            if length == 0 {
                return []
            }

            var buffer = [CChar](repeating: 0, count: length)
            let read = listxattr(cPath, &buffer, buffer.count, 0)
            guard read >= 0 else {
                throw XattrError.posix(function: "listxattr(data)", code: errno)
            }

            return buffer.withUnsafeBufferPointer { pointer in
                guard let base = pointer.baseAddress else { return [] }
                var names: [String] = []
                var index = 0
                while index < read {
                    let start = base.advanced(by: index)
                    let name = String(cString: start)
                    names.append(name)
                    index += name.utf8.count + 1
                }
                return names
            }
        }
    }
}

@MainActor
final class XattrViewModel: ObservableObject {
    static let commonAttributeNames = [
        "com.apple.quarantine",
        "com.apple.metadata:kMDItemWhereFroms",
        "com.apple.metadata:kMDItemDownloadedDate",
        "com.apple.FinderInfo",
        "com.apple.lastuseddate#PS"
    ]

    @Published var filePath = ""
    @Published var directoryPath = ""
    @Published var files: [FileItem] = []
    @Published var selectedFilePath: String?
    @Published var attributes: [XattrItem] = []
    @Published var attributeName = ""
    @Published var encoding: ValueEncoding = .utf8
    @Published var isUTF8Available = true
    @Published var valueText = ""
    @Published var status = "Ready"
    @Published var errorMessage: String?
    @Published var isEditingEnabled = false

    private var loadedData: Data?
    private var isInitialized = false
    private let defaultsLastDirectoryKey = "KZViewer.lastDirectoryPath"

    func initializeIfNeeded() {
        guard !isInitialized else { return }
        isInitialized = true
        let saved = UserDefaults.standard.string(forKey: defaultsLastDirectoryKey)
        if let saved,
           FileManager.default.fileExists(atPath: saved) {
            directoryPath = saved
        } else {
            directoryPath = NSHomeDirectory()
        }
        loadFiles()
    }

    func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() != .OK || panel.url == nil {
            return
        }

        directoryPath = panel.url?.path ?? ""
        UserDefaults.standard.set(directoryPath, forKey: defaultsLastDirectoryKey)
        loadFiles()
    }

    func loadFiles() {
        guard !directoryPath.isEmpty else {
            files = []
            selectedFilePath = nil
            filePath = ""
            attributes = []
            clearEditor()
            return
        }

        do {
            let dirURL = URL(fileURLWithPath: directoryPath, isDirectory: true)
            let urls = try FileManager.default.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isRegularFileKey, .localizedNameKey, .localizedTypeDescriptionKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )

            let items = urls.compactMap { url -> FileItem? in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .localizedNameKey, .localizedTypeDescriptionKey, .contentModificationDateKey])
                guard values?.isRegularFile == true else { return nil }
                let name = values?.localizedName ?? url.lastPathComponent
                let kind = values?.localizedTypeDescription ?? "-"
                let modifiedAt = values?.contentModificationDate ?? .distantPast
                return FileItem(path: url.path, name: name, kind: kind, modifiedAt: modifiedAt)
            }
            .sorted { $0.modifiedAt > $1.modifiedAt }

            files = items

            let validPaths = Set(items.map(\.path))
            if let selectedFilePath, !validPaths.contains(selectedFilePath) {
                self.selectedFilePath = nil
                filePath = ""
                attributes = []
                clearEditor()
            }

            if let selectedFilePath {
                filePath = selectedFilePath
                refresh()
            } else {
                status = "Loaded \(items.count) file(s)"
            }
        } catch {
            show(error)
        }
    }

    func sortFiles(using comparators: [KeyPathComparator<FileItem>]) {
        files.sort(using: comparators)
    }

    func onSelectFileFromSidebar() {
        guard let selectedFilePath else {
            filePath = ""
            attributes = []
            clearEditor()
            status = "No file selected"
            return
        }
        filePath = selectedFilePath
        refresh()
    }

    func openFile(at path: String) {
        guard FileManager.default.fileExists(atPath: path) else {
            errorMessage = "Selected file does not exist."
            return
        }
        if NSWorkspace.shared.open(URL(fileURLWithPath: path)) {
            status = "Opened \(URL(fileURLWithPath: path).lastPathComponent)"
        } else {
            errorMessage = "Failed to open file."
        }
    }

    func refresh() {
        guard validateSelectedFile() else { return }
        do {
            let items = try XattrService.list(path: filePath)
            attributes = items
            status = "Loaded \(items.count) attribute(s)"
        } catch {
            show(error)
        }
    }

    func loadAttribute(named selectedName: String?) {
        guard validateSelectedFile() else { return }
        guard let selectedName else { return }
        do {
            let data = try XattrService.get(path: filePath, name: selectedName)
            loadedData = data
            updateEncodingAvailability(for: data)
            attributeName = selectedName
            valueText = encode(data, using: encoding)
            status = "Read '\(selectedName)' (\(data.count) bytes)"
        } catch {
            show(error)
        }
    }

    func setAttribute() {
        guard ensureEditingEnabled(for: "update attributes") else { return }
        guard validateSelectedFile() else { return }
        let name = attributeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "Attribute name is required."
            return
        }
        do {
            let data = try decode(valueText, using: encoding)
            try XattrService.set(path: filePath, name: name, value: data)
            loadedData = data
            refresh()
            status = "Set '\(name)' (\(data.count) bytes)"
        } catch {
            showSetError(error, attribute: name)
        }
    }

    func deleteAttributes(named names: [String]) {
        guard ensureEditingEnabled(for: "delete attributes") else { return }
        guard validateSelectedFile() else { return }
        let targets = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !targets.isEmpty else {
            errorMessage = "Select an attribute to delete."
            return
        }

        do {
            for name in targets {
                try XattrService.remove(path: filePath, name: name)
            }
            if targets.contains(attributeName) {
                clearEditor()
            }
            refresh()
            status = targets.count == 1
                ? "Deleted '\(targets[0])'"
                : "Deleted \(targets.count) attribute(s)"
        } catch {
            show(error)
        }
    }

    func addAttribute(named rawName: String) {
        guard ensureEditingEnabled(for: "add attributes") else { return }
        guard validateSelectedFile() else { return }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "Enter an attribute name to add."
            return
        }
        guard !attributeExists(name) else {
            errorMessage = "'\(name)' already exists."
            return
        }

        let value = makeInitialValue(for: name)
        do {
            try XattrService.set(path: filePath, name: name, value: value)
            attributeName = name
            loadedData = value
            valueText = encode(value, using: encoding)
            refresh()
            status = "Added '\(name)'"
        } catch {
            show(error)
        }
    }

    func attributeExists(_ name: String) -> Bool {
        attributes.contains { $0.name == name }
    }

    func clearEditor() {
        attributeName = ""
        valueText = ""
        loadedData = nil
        isUTF8Available = true
    }

    func reencodeLoadedData() {
        guard let loadedData else { return }
        if !isUTF8Available, encoding == .utf8 {
            encoding = .hex
            return
        }
        valueText = encode(loadedData, using: encoding)
    }

    func enableEditing() {
        isEditingEnabled = true
        status = "Editing enabled"
    }

    func disableEditing() {
        isEditingEnabled = false
        status = "Read-only mode"
    }

    private func validateSelectedFile() -> Bool {
        guard !filePath.isEmpty else {
            errorMessage = "Please choose a file first."
            return false
        }
        guard FileManager.default.fileExists(atPath: filePath) else {
            errorMessage = "Selected file does not exist."
            return false
        }
        return true
    }

    private func ensureEditingEnabled(for action: String) -> Bool {
        guard isEditingEnabled else {
            errorMessage = "Read-only mode. Enable editing to \(action)."
            return false
        }
        return true
    }

    private func encode(_ data: Data, using encoding: ValueEncoding) -> String {
        switch encoding {
        case .utf8:
            return String(data: data, encoding: .utf8) ?? data.map { String(format: "%02x", $0) }.joined()
        case .hex:
            return data.map { String(format: "%02x", $0) }.joined()
        case .base64:
            return data.base64EncodedString()
        }
    }

    private func decode(_ string: String, using encoding: ValueEncoding) throws -> Data {
        switch encoding {
        case .utf8:
            guard isUTF8Available else {
                throw XattrError.utf8Unavailable
            }
            return Data(string.utf8)
        case .hex:
            let normalized = string.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            guard normalized.count.isMultiple(of: 2) else {
                throw XattrError.invalidHex
            }
            var result = Data()
            var index = normalized.startIndex
            while index < normalized.endIndex {
                let next = normalized.index(index, offsetBy: 2)
                let pair = normalized[index..<next]
                guard let byte = UInt8(pair, radix: 16) else {
                    throw XattrError.invalidHex
                }
                result.append(byte)
                index = next
            }
            return result
        case .base64:
            guard let data = Data(base64Encoded: string) else {
                throw XattrError.invalidBase64
            }
            return data
        }
    }

    private func updateEncodingAvailability(for data: Data) {
        let utf8Available = String(data: data, encoding: .utf8) != nil
        isUTF8Available = utf8Available
        if !utf8Available {
            encoding = .hex
        } else {
            encoding = .utf8
        }
    }

    private func show(_ error: Error) {
        errorMessage = error.localizedDescription
        status = "Error"
    }

    private func showSetError(_ error: Error, attribute: String) {
        if let xerr = error as? XattrError,
           case let XattrError.posix(function, code) = xerr,
           function == "setxattr",
           code == EPERM {
            errorMessage = """
            setxattr failed: [\(code)] Operation not permitted

            Possible causes:
            1. The attribute is system-protected (for example, some `com.apple.*` keys).
            2. The selected file is in a protected location or lacks write permission.
            3. The app build does not currently have user-selected read/write entitlement applied.

            Try writing a test key like `com.example.test` to a file in Desktop/Documents.
            """
            status = "Error"
            return
        }
        show(error)
    }

    private func makeQuarantineValue() -> String {
        let flags = "0081"
        let timestampHex = String(Int(Date().timeIntervalSince1970), radix: 16)
        let agent = (Bundle.main.infoDictionary?["CFBundleName"] as? String) ?? "KZViewer"
        let uuid = UUID().uuidString.uppercased()
        return "\(flags);\(timestampHex);\(agent);\(uuid)"
    }

    private func makeInitialValue(for name: String) -> Data {
        switch name {
        case "com.apple.quarantine":
            return Data(makeQuarantineValue().utf8)
        case "com.apple.metadata:kMDItemWhereFroms":
            return makeBinaryPlist(["https://example.com/"]) ?? Data()
        case "com.apple.metadata:kMDItemDownloadedDate":
            return makeBinaryPlist([Date()]) ?? Data()
        case "com.apple.FinderInfo":
            // FinderInfo is 32 bytes. All-zero can be treated as "no FinderInfo"
            // on some filesystems, so use a minimal non-zero template.
            var data = Data(count: 32)
            data[0] = 0x3F // '?'
            data[1] = 0x3F
            data[2] = 0x3F
            data[3] = 0x3F
            data[4] = 0x3F // creator
            data[5] = 0x3F
            data[6] = 0x3F
            data[7] = 0x3F
            return data
        case "com.apple.lastuseddate#PS":
            return makeBinaryPlist(Date()) ?? Data()
        default:
            return Data()
        }
    }

    private func makeBinaryPlist(_ object: Any) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0)
    }

}

struct AttributeComboBox: NSViewRepresentable {
    @Binding var text: String
    var commonNames: [String]
    var existingNames: Set<String>

    func makeNSView(context: Context) -> NSComboBox {
        let combo = NSComboBox()
        combo.usesDataSource = false
        combo.isEditable = true
        combo.completes = true
        combo.delegate = context.coordinator
        updateItems(combo)
        combo.stringValue = text
        return combo
    }

    func updateNSView(_ combo: NSComboBox, context: Context) {
        updateItems(combo)
        if combo.stringValue != text {
            combo.stringValue = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, commonNames: commonNames)
    }

    private func updateItems(_ combo: NSComboBox) {
        let displayItems = commonNames.filter { !existingNames.contains($0) }
        combo.removeAllItems()
        combo.addItems(withObjectValues: displayItems)
    }

    final class Coordinator: NSObject, NSComboBoxDelegate, NSControlTextEditingDelegate {
        @Binding private var text: String
        private let commonNames: [String]

        init(text: Binding<String>, commonNames: [String]) {
            _text = text
            self.commonNames = commonNames
        }

        func comboBoxSelectionDidChange(_ notification: Notification) {
            guard let combo = notification.object as? NSComboBox else { return }
            let value = combo.objectValueOfSelectedItem as? String ?? combo.stringValue
            text = normalize(value)
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let combo = obj.object as? NSComboBox else { return }
            text = normalize(combo.stringValue)
        }

        private func normalize(_ value: String) -> String {
            for name in commonNames where value.hasPrefix(name) {
                return name
            }
            return value
        }
    }
}

struct TableDoubleClickBridge: NSViewRepresentable {
    var onDoubleClick: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDoubleClick: onDoubleClick)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.hostView = view
        context.coordinator.tryAttachToTable()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onDoubleClick = onDoubleClick
        context.coordinator.hostView = nsView
        context.coordinator.tryAttachToTable()
    }

    final class Coordinator: NSObject {
        var onDoubleClick: () -> Void
        weak var hostView: NSView?
        weak var tableView: NSTableView?

        init(onDoubleClick: @escaping () -> Void) {
            self.onDoubleClick = onDoubleClick
        }

        func tryAttachToTable(attempt: Int = 0) {
            guard let hostView else { return }
            if let table = findTableView(from: hostView) {
                if tableView !== table {
                    table.target = self
                    table.doubleAction = #selector(handleDoubleClick)
                    tableView = table
                }
                return
            }
            guard attempt < 8 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.tryAttachToTable(attempt: attempt + 1)
            }
        }

        @objc private func handleDoubleClick() {
            onDoubleClick()
        }

        private func findTableView(from view: NSView) -> NSTableView? {
            var root: NSView = view
            while let parent = root.superview {
                root = parent
            }
            return searchTableView(in: root)
        }

        private func searchTableView(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView {
                return table
            }
            for child in view.subviews {
                if let table = searchTableView(in: child) {
                    return table
                }
            }
            return nil
        }
    }
}

struct ContentView: View {
    @StateObject private var model = XattrViewModel()
    @State private var showAddAttributeDialog = false
    @State private var addDialogAttributeName = XattrViewModel.commonAttributeNames[0]
    @State private var fileSortOrder: [KeyPathComparator<FileItem>] = [
        .init(\.modifiedAt, order: .reverse),
        .init(\.name, order: .forward)
    ]
    @State private var selectedAttributeNames: Set<String> = []

    private var canDeleteAttributes: Bool {
        model.isEditingEnabled && !selectedAttributeNames.isEmpty
    }

    private func presentAddAttributeDialog() {
        syncAddDialogAttributeName()
        showAddAttributeDialog = true
    }

    private func syncAddDialogAttributeName() {
        let trimmed = addDialogAttributeName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, !model.attributeExists(trimmed) {
            return
        }
        if let firstAvailable = XattrViewModel.commonAttributeNames.first(where: { !model.attributeExists($0) }) {
            addDialogAttributeName = firstAvailable
        } else {
            addDialogAttributeName = ""
        }
    }

    private func contextDeleteTargets(for itemName: String) -> [String] {
        if selectedAttributeNames.count > 1, selectedAttributeNames.contains(itemName) {
            return Array(selectedAttributeNames)
        }
        return [itemName]
    }

    private func contextDeleteLabel(for itemName: String) -> String {
        if selectedAttributeNames.count > 1, selectedAttributeNames.contains(itemName) {
            return "Delete Selected (\(selectedAttributeNames.count))"
        }
        return "Delete '\(itemName)'"
    }

    private func deleteSelectedAttributes() {
        model.deleteAttributes(named: Array(selectedAttributeNames))
    }

    private func toggleEditingMode() {
        if model.isEditingEnabled {
            model.disableEditing()
        } else {
            model.enableEditing()
        }
    }

    private var windowTintColor: Color {
        model.isEditingEnabled ? Color.orange.opacity(0.08) : Color.clear
    }

    private var modeToggleTitle: String {
        model.isEditingEnabled ? "Exit Editing" : "Start Editing"
    }

    private var modeToggleTint: Color {
        model.isEditingEnabled ? .orange : .blue
    }

    @ViewBuilder
    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Files", systemImage: "folder")
                .font(.headline)
                .padding(.top, 4)
                .accessibilityIdentifier("filesSidebarTitle")

            GroupBox("Folder") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.directoryPath.isEmpty ? "No folder selected" : model.directoryPath)
                        .font(.callout)
                        .foregroundStyle(model.directoryPath.isEmpty ? .secondary : .primary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Table(model.files, selection: $model.selectedFilePath, sortOrder: $fileSortOrder) {
                TableColumn("Name", value: \.name) { file in
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                            .resizable()
                            .frame(width: 16, height: 16)
                        Text(file.name)
                    }
                    .help(file.path)
                }
                .width(min: 280, ideal: 420)
                TableColumn("Kind", value: \.kind) { file in
                    Text(file.kind)
                        .foregroundStyle(.secondary)
                }
                .width(min: 110, ideal: 150, max: 190)
                TableColumn("Date Modified", value: \.modifiedAt) { file in
                    if file.modifiedAt == .distantPast {
                        Text("-")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(file.modifiedAt, format: .dateTime.year().month().day().hour().minute())
                    }
                }
                .width(min: 150, ideal: 190, max: 230)
            }
            .onChange(of: fileSortOrder) { _, order in
                model.sortFiles(using: order)
            }
            .background(
                TableDoubleClickBridge {
                    guard let selectedPath = model.selectedFilePath else { return }
                    model.openFile(at: selectedPath)
                }
            )

            HStack {
                Button("Choose Folder") {
                    model.chooseDirectory()
                }
                .accessibilityIdentifier("sidebarChooseFolderButton")
                Button("Reload Files") {
                    model.loadFiles()
                }
                .accessibilityIdentifier("sidebarReloadFilesButton")
            }
        }
        .padding(12)
        .background(windowTintColor)
        .navigationSplitViewColumnWidth(min: 300, ideal: 360)
    }

    @ViewBuilder
    private var detailView: some View {
        if model.filePath.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text("Select a file from the left sidebar.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("emptySelectionMessage")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(windowTintColor)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(model.isEditingEnabled ? "Editing mode is ON" : "Read-only mode (view only)")
                        .font(.callout)
                        .foregroundStyle(model.isEditingEnabled ? .orange : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button(modeToggleTitle) {
                        toggleEditingMode()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(modeToggleTint)
                    .fixedSize()
                    .layoutPriority(1)
                }
                GroupBox("Selected File") {
                    Text(model.filePath)
                        .font(.callout)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox("Attributes") {
                    VStack(alignment: .leading, spacing: 8) {
                        List(selection: $selectedAttributeNames) {
                            ForEach(model.attributes) { item in
                                HStack {
                                    Text(item.name)
                                    Spacer()
                                    Text("\(item.size) B")
                                        .foregroundStyle(.secondary)
                                }
                                .tag(item.name)
                                .contextMenu {
                                    if model.isEditingEnabled {
                                        Button("Add Attribute") {
                                            presentAddAttributeDialog()
                                        }
                                        Divider()
                                        Button(contextDeleteLabel(for: item.name), role: .destructive) {
                                            model.deleteAttributes(named: contextDeleteTargets(for: item.name))
                                        }
                                    } else {
                                        Button("Enable Editing") {
                                            model.enableEditing()
                                        }
                                    }
                                }
                            }
                        }
                        .listStyle(.inset)
                        .frame(minHeight: 90, maxHeight: .infinity)
                        .contextMenu {
                            if model.isEditingEnabled {
                                Button("Add Attribute") {
                                    presentAddAttributeDialog()
                                }
                                Button("Delete Selected", role: .destructive) {
                                    deleteSelectedAttributes()
                                }
                                .disabled(!canDeleteAttributes)
                            } else {
                                Button("Enable Editing") {
                                    model.enableEditing()
                                }
                            }
                        }

                        HStack {
                            Button("Add Attribute") {
                                presentAddAttributeDialog()
                            }
                            .disabled(!model.isEditingEnabled)
                            Button("Delete Selected", role: .destructive) {
                                deleteSelectedAttributes()
                            }
                            .disabled(!canDeleteAttributes)
                            Spacer()
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                .layoutPriority(1)

                GroupBox("Attribute Value") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Name")
                                .frame(width: 70, alignment: .leading)
                            TextField("com.example.key", text: $model.attributeName)
                                .textFieldStyle(.roundedBorder)
                                .disabled(!model.isEditingEnabled)
                        }

                        HStack {
                            Text("Encoding")
                                .frame(width: 70, alignment: .leading)
                            Picker("Encoding", selection: $model.encoding) {
                                ForEach(ValueEncoding.allCases.filter { mode in
                                    model.isUTF8Available || mode != .utf8
                                }) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        TextEditor(text: $model.valueText)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 90, maxHeight: .infinity)
                            .disabled(!model.isEditingEnabled)

                        HStack {
                            Button("Set / Update") { model.setAttribute() }
                                .disabled(!model.isEditingEnabled)
                            Button("Clear") { model.clearEditor() }
                            Spacer()
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxHeight: .infinity)
                .layoutPriority(1)

                Text(model.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
            .background(windowTintColor)
        }
    }

    @ToolbarContentBuilder
    private var mainToolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                model.chooseDirectory()
            } label: {
                Label("Choose Folder", systemImage: "folder")
            }
            .accessibilityIdentifier("toolbarChooseFolderButton")

            Button {
                model.loadFiles()
            } label: {
                Label("Reload Files", systemImage: "arrow.clockwise")
            }
            .accessibilityIdentifier("toolbarReloadFilesButton")
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebarView
        } detail: {
            detailView
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 980, minHeight: 620)
        .background(windowTintColor)
        .toolbar {
            mainToolbar
        }
        .onAppear {
            model.initializeIfNeeded()
        }
        .onChange(of: model.selectedFilePath) { _, _ in
            selectedAttributeNames = []
            DispatchQueue.main.async {
                model.onSelectFileFromSidebar()
            }
        }
        .onChange(of: model.attributes) { _, attrs in
            let valid = Set(attrs.map(\.name))
            selectedAttributeNames = selectedAttributeNames.intersection(valid)
        }
        .onChange(of: selectedAttributeNames) { _, _ in
            let primary = selectedAttributeNames.sorted().first
            DispatchQueue.main.async {
                if let primary {
                    model.loadAttribute(named: primary)
                } else {
                    model.clearEditor()
                }
            }
        }
        .onChange(of: model.encoding) { _, _ in
            model.reencodeLoadedData()
        }
        .sheet(isPresented: $showAddAttributeDialog) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add Attribute")
                    .font(.title3)
                    .bold()

                Text("Common attributes")
                    .font(.headline)

                AttributeComboBox(
                    text: $addDialogAttributeName,
                    commonNames: XattrViewModel.commonAttributeNames,
                    existingNames: Set(model.attributes.map(\.name))
                )
                .frame(height: 24)

                HStack {
                    Spacer()
                    Button("Cancel") {
                        showAddAttributeDialog = false
                    }
                    Button("Add") {
                        let targetName = addDialogAttributeName.trimmingCharacters(in: .whitespacesAndNewlines)
                        model.addAttribute(named: targetName)
                        showAddAttributeDialog = false
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled({
                        let targetName = addDialogAttributeName.trimmingCharacters(in: .whitespacesAndNewlines)
                        return targetName.isEmpty
                    }())
                }
            }
            .padding(16)
            .frame(width: 560)
            .onAppear {
                syncAddDialogAttributeName()
            }
        }
        .alert(
            "Error",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { newValue in
                    if !newValue {
                        model.errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

#Preview {
    ContentView()
}
