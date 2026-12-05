import PDFKit
import SwiftUI

/// Fenêtre de rognage : l'utilisateur trace le rectangle à conserver sur l'aperçu d'une page.
@MainActor
enum CropEditor {
    private final class Delegate: NSObject, NSWindowDelegate {
        var onClose: () -> Void = {}
        func windowWillClose(_ notification: Notification) { onClose() }
    }

    /// Renvoie la zone choisie, ou `nil` si l'utilisateur annule.
    static func present(_ url: URL) async -> ToolParameters? {
        // Document illisible ou protégé : on laisse l'outil s'exécuter pour afficher son message d'erreur.
        guard let document = try? PDFTools.open(url), document.pageCount > 0 else { return ToolParameters() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 820),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("Crop “%@”", url.lastPathComponent)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 560, height: 480)
        window.level = .floating
        let delegate = Delegate()
        window.delegate = delegate

        let result: ToolParameters? = await withCheckedContinuation { continuation in
            var resumed = false
            func finish(_ parameters: ToolParameters?) {
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: parameters)
            }
            delegate.onClose = { finish(nil) }
            window.contentView = NSHostingView(rootView: CropView(
                document: document,
                onCancel: { finish(nil); window.close() },
                onDone: { rect, page in finish(ToolParameters(cropRect: rect, cropPage: page)); window.close() }))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
        _ = delegate
        return result
    }
}

private struct CropView: View {
    let document: PDFDocument
    let onCancel: () -> Void
    let onDone: (CGRect, Int?) -> Void
    @ViewState private var index = 0
    @ViewState private var allPages = true
    @ViewState private var image: NSImage?
    /// Zone à conserver, en fractions de la page affichée (origine en haut à gauche).
    @ViewState private var selection: CGRect?
    @ViewState private var anchor: CGPoint?

    var body: some View {
        VStack(spacing: 12) {
            Text(L("Drag to draw the area to keep.")).font(.system(size: 12.5)).foregroundStyle(.secondary)
            canvas
            HStack(spacing: 10) {
                if document.pageCount > 1 {
                    Button { index -= 1 } label: { Image(systemName: "chevron.left") }
                        .disabled(index == 0)
                        .accessibilityLabel(L("Previous page"))
                    Text("\(index + 1) / \(document.pageCount)").monospacedDigit()
                    Button { index += 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(index == document.pageCount - 1)
                        .accessibilityLabel(L("Next page"))
                    Toggle(L("All pages"), isOn: $allPages).toggleStyle(.checkbox).fixedSize()
                }
                Spacer(minLength: 8)
                Button(L("Cancel"), action: onCancel).keyboardShortcut(.cancelAction)
                Button(L("Crop")) {
                    if let selection { onDone(selection, allPages ? nil : index) }
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
        }
        .padding(18)
        .task(id: index) {
            guard let page = document.page(at: index) else { return }
            image = page.thumbnail(of: NSSize(width: 1800, height: 1800), for: .cropBox)
        }
    }

    private var canvas: some View {
        GeometryReader { geo in
            if let image, image.size.width > 0, image.size.height > 0 {
                let fit = min(geo.size.width / image.size.width, geo.size.height / image.size.height)
                let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
                ZStack(alignment: .topLeading) {
                    Image(nsImage: image).resizable().interpolation(.high)
                    if let selection {
                        let r = CGRect(x: selection.minX * size.width, y: selection.minY * size.height,
                                       width: selection.width * size.width, height: selection.height * size.height)
                        // Assombrit tout ce qui sera retiré.
                        Path { $0.addRect(CGRect(origin: .zero, size: size)); $0.addRect(r) }
                            .fill(.black.opacity(0.45), style: FillStyle(eoFill: true))
                        Rectangle().strokeBorder(Color.accentColor, lineWidth: 2)
                            .frame(width: r.width, height: r.height)
                            .offset(x: r.minX, y: r.minY)
                    }
                }
                .frame(width: size.width, height: size.height)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            func unit(_ p: CGPoint) -> CGPoint {
                                CGPoint(x: min(max(p.x / size.width, 0), 1), y: min(max(p.y / size.height, 0), 1))
                            }
                            if anchor == nil { anchor = start(at: unit(value.startLocation), size: size) }
                            guard let a = anchor else { return }
                            let b = unit(value.location)
                            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                            selection = r.width > 0.01 && r.height > 0.01 ? r : nil
                        }
                        .onEnded { _ in anchor = nil }
                )
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    /// Point fixe du tracé : le coin opposé si l'on saisit un coin existant (ajustement), sinon le point de départ.
    private func start(at p: CGPoint, size: CGSize) -> CGPoint {
        guard let s = selection else { return p }
        for (x, oppositeX) in [(s.minX, s.maxX), (s.maxX, s.minX)] {
            for (y, oppositeY) in [(s.minY, s.maxY), (s.maxY, s.minY)]
            where hypot((p.x - x) * size.width, (p.y - y) * size.height) < 14 {
                return CGPoint(x: oppositeX, y: oppositeY)
            }
        }
        return p
    }
}
