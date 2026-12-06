import AppKit
import Observation
import UniformTypeIdentifiers

/// Une exécution d'outil sur un ou plusieurs fichiers.
@MainActor
@Observable
final class Job: Identifiable {
    enum State: Equatable {
        case configuring
        case running
        case succeeded([URL])
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let tool: Tool
    let inputs: [URL]
    let startedAt = Date()
    var state: State = .running
    var progress: Double = 0
    /// Incrémenté quand un fichier de sortie est modifié (retouche), pour rafraîchir les aperçus.
    var revision = 0
    @ObservationIgnored var task: Task<Void, Never>?

    init(tool: Tool, inputs: [URL]) {
        self.tool = tool
        self.inputs = inputs
    }

    var isActive: Bool {
        switch state {
        case .configuring, .running: true
        default: false
        }
    }

    var outputs: [URL] {
        if case .succeeded(let urls) = state { return urls }
        return []
    }

    /// Un seul fichier image en sortie : on peut l'afficher en grand.
    var showsImagePreview: Bool {
        guard outputs.count == 1, let type = outputs[0].contentType else { return false }
        return type.conforms(to: .image) || type.conforms(to: .pdf) || type.conforms(to: .movie) || type.conforms(to: .audio)
    }

    func cancel() {
        task?.cancel()
        state = .cancelled
    }
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    /// Fichiers déposés dans la fenêtre principale.
    var files: [URL] = []
    var jobs: [Job] = []
    /// Résultat affiché en grand dans la fenêtre principale.
    var preview: Job?
    /// Recherche de la fenêtre principale (aussi remplie depuis Spotlight).
    var searchQuery = ""
    /// Derniers outils réussis, du plus récent au plus ancien.
    var recentIDs: [String] = UserDefaults.standard.stringArray(forKey: "recentTools") ?? []

    /// Demande des fichiers compatibles avec l'outil, puis le lance (résultat affiché dans la fenêtre principale).
    func chooseFilesAndRun(_ tool: Tool) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = tool.inputs.contains(.item)
        panel.allowedContentTypes = tool.inputs + tool.inputExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = tool.displayTitle
        NSApp.activate()
        guard panel.runModal() == .OK, tool.accepts(all: panel.urls) else { return }
        run(tool, on: panel.urls, presentResult: true)
    }

    @discardableResult
    func run(_ tool: Tool, on urls: [URL], presentResult: Bool = false) -> Job {
        let job = Job(tool: tool, inputs: urls)
        jobs.insert(job, at: 0)
        if jobs.count > 50 { jobs.removeLast(jobs.count - 50) }

        job.task = Task { @MainActor in
            let groups: [[URL]] = tool.combinesInputs ? [urls] : urls.map { [$0] }
            var outputs: [URL] = []
            do {
                // Empêche macOS de ralentir l'app (App Nap) pendant un long traitement en arrière-plan.
                let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: tool.title)
                defer { ProcessInfo.processInfo.endActivity(activity) }
                if tool.configure == nil && groups.count > 1 {
                    outputs = try await runInParallel(tool, groups: groups, job: job)
                } else {
                    for (index, group) in groups.enumerated() {
                        var parameters = ToolParameters()
                        if let configure = tool.configure {
                            job.state = .configuring
                            guard let chosen = await configure(group[0]) else {
                                job.state = .cancelled
                                return
                            }
                            parameters = chosen
                        }
                        job.state = .running
                        let total = Double(groups.count)
                        let throttle = ProgressThrottle()
                        let context = JobContext(parameters: parameters) { p in
                            let value = (Double(index) + min(max(p, 0), 1)) / total
                            // Un rafraîchissement par demi-pourcent au plus : une extraction de 100 000 fichiers ne sature pas l'interface.
                            guard throttle.shouldReport(value) else { return }
                            Task { @MainActor in job.progress = value }
                        }
                        let work = Task.detached(priority: .userInitiated) {
                            try await tool.run(group, context)
                        }
                        // L'annulation du travail se propage à la tâche détachée (et aux outils externes qu'elle a lancés).
                        let result = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                        try Task.checkCancellation()
                        outputs += result
                        job.progress = Double(index + 1) / total
                    }
                }
                job.state = .succeeded(outputs)
                finished(job)
                if presentResult && job.showsImagePreview { preview = job }
            } catch is CancellationError {
                job.state = .cancelled
            } catch {
                job.state = .failed(error.localizedDescription)
                NSSound(named: "Basso")?.play()
            }
        }
        return job
    }

    /// Plusieurs fichiers traités en même temps, résultats remis dans l'ordre des fichiers.
    /// Vidéo, audio et IA utilisent déjà les encodeurs matériels ou le Neural Engine : deux à la fois suffisent.
    private func runInParallel(_ tool: Tool, groups: [[URL]], job: Job) async throws -> [URL] {
        job.state = .running
        let heavy: Set<ToolCategory> = [.video, .audio, .intelligence]
        let width = heavy.contains(tool.category) ? 2 : max(2, min(8, ProcessInfo.processInfo.activeProcessorCount))
        let tracker = ParallelProgress(count: groups.count)
        var results = [[URL]](repeating: [], count: groups.count)
        try await withThrowingTaskGroup(of: (Int, [URL]).self) { taskGroup in
            var next = 0
            func launch(_ index: Int) {
                let context = JobContext(parameters: ToolParameters()) { p in
                    guard let value = tracker.update(index, p) else { return }
                    Task { @MainActor in job.progress = value }
                }
                taskGroup.addTask(priority: .userInitiated) { (index, try await tool.run(groups[index], context)) }
            }
            while next < min(width, groups.count) { launch(next); next += 1 }
            while let (index, urls) = try await taskGroup.next() {
                results[index] = urls
                if let value = tracker.update(index, 1) { job.progress = value }
                if next < groups.count { launch(next); next += 1 }
            }
        }
        try Task.checkCancellation()
        job.progress = 1
        return results.flatMap { $0 }
    }

    private func finished(_ job: Job) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Preferences.playSound) as? Bool ?? true {
            NSSound(named: "Glass")?.play()
        }
        if defaults.bool(forKey: Preferences.revealWhenDone) {
            NSWorkspace.shared.activateFileViewerSelecting(job.outputs)
        }
        var ids = recentIDs.filter { $0 != job.tool.id }
        ids.insert(job.tool.id, at: 0)
        recentIDs = Array(ids.prefix(6))
        defaults.set(recentIDs, forKey: "recentTools")
    }

    /// Rouvre le détourage dans l'éditeur manuel, pré-rempli avec le résultat, et remplace le fichier produit.
    func retouch(_ job: Job) async {
        guard job.tool.isRetouchable, let input = job.inputs.first, let output = job.outputs.first else { return }
        do {
            let original = try ImageIOHelpers.load(input, maxPixelSize: VisionTools.editorMaxSize)
            let current = try ImageIOHelpers.load(output)
            let sameFraming = abs(Double(current.width) / Double(current.height) - Double(original.width) / Double(original.height)) < 0.01
            let mask = sameFraming ? alphaMask(of: current, width: original.width, height: original.height) : try? VisionTools.subjectMask(original)
            guard var edited = await BackgroundEditor.present(input, image: original, initialMask: mask, message: nil) else { return }
            if job.tool.id == "ai.removebg.crop" { edited = VisionTools.cropToContent(edited) }
            try ImageIOHelpers.write(edited, to: output, type: .png)
            job.revision += 1
        } catch {
            job.state = .failed(error.localizedDescription)
        }
    }

    private func alphaMask(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        guard let ctx = ImageIOHelpers.context(width: width, height: height), let data = ctx.data else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let px = data.bindMemory(to: UInt8.self, capacity: height * ctx.bytesPerRow)
        var mask = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width { mask[y * width + x] = px[y * ctx.bytesPerRow + x * 4 + 3] }
        }
        return mask
    }

    func clearFinishedJobs() {
        jobs.removeAll { !$0.isActive }
    }
}

/// Outils épinglés, partagés par la fenêtre principale.
@MainActor
@Observable
final class FavoritesStore {
    static let shared = FavoritesStore()
    private let key = "favoriteTools"
    var ids: Set<String>

    private init() {
        ids = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        UserDefaults.standard.set(Array(ids), forKey: key)
    }
}

enum Preferences {
    static let playSound = "playSound"
    static let revealWhenDone = "revealWhenDone"
    static let closePanelWhenDone = "closePanelWhenDone"
}

/// Ne laisse passer une valeur de progression que si elle a avancé d'au moins 0,5 %.
final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = -1.0

    func shouldReport(_ value: Double) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard value >= 1 || value - last >= 0.005 else { return false }
        last = value
        return true
    }
}

/// Progression d'un lot traité en parallèle : moyenne des fichiers, rafraîchie par demi-pourcent.
final class ParallelProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double]
    private let throttle = ProgressThrottle()

    init(count: Int) { values = Array(repeating: 0, count: count) }

    func update(_ index: Int, _ value: Double) -> Double? {
        lock.lock()
        values[index] = min(max(value, 0), 1)
        let average = values.reduce(0, +) / Double(values.count)
        lock.unlock()
        return throttle.shouldReport(average) ? average : nil
    }
}
