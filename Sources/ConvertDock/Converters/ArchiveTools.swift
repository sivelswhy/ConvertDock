import Foundation
import UniformTypeIdentifiers

enum ArchiveTools {
    static var all: [Tool] {
        [
            Tool(id: "archive.zip", title: "Compress to ZIP", subtitle: "All items in one archive",
                 symbol: "doc.zipper", category: .archive, inputs: [.item],
                 keywords: ["zip", "compresser", "archive", "envoyer"], combinesInputs: true) { inputs, ctx in
                if inputs.count == 1 {
                    let out = ctx.output(for: inputs[0], ext: "zip")
                    try dittoZip(inputs[0], to: out, progress: ctx.progress)
                    return [out]
                }
                // Plusieurs éléments : on les rassemble dans un dossier temporaire.
                let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    .appendingPathComponent("Archive")
                try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: staging.deletingLastPathComponent()) }
                for url in inputs {
                    try FileManager.default.copyItem(at: url, to: staging.appendingPathComponent(url.lastPathComponent))
                }
                let out = OutputLocation.uniqueURL(in: OutputLocation.current.directory(for: inputs[0]), stem: "Archive", ext: "zip")
                try dittoZip(staging, to: out, progress: ctx.progress)
                return [out]
            },
            archive(id: "archive.targz", title: "Compress to TAR.GZ", subtitle: "Standard on Linux and servers", ext: "tar.gz",
                    keywords: ["tar", "gz", "gzip", "tgz", "linux"]) { staging, out, _, progress in
                try tarCreate(staging, to: out, flag: "z", progress: progress)
            },
            archive(id: "archive.tarxz", title: "Compress to TAR.XZ", subtitle: "Maximum compression", ext: "tar.xz",
                    keywords: ["tar", "xz", "lzma", "linux", "compression maximale"]) { staging, out, _, progress in
                try tarCreate(staging, to: out, flag: "J", progress: progress)
            },
            archive(id: "archive.tarbz2", title: "Compress to TAR.BZ2", subtitle: "Classic Unix format", ext: "tar.bz2",
                    keywords: ["tar", "bz2", "bzip2", "tbz", "linux"]) { staging, out, _, progress in
                try tarCreate(staging, to: out, flag: "j", progress: progress)
            },
            archive(id: "archive.zip.password", title: "Compress to ZIP with password", subtitle: "Asks for a password, opens everywhere", ext: "zip",
                    keywords: ["zip", "mot de passe", "password", "chiffrer", "protéger", "sécuriser", "encrypt"],
                    symbol: "lock.doc", configure: { url in await TextPrompt.password(url) }) { staging, out, parameters, progress in
                guard let password = parameters.text, !password.isEmpty else { throw ToolError.failed(L("No password entered.")) }
                // shortcut: chiffrement ZipCrypto (seul format que tout le monde sait ouvrir, mais faible) et mot de passe visible
                // dans la liste des processus le temps de l'exécution ; passer à AES (7-Zip) si un vrai secret doit être protégé.
                // « -dc » affiche « fait/reste » pour chaque entrée : la progression en découle.
                try Shell.run("/usr/bin/zip", ["-r", "-y", "-dc", "-P", password, out.path, staging.lastPathComponent],
                              in: staging.deletingLastPathComponent()) { line in
                    let numbers = line.split(separator: "/").prefix(2).compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                    if numbers.count == 2, numbers[0] + numbers[1] > 0 { progress(numbers[0] / (numbers[0] + numbers[1])) }
                }
            },
            archive(id: "archive.aar", title: "Compress to Apple Archive", subtitle: "Fast, native .aar format", ext: "aar",
                    keywords: ["aar", "apple archive", "lzfse"]) { staging, out, _, _ in
                // `aa` archive le contenu d'un dossier : un fichier seul est d'abord placé dans un dossier temporaire.
                var isDirectory: ObjCBool = false
                FileManager.default.fileExists(atPath: staging.path, isDirectory: &isDirectory)
                if isDirectory.boolValue {
                    try Shell.run("/usr/bin/aa", ["archive", "-d", staging.path, "-o", out.path])
                } else {
                    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    defer { try? FileManager.default.removeItem(at: folder) }
                    try FileManager.default.copyItem(at: staging, to: folder.appendingPathComponent(staging.lastPathComponent))
                    try Shell.run("/usr/bin/aa", ["archive", "-d", folder.path, "-o", out.path])
                }
            },
            archive(id: "archive.dmg", title: "Create a disk image (.dmg)", subtitle: "Compressed image to distribute files", ext: "dmg",
                    keywords: ["dmg", "image disque", "disk image", "hdiutil", "distribuer"]) { staging, out, _, progress in
                try Shell.run("/usr/bin/hdiutil", ["create", "-volname", staging.lastPathComponent, "-srcfolder", staging.path,
                                                   "-ov", "-format", "UDZO", "-puppetstrings", out.path]) { line in
                    if let p = Shell.percent(in: line) { progress(p) }
                }
            },
            Tool(id: "archive.unzip", title: "Decompress", subtitle: "Extract the archive contents",
                 symbol: "arrow.up.bin", category: .archive, inputs: [.zip, .archive].compactMap { $0 },
                 inputExtensions: archiveExtensions,
                 keywords: ["unzip", "unrar", "rar", "7z", "7zip", "iso", "dmg", "cab", "décompresser", "extraire", "ouvrir"]) { inputs, ctx in
                // Archive en plusieurs volumes (.part1.rar, .part2.rar…) : extraite une seule fois, depuis le premier volume.
                var seen = Set<URL>()
                let archives = inputs.map(firstVolume).filter { seen.insert($0).inserted }
                return try archives.map { url in
                    let folder = try PDFTools.makeFolder(for: url, name: "")
                    let ext = url.pathExtension.lowercased()
                    do {
                        try extract(url, into: folder, progress: ctx.progress)
                    } catch {
                        try? FileManager.default.removeItem(at: folder)
                        throw ext == "rar" || ext == "7z" ? ToolError.failed(L("Could not read this archive (%@).", error.localizedDescription)) : error
                    }
                    return folder
                }
            },
            Tool(id: "archive.merge", title: "Merge into one folder", subtitle: "Same structure, contents combined",
                 symbol: "square.stack.3d.down.forward", category: .archive, inputs: [.folder, .zip, .archive],
                 inputExtensions: archiveExtensions,
                 keywords: ["fusionner", "combiner", "réunir", "merge", "dossiers", "structure", "mise à jour", "dlc", "superposer"],
                 combinesInputs: true, minimumInputs: 2) { inputs, ctx in
                // Dans l'ordre : en cas de fichier présent plusieurs fois, celui du dernier élément l'emporte (ex. base puis mise à jour).
                var seen = Set<URL>()
                let sources = inputs.map(firstVolume).filter { seen.insert($0).inserted }
                let out = try PDFTools.makeFolder(for: sources[0], name: L("merged"))
                for (index, url) in sources.enumerated() {
                    let step: @Sendable (Double) -> Void = { ctx.progress((Double(index) + $0) / Double(sources.count)) }
                    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        let total = Double(totalSize(url))
                        try ensureSpace(total, at: out)
                        // « ditto dossier destination » copie le contenu du dossier dans la destination, en fusionnant les arborescences.
                        try dittoWithProgress(["-V", url.path, out.path], total: total, progress: step)
                    } else {
                        // Archive extraite directement dans le dossier final : pas de copie intermédiaire.
                        try extract(url, into: out, progress: step)
                    }
                }
                return [out]
            },
        ]
    }

    private static let archiveExtensions = ["aar", "tgz", "xz", "bz2", "gz", "tar", "rar", "7z", "iso", "cab", "lzh", "lha", "cpio", "xar",
                                            "pkg", "tbz", "tbz2", "txz", "lzma", "z", "warc", "jar", "ipa", "apk", "epub", "dmg"]

    /// Formats que 7-Zip lit mieux que libarchive (RAR complet, 7z, images disque, formats Windows).
    private static let sevenZipFormats: Set<String> = ["rar", "7z", "iso", "cab", "lzh", "lha", "cpio", "xar", "pkg"]

    private static func extract(_ url: URL, into folder: URL, progress: @escaping @Sendable (Double) -> Void) throws {
        let ext = url.pathExtension.lowercased()
        if url.contentType?.conforms(to: .zip) == true {
            // Taille décompressée annoncée par l'archive, puis « N bytes for … » de ditto -V pour chaque fichier.
            let summary = (try? Shell.run("/usr/bin/unzip", ["-Zt", url.path])) ?? ""
            let total = summary.range(of: "[0-9]+(?= bytes uncompressed)", options: .regularExpression).flatMap { Double(summary[$0]) } ?? 0
            try ensureSpace(total, at: folder)
            try dittoWithProgress(["-V", "-x", "-k", url.path, folder.path], total: total, progress: progress)
        } else if ext == "aar" {
            try Shell.run("/usr/bin/aa", ["extract", "-i", url.path, "-d", folder.path])
        } else if ext == "dmg" {
            // Image disque : montée en lecture seule, invisible dans le Finder, puis copiée.
            let mount = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Shell.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noverify", "-noautoopen",
                                               "-mountpoint", mount.path, url.path])
            defer { _ = try? Shell.run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }
            let total = Double(totalSize(mount))
            try ensureSpace(total, at: folder)
            try dittoWithProgress(["-V", mount.path, folder.path], total: total, progress: progress)
        } else if sevenZipFormats.contains(ext), let sevenZip = Bundle.main.path(forAuxiliaryExecutable: "7zz"),
                  FileManager.default.isExecutableFile(atPath: sevenZip) {
            // 7-Zip embarqué (Contents/MacOS/7zz). Code 1 = avertissement seulement : les fichiers sont extraits.
            // La liste se termine par « <taille> <compressé> N files, M folders » : on n'en garde que cette ligne.
            let summary = Summary()
            _ = try? Shell.run(sevenZip, ["l", url.path], allowedStatus: [0, 1, 2]) { line in
                if line.contains(" files") { summary.line = line }
            }
            if let line = summary.line, let size = line.split(separator: " ").compactMap({ Double($0) }).first {
                try ensureSpace(size, at: folder)
            }
            try Shell.run(sevenZip, ["x", "-y", "-bsp1", "-bso0", "-o" + folder.path, url.path], allowedStatus: [0, 1]) { line in
                if let p = Shell.percent(in: line) { progress(p) }
            }
        } else if ["tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "lzma", "z"].contains(ext) {
            // Formats lus d'un trait : libarchive les reçoit sur l'entrée standard, la part déjà envoyée donne la progression.
            try Shell.run("/usr/bin/tar", ["-xf", "-", "-C", folder.path], input: url, inputProgress: progress)
        } else {
            // Formats qui demandent un accès direct au fichier (7z, iso… sans 7-Zip embarqué) : pas de progression.
            try Shell.run("/usr/bin/tar", ["-xf", url.path, "-C", folder.path])
        }
    }

    /// Refuse d'extraire s'il manque de la place, au lieu d'échouer après plusieurs Go.
    private static func ensureSpace(_ bytes: Double, at folder: URL) throws {
        guard bytes > 0, let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, Double(free) < bytes else { return }
        let format = { (n: Double) in ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
        throw ToolError.failed(L("Not enough disk space: %@ needed, %@ available.", format(bytes), format(Double(free))))
    }

    private final class Summary: @unchecked Sendable { var line: String? }

    /// « Jeu.part2.rar » → « Jeu.part1.rar » (ou « part01 »…) s'il existe à côté.
    private static func firstVolume(_ url: URL) -> URL {
        let name = url.lastPathComponent
        guard let range = name.range(of: "(?<=\\.part)[0-9]+(?=\\.rar$)", options: [.regularExpression, .caseInsensitive]) else { return url }
        let digits = name[range].count
        let first = name.replacingCharacters(in: range, with: String(repeating: "0", count: digits - 1) + "1")
        let candidate = url.deletingLastPathComponent().appendingPathComponent(first)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : url
    }

    /// Zip compatible Finder, avec la progression lue dans « N bytes for … » de ditto -V.
    private static func dittoZip(_ source: URL, to out: URL, progress: @escaping @Sendable (Double) -> Void) throws {
        try dittoWithProgress(["-V", "-c", "-k", "--sequesterRsrc", "--keepParent", source.path, out.path],
                              total: Double(totalSize(source)), progress: progress)
    }

    private static func dittoWithProgress(_ arguments: [String], total: Double, progress: @escaping @Sendable (Double) -> Void) throws {
        let done = Counter()
        try Shell.run("/usr/bin/ditto", arguments) { line in
            guard total > 0, let range = line.range(of: "^[0-9]+(?= bytes for )", options: .regularExpression),
                  let bytes = Double(line[range]) else { return }
            progress(done.add(bytes) / total)
        }
    }

    /// tar avec « -v » : chaque fichier ajouté est listé, sa taille fait avancer la progression.
    private static func tarCreate(_ source: URL, to out: URL, flag: String, progress: @escaping @Sendable (Double) -> Void) throws {
        let base = source.deletingLastPathComponent()
        let total = Double(totalSize(source))
        let done = Counter()
        // XZ : compression sur tous les cœurs (même format, archive lisible partout).
        let options = flag == "J" ? ["--options", "xz:threads=0"] : []
        try Shell.run("/usr/bin/tar", ["-cv\(flag)f", out.path] + options + ["-C", base.path, source.lastPathComponent]) { line in
            guard total > 0, line.hasPrefix("a ") else { return }
            let path = base.appendingPathComponent(String(line.dropFirst(2))).path
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeRegular
                ? Double((try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0) : 0
            progress(done.add(size) / total)
        }
    }

    /// Taille totale des fichiers d'un dossier (ou d'un fichier seul).
    static func totalSize(_ url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else {
            return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        var total: Int64 = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
        }
        return total
    }

    /// Compteur partagé entre les fragments de sortie d'un processus.
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0.0
        func add(_ amount: Double) -> Double { lock.lock(); defer { lock.unlock() }; value += amount; return value }
    }

    /// Outil d'archivage générique : un seul élément est archivé tel quel, plusieurs sont regroupés dans un dossier « Archive ».
    private static func archive(id: String, title: String, subtitle: String, ext: String, keywords: [String],
                                symbol: String? = nil, configure: Tool.Configurator? = nil,
                                make: @escaping @Sendable (_ source: URL, _ output: URL, _ parameters: ToolParameters,
                                                           _ progress: @escaping @Sendable (Double) -> Void) throws -> Void) -> Tool {
        Tool(id: id, title: title, subtitle: subtitle, symbol: symbol ?? (ext == "dmg" ? "externaldrive" : "archivebox"),
             category: .archive, inputs: [.item], keywords: ["compresser", "archive"] + keywords, combinesInputs: true,
             configure: configure) { inputs, ctx in
            let fm = FileManager.default
            if inputs.count == 1 {
                let out = OutputLocation.uniqueURL(in: OutputLocation.current.directory(for: inputs[0]), stem: inputs[0].lastPathComponent, ext: ext)
                try make(inputs[0], out, ctx.parameters, ctx.progress)
                return [out]
            }
            let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("Archive")
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: staging.deletingLastPathComponent()) }
            for url in inputs { try fm.copyItem(at: url, to: staging.appendingPathComponent(url.lastPathComponent)) }
            let out = OutputLocation.uniqueURL(in: OutputLocation.current.directory(for: inputs[0]), stem: "Archive", ext: ext)
            try make(staging, out, ctx.parameters, ctx.progress)
            return [out]
        }
    }
}
