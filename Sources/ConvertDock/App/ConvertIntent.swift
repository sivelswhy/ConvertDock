import AppIntents

/// Raccourci : lancer un outil ConvertDock sur un fichier, sans quitter l'appareil.
struct RunConvertDockTool: AppIntent {
    static var title = LocalizedStringResource("Run a ConvertDock tool")
    static var description = IntentDescription("Converts one file with an on-device ConvertDock tool. The tool identifier is the one printed by --list.")
    static var openAppWhenRun = false

    @Parameter(title: "Tool")
    var toolID: String

    @Parameter(title: "File")
    var file: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let tool = ToolRegistry.all.first(where: { $0.id == toolID }) else {
            throw ToolError.unsupported(L("Unknown tool. Use --list to see the identifiers."))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.filename.isEmpty ? "clipboard.bin" : file.filename)
        if let source = file.fileURL {
            if source != url { try? FileManager.default.removeItem(at: url); try FileManager.default.copyItem(at: source, to: url) }
        } else {
            try file.data.write(to: url)
        }
        let outputs = try await tool.run([url], JobContext { _ in })
        return .result(value: outputs.map(\.path).joined(separator: "\n"))
    }
}
