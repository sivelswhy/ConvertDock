import QuickLookThumbnailing
import SwiftUI

/// Champ de recherche en capsule de verre.
struct GlassSearchField: View {
    @Binding var text: String
    var placeholder = L("Search for an action…")
    var height: CGFloat = 40
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: height * 0.38, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: height * 0.38))
                .focused(focus)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, height * 0.4)
        .frame(height: height)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(.snappy(duration: 0.2), value: text.isEmpty)
    }
}

/// Icône d'outil : le format de sortie en étiquette mono pour les conversions, sinon un symbole,
/// sur une pastille unie à la couleur de la catégorie.
struct ToolIcon: View {
    let tool: Tool
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let format = tool.outputFormat {
                Text(format)
                    .font(.system(size: size * 0.26, weight: .semibold, design: .monospaced))
            } else {
                Image(systemName: tool.symbol)
                    .font(.system(size: size * 0.42, weight: .medium))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(tool.category.tint.opacity(0.9), in: .rect(cornerRadius: size * 0.22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
    }
}

extension Tool {
    /// Extension produite par une conversion pure (« image.to.webp » → « WEBP »), si elle tient en 5 caractères.
    var outputFormat: String? {
        let parts = id.split(separator: ".")
        guard let index = parts.firstIndex(of: "to"), index + 1 < parts.count else { return nil }
        var format = String(parts[index + 1])
        // « aac256 », « prores422 » : on retire le débit ou la variante, pas le chiffre d'un nom comme « jp2 » ou « mp3 ».
        if let range = format.range(of: "[0-9]{2,}$", options: .regularExpression) { format.removeSubrange(range) }
        return format.isEmpty || format.count > 5 ? nil : format.uppercased()
    }
}

/// Filtres de catégories : une rangée de pastilles de verre qui fusionnent entre elles.
struct CategoryChips: View {
    let categories: [ToolCategory]
    @Binding var selection: ToolCategory?
    var compact = false
    @Namespace private var glass

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 6) {
                    chip(nil, label: L("All"), symbol: "square.grid.2x2")
                    ForEach(categories) { category in
                        chip(category, label: category.displayName, symbol: category.symbol)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
        }
        .scrollClipDisabled()
    }

    private func chip(_ category: ToolCategory?, label: String, symbol: String) -> some View {
        let selected = selection == category
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selection = category }
        } label: {
            Label(label, systemImage: symbol)
                .font(.system(size: compact ? 12 : 13, weight: .medium))
                .padding(.horizontal, compact ? 10 : 12)
                .padding(.vertical, compact ? 4 : 6)
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .glassEffect(selected ? .regular.tint(Color.accentColor.opacity(0.85)).interactive() : .regular.interactive(), in: .capsule)
        .glassEffectID(category?.id ?? "all", in: glass)
    }
}

/// Explication de la recherche intelligente (ex. conversion indisponible).
struct SearchNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "lightbulb")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 12))
            .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

/// Icône Finder d'un fichier.
struct FileIcon: View {
    let url: URL
    var size: CGFloat = 32

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Vignette Quick Look (aperçu réel du contenu), avec l'icône Finder en attendant.
struct ThumbnailView: View {
    let url: URL
    var size: CGFloat = 64
    @ViewState private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            } else {
                FileIcon(url: url, size: size)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: size, height: size),
                scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail
            )
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                image = rep.nsImage
            }
        }
    }
}

/// Indicateur de progression circulaire.
struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 4
    var tint: Color = .accentColor
    var indeterminate = false
    @ViewState private var spin = false

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: indeterminate ? 0.28 : max(0.02, progress))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(indeterminate ? (spin ? 270 : -90) : -90))
                .animation(indeterminate ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .smooth, value: spin)
                .animation(.smooth, value: progress)
        }
        .onAppear { spin = true }
    }
}

/// Ligne d'historique d'une tâche.
struct JobRow: View {
    let job: Job

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if case .succeeded(let urls) = job.state, let first = urls.first {
                    ThumbnailView(url: first, size: 34)
                        .id(job.revision)
                } else {
                    ToolIcon(tool: job.tool, size: 34)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(job.tool.displayTitle)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(job.state.isFailure ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if case .running = job.state {
                    // Barre en temps réel ; indéterminée tant que l'outil n'a rien signalé.
                    Group {
                        if job.progress > 0 { ProgressView(value: job.progress) } else { ProgressView() }
                    }
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .contentShape(.rect)
    }

    private var detail: String {
        switch job.state {
        case .configuring: L("Waiting for settings…")
        case .running:
            [job.inputs.count == 1 ? job.inputs[0].lastPathComponent : L("%d files", job.inputs.count),
             job.progress > 0 ? L("%d%%", Int(job.progress * 100)) : nil].compactMap { $0 }.joined(separator: " · ")
        case .succeeded(let urls): urls.count == 1 ? urls[0].lastPathComponent : L("%d files created", urls.count)
        case .failed(let message): message
        case .cancelled: L("Cancelled")
        }
    }

    @ViewBuilder private var trailing: some View {
        switch job.state {
        case .configuring, .running:
            HStack(spacing: 8) {
                ProgressRing(progress: job.progress, lineWidth: 3, indeterminate: job.progress == 0)
                    .frame(width: 18, height: 18)
                Button { job.cancel() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help(L("Cancel"))
            }
        case .succeeded(let urls):
            HStack(spacing: 6) {
                if job.tool.isRetouchable {
                    Button { Task { await AppModel.shared.retouch(job) } } label: { Image(systemName: "wand.and.stars") }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help(L("Touch up the cutout"))
                }
                if job.showsImagePreview {
                    Button { AppModel.shared.preview = job } label: { Image(systemName: "eye") }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help(L("View result"))
                }
                if urls.count == 1 {
                    Button(L("Open")) { NSWorkspace.shared.open(urls[0]) }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                Button { NSWorkspace.shared.activateFileViewerSelecting(urls) } label: { Image(systemName: "folder") }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help(L("Show in Finder"))
            }
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .cancelled:
            Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }
}

extension Job.State {
    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}

extension URL {
    var formattedSize: String {
        guard let size = try? resourceValues(forKeys: [.fileSizeKey]).fileSize else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

extension Array where Element == URL {
    /// Résumé lisible d'une sélection : « photo.png » ou « 3 fichiers ».
    var selectionTitle: String {
        count == 1 ? self[0].lastPathComponent : L("%d files", count)
    }
}

/// `@State` est une macro dans le SDK macOS 27, dont le plugin n'est fourni qu'avec Xcode.
/// L'alias permet d'utiliser directement le property wrapper et de compiler avec les seuls Command Line Tools.
typealias ViewState<Value> = SwiftUICore.State<Value>
