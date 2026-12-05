import AppKit

/// Mises à jour depuis les releases GitHub : vérifie la dernière version, télécharge le zip,
/// remplace l'app en place puis la relance.
@MainActor
enum Updater {
    private static let latestRelease = URL(string: "https://api.github.com/repos/sivelswhy/ConvertDock/releases/latest")!

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// `userInitiated` : affiche aussi « à jour » et les erreurs ; sinon, ne se manifeste que s'il y a une mise à jour.
    static func check(userInitiated: Bool) {
        Task {
            do {
                var request = URLRequest(url: latestRelease)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("ConvertDock", forHTTPHeaderField: "User-Agent")
                let (data, _) = try await URLSession.shared.data(for: request)
                let release = try JSONDecoder().decode(Release.self, from: data)
                let version = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
                guard isNewer(version, than: currentVersion),
                      let asset = release.assets.first(where: { $0.name.hasSuffix(".zip") }) else {
                    if userInitiated { inform(L("ConvertDock is up to date"), L("Version %@ is the latest.", currentVersion)) }
                    return
                }
                let alert = NSAlert()
                alert.messageText = L("ConvertDock %@ is available", version)
                alert.informativeText = L("You have version %@. The app will restart after the update.", currentVersion)
                alert.addButton(withTitle: L("Install"))
                alert.addButton(withTitle: L("Later"))
                NSApp.activate()
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                try await install(asset.browser_download_url)
            } catch {
                if userInitiated { inform(L("Update failed"), error.localizedDescription) }
            }
        }
    }

    /// Comparaison numérique « 1.0.42 » > « 1.0.9 ».
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func install(_ url: URL) async throws {
        let current = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: current.deletingLastPathComponent().path) else {
            throw ToolError.failed(L("ConvertDock cannot replace itself in “%@”.", current.deletingLastPathComponent().path))
        }
        let (zip, _) = try await URLSession.shared.download(from: url)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ConvertDock-update-" + UUID().uuidString)
        try Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
        let fresh = folder.appendingPathComponent("ConvertDock.app")
        // Vérifie que l'archive contient bien ConvertDock, intacte et signée, avant de remplacer quoi que ce soit.
        guard Bundle(url: fresh)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw ToolError.failed(L("The downloaded update is not valid."))
        }
        try Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", fresh.path])

        // Remplacement après la fermeture de l'app, par un script détaché, puis relance.
        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        rm -rf "$1" && ditto "$2" "$1" && xattr -dr com.apple.quarantine "$1" 2>/dev/null
        open "$1"
        rm -rf "$3"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh", current.path, fresh.path, folder.path]
        try process.run()
        NSApp.terminate(nil)
    }

    private static func inform(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }
}
