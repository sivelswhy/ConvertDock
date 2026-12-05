import PDFKit
import SwiftUI

/// Fenêtre de rognage : rotation, détection du document et quatre coins à glisser.
@MainActor
enum CropEditor {
    private final class Delegate: NSObject, NSWindowDelegate {
        var onClose: () -> Void = {}
        func windowWillClose(_ notification: Notification) { onClose() }
    }

    /// Renvoie les réglages choisis, ou `nil` si l'utilisateur annule.
    static func present(_ url: URL) async -> ToolParameters? {
        // Document illisible ou protégé : on laisse l'outil s'exécuter pour afficher son message d'erreur.
        guard let document = try? PDFTools.open(url), document.pageCount > 0 else { return ToolParameters() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 820),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("Crop “%@”", url.lastPathComponent)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 680, height: 520)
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
                onDone: { finish($0); window.close() }))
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
    let onDone: (ToolParameters) -> Void
    @ViewState private var index = 0
    @ViewState private var allPages = true
    @ViewState private var rotation = 0
    @ViewState private var image: CGImage?
    @ViewState private var quad = PDFCrop.fullPage
    /// Les coins viennent de la détection et n'ont pas été touchés : chaque page sera détectée séparément.
    @ViewState private var auto = true
    @ViewState private var notFound = false
    /// Poignée saisie (0–3 : coins, 4–7 : bords) et coins au début du geste.
    @ViewState private var drag: (handle: Int, quad: [CGPoint])?

    var body: some View {
        VStack(spacing: 12) {
            Text(hint).font(.system(size: 12.5)).foregroundStyle(.secondary)
            canvas
            HStack(spacing: 10) {
                Button { rotate(-90) } label: { Image(systemName: "rotate.left") }
                    .help(L("Rotate left")).accessibilityLabel(L("Rotate left"))
                Button { rotate(90) } label: { Image(systemName: "rotate.right") }
                    .help(L("Rotate right")).accessibilityLabel(L("Rotate right"))
                Button(L("Auto detect")) { detect() }
                Button(L("Reset all")) { quad = PDFCrop.fullPage; auto = false; notFound = false }
                Spacer(minLength: 8)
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
            }
            HStack {
                Spacer()
                Button(L("Cancel"), action: onCancel).keyboardShortcut(.cancelAction)
                Button(L("Save")) {
                    onDone(ToolParameters(cropQuad: quad, cropPage: allPages ? nil : index,
                                          cropRotation: rotation, cropAuto: auto))
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(quad == PDFCrop.fullPage && rotation == 0 && !auto)
            }
        }
        .padding(18)
        .onAppear { reload(); detect() }
        .onChange(of: index) { reload(); if auto { detect() } }
    }

    private var hint: String {
        if notFound { return L("No document detected. Drag the corners.") }
        if PDFCrop.rectangle(quad) == nil { return L("Slanted area: the page will be straightened and become an image.") }
        return L("Drag the corners or edges around the area to keep.")
    }

    private func reload() {
        guard let page = document.page(at: index)?.copy() as? PDFPage else { return }
        page.rotation = (page.rotation + rotation) % 360
        let bounds = page.bounds(for: .cropBox)
        image = PDFCrop.render(page, scale: 2400 / max(bounds.width, bounds.height, 1))
    }

    private func detect() {
        let found = image.flatMap(PDFCrop.detect)
        quad = found ?? PDFCrop.fullPage
        auto = found != nil
        notFound = found == nil
    }

    private func rotate(_ degrees: Int) {
        rotation = (rotation + degrees + 360) % 360
        // Les coins suivent la page.
        let turned = quad.map { degrees > 0 ? CGPoint(x: 1 - $0.y, y: $0.x) : CGPoint(x: $0.y, y: 1 - $0.x) }
        quad = (0..<4).map { turned[($0 + (degrees > 0 ? 3 : 1)) % 4] }
        reload()
    }

    private var canvas: some View {
        GeometryReader { geo in
            if let image {
                let margin: CGFloat = 12
                let fit = min((geo.size.width - 2 * margin) / CGFloat(image.width),
                              (geo.size.height - 2 * margin) / CGFloat(image.height))
                let size = CGSize(width: CGFloat(image.width) * fit, height: CGFloat(image.height) * fit)
                let corners = quad.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    // Assombrit tout ce qui sera retiré.
                    Path { $0.addRect(CGRect(origin: .zero, size: size)); $0.addLines(corners); $0.closeSubpath() }
                        .fill(.black.opacity(0.45), style: FillStyle(eoFill: true))
                    Path { $0.addLines(corners); $0.closeSubpath() }.stroke(Color.accentColor, lineWidth: 2)
                    ForEach(Array(handles(corners).enumerated()), id: \.offset) { i, p in
                        Circle().fill(.white).stroke(Color.accentColor, lineWidth: 2)
                            .frame(width: i < 4 ? 16 : 10, height: i < 4 ? 16 : 10)
                            .position(p)
                    }
                }
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .topLeading) {
                    if let drag {
                        let p = handles(corners)[drag.handle]
                        loupe(image, at: p, in: size)
                            // Du côté opposé à la poignée, pour ne pas la masquer.
                            .offset(x: p.x < size.width / 2 ? size.width - 190 : 10, y: 10)
                    }
                }
                .contentShape(Rectangle().inset(by: -margin))
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if drag == nil {
                                let distances = handles(corners).map { hypot($0.x - value.startLocation.x, $0.y - value.startLocation.y) }
                                guard let nearest = distances.indices.min(by: { distances[$0] < distances[$1] }),
                                      distances[nearest] < 24 else { return }
                                drag = (nearest, quad)
                            }
                            guard let drag else { return }
                            move(drag.handle, of: drag.quad,
                                 dx: value.translation.width / size.width, dy: value.translation.height / size.height)
                        }
                        .onEnded { _ in drag = nil }
                )
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    /// Vue agrandie 4 × autour du point saisi, avec le contour pour aligner au pixel.
    private func loupe(_ image: CGImage, at p: CGPoint, in size: CGSize) -> some View {
        let side: CGFloat = 180, zoom: CGFloat = 4
        func place(_ c: CGPoint) -> CGPoint {
            CGPoint(x: side / 2 + (c.x * size.width - p.x) * zoom, y: side / 2 + (c.y * size.height - p.y) * zoom)
        }
        return ZStack(alignment: .topLeading) {
            Color.gray
            Image(decorative: image, scale: 1).resizable().interpolation(.high)
                .frame(width: size.width * zoom, height: size.height * zoom)
                .offset(x: side / 2 - p.x * zoom, y: side / 2 - p.y * zoom)
            Path { $0.addLines(quad.map(place)); $0.closeSubpath() }.stroke(Color.accentColor, lineWidth: 1)
            Path {
                $0.move(to: CGPoint(x: side / 2 - 12, y: side / 2)); $0.addLine(to: CGPoint(x: side / 2 + 12, y: side / 2))
                $0.move(to: CGPoint(x: side / 2, y: side / 2 - 12)); $0.addLine(to: CGPoint(x: side / 2, y: side / 2 + 12))
            }
            .stroke(.red, lineWidth: 1)
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .clipShape(.circle)
        .overlay(Circle().stroke(.white, lineWidth: 3))
        .shadow(radius: 6)
        .allowsHitTesting(false)
    }

    /// Les 4 coins puis les 4 milieux de bords (haut, droite, bas, gauche).
    private func handles(_ c: [CGPoint]) -> [CGPoint] {
        c + (0..<4).map { CGPoint(x: (c[$0].x + c[($0 + 1) % 4].x) / 2, y: (c[$0].y + c[($0 + 1) % 4].y) / 2) }
    }

    /// Un coin bouge seul ; un bord bouge ses deux coins, perpendiculairement.
    private func move(_ handle: Int, of start: [CGPoint], dx: CGFloat, dy: CGFloat) {
        var q = start
        let moved = handle < 4 ? [handle] : [handle - 4, (handle - 3) % 4]
        for i in moved {
            let x = handle == 4 || handle == 6 ? 0 : dx
            let y = handle == 5 || handle == 7 ? 0 : dy
            q[i] = CGPoint(x: min(max(q[i].x + x, 0), 1), y: min(max(q[i].y + y, 0), 1))
        }
        guard PDFCrop.isConvex(q) else { return }
        quad = q
        auto = false
        notFound = false
    }
}
