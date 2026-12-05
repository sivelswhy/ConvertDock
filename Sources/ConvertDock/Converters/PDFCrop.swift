import CoreImage
import PDFKit
import Vision

/// Géométrie du rognage. Un quadrilatère = 4 coins (haut gauche, haut droit, bas droit, bas gauche)
/// en fractions de la page affichée, origine en haut à gauche.
enum PDFCrop {
    static let fullPage = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]

    /// Rectangle équivalent si les bords sont (presque) droits : le rognage est alors sans perte. Sinon `nil`.
    static func rectangle(_ q: [CGPoint]) -> CGRect? {
        let tolerance = 0.008
        guard abs(q[0].x - q[3].x) < tolerance, abs(q[1].x - q[2].x) < tolerance,
              abs(q[0].y - q[1].y) < tolerance, abs(q[3].y - q[2].y) < tolerance else { return nil }
        let left = (q[0].x + q[3].x) / 2, right = (q[1].x + q[2].x) / 2
        let top = (q[0].y + q[1].y) / 2, bottom = (q[3].y + q[2].y) / 2
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Un quadrilatère croisé, rentrant ou aplati ne peut pas être redressé.
    static func isConvex(_ q: [CGPoint]) -> Bool {
        (0..<4).allSatisfy { i in
            let a = q[i], b = q[(i + 1) % 4], c = q[(i + 2) % 4]
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0.001
        }
    }

    /// Convertit une zone de la page affichée en rectangle PDF, dont l'origine est en bas à gauche
    /// et qui ignore la rotation de la page.
    static func cropBounds(_ area: CGRect, in box: CGRect, rotation: Int) -> CGRect {
        let r: CGRect = switch ((rotation % 360) + 360) % 360 {
        case 90: CGRect(x: area.minY, y: 1 - area.maxX, width: area.height, height: area.width)
        case 180: CGRect(x: 1 - area.maxX, y: 1 - area.maxY, width: area.width, height: area.height)
        case 270: CGRect(x: 1 - area.maxY, y: area.minX, width: area.height, height: area.width)
        default: area
        }
        return CGRect(x: box.minX + r.minX * box.width, y: box.maxY - r.maxY * box.height,
                      width: r.width * box.width, height: r.height * box.height)
    }

    /// Page telle qu'affichée (rotation et rognage appliqués), `scale` pixels par point.
    static func render(_ page: PDFPage, scale: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .cropBox)
        let rotated = page.rotation % 180 != 0
        let size = rotated ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: ctx)
        return ctx.makeImage()
    }

    /// Coins du document repéré dans l'image, ou `nil` si rien de fiable.
    static func detect(_ image: CGImage) -> [CGPoint]? {
        // Fond de numérisation blanc : on isole tout ce qui n'est pas blanc. Sinon (photo), Vision.
        if let scan = onWhite(image) { return scan }
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        guard let found = request.results?.first, found.confidence > 0.5,
              found.boundingBox.width * found.boundingBox.height > 0.1 else { return nil }
        // Vision compte depuis le bas.
        let q = [found.topLeft, found.topRight, found.bottomRight, found.bottomLeft]
            .map { CGPoint(x: min(max($0.x, 0), 1), y: min(max(1 - $0.y, 0), 1)) }
        return isConvex(q) ? q : nil
    }

    /// `nil` si le fond n'est pas blanc. `quad` vaut `nil` s'il n'y a rien à retirer.
    private static func onWhite(_ image: CGImage) -> [CGPoint]?? {
        let fit = min(1, 800 / CGFloat(max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * fit)), h = max(1, Int(CGFloat(image.height) * fit))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        // Document : plus sombre que le blanc du scanner, ou coloré (même très clair).
        var ink = [Bool](repeating: false, count: w * h)
        for i in 0..<(w * h) {
            let r = Int(px[i * 4]), g = Int(px[i * 4 + 1]), b = Int(px[i * 4 + 2])
            ink[i] = min(r, g, b) < 232 || max(r, g, b) - min(r, g, b) > 18
        }
        var border = 0, white = 0
        for y in 0..<h {
            for x in 0..<w where x < w / 50 + 1 || y < h / 50 + 1 || x >= w - w / 50 - 1 || y >= h - h / 50 - 1 {
                border += 1
                if !ink[y * w + x] { white += 1 }
            }
        }
        guard Double(white) > Double(border) * 0.6 else { return nil }

        // Les poussières isolées et l'ombre au ras de la vitre ne comptent pas.
        var points: [(x: Int, y: Int)] = []
        let mx = max(1, w / 200), my = max(1, h / 200)
        for y in my..<max(my, h - my) {
            for x in mx..<max(mx, w - mx) where ink[y * w + x] {
                var neighbours = -1
                for dy in -1...1 { for dx in -1...1 where ink[(y + dy) * w + x + dx] { neighbours += 1 } }
                if neighbours >= 3 { points.append((x, y)) }
            }
        }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              maxX - minX > w / 20, maxY - minY > h / 20 else { return .some(nil) }

        func unit(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: CGFloat(x) / CGFloat(w), y: CGFloat(y) / CGFloat(h)) }
        // Document posé de travers : les quatre points extrêmes des diagonales sont ses coins.
        let tl = points.min { $0.x + $0.y < $1.x + $1.y }!, br = points.max { $0.x + $0.y < $1.x + $1.y }!
        let tr = points.max { $0.x - $0.y < $1.x - $1.y }!, bl = points.min { $0.x - $0.y < $1.x - $1.y }!
        let tilted = [unit(tl.x, tl.y), unit(tr.x + 1, tr.y), unit(br.x + 1, br.y + 1), unit(bl.x, bl.y + 1)]
        let box = [unit(minX, minY), unit(maxX + 1, minY), unit(maxX + 1, maxY + 1), unit(minX, maxY + 1)]
        if isConvex(tilted), rectangle(tilted) == nil, area(tilted) < area(box) * 0.97 {
            // Retenu seulement s'il contient bien tout le document (pas le cas d'un texte irrégulier).
            let inside = points.filter { p in
                let c = unit(p.x, p.y)
                return (0..<4).allSatisfy { i in
                    let a = tilted[i], b = tilted[(i + 1) % 4]
                    let cross = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                    return cross / max(hypot(b.x - a.x, b.y - a.y), 0.001) > -0.006
                }
            }
            if Double(inside.count) > Double(points.count) * 0.995 { return tilted }
        }
        return .some(area(box) > 0.97 ? nil : box)
    }

    private static func area(_ q: [CGPoint]) -> CGFloat {
        abs((0..<4).reduce(0) { $0 + q[$1].x * q[($1 + 1) % 4].y - q[($1 + 1) % 4].x * q[$1].y }) / 2
    }

    /// Pixels par point nécessaires pour ne pas perdre la définition du scan (entre 300 et 600 ppp).
    static func nativeScale(_ page: PDFPage) -> CGFloat {
        final class Largest { var side = 0 }
        let largest = Largest()
        var resources: CGPDFDictionaryRef?, objects: CGPDFDictionaryRef?
        if let dictionary = page.pageRef?.dictionary,
           CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources,
           CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects {
            CGPDFDictionaryApplyBlock(objects, { _, object, info in
                var stream: CGPDFStreamRef?
                guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
                      let entries = CGPDFStreamGetDictionary(stream) else { return true }
                var width = 0, height = 0
                CGPDFDictionaryGetInteger(entries, "Width", &width)
                CGPDFDictionaryGetInteger(entries, "Height", &height)
                let largest = Unmanaged<Largest>.fromOpaque(info!).takeUnretainedValue()
                largest.side = max(largest.side, width, height)
                return true
            }, Unmanaged.passUnretained(largest).toOpaque())
        }
        let media = page.bounds(for: .mediaBox)
        let scan = CGFloat(largest.side) / max(media.width, media.height, 1)
        return min(max(scan, 300.0 / 72), 600.0 / 72)
    }

    /// Redresse la zone choisie et renvoie un document d'une page contenant l'image, sans recompression avec perte.
    static func straighten(_ page: PDFPage, quad q: [CGPoint]) -> PDFDocument? {
        let scale = nativeScale(page)
        guard let image = render(page, scale: scale) else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        func vector(_ p: CGPoint) -> CIVector { CIVector(x: p.x * w, y: (1 - p.y) * h) }
        let flat = CIImage(cgImage: image).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": vector(q[0]), "inputTopRight": vector(q[1]),
            "inputBottomRight": vector(q[2]), "inputBottomLeft": vector(q[3]),
        ])
        guard let result = CIContext().createCGImage(flat, from: flat.extent) else { return nil }
        var box = CGRect(x: 0, y: 0, width: CGFloat(result.width) / scale, height: CGFloat(result.height) / scale)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        pdf.beginPage(mediaBox: &box)
        pdf.draw(result, in: box)
        pdf.endPage()
        pdf.closePDF()
        return PDFDocument(data: data as Data)
    }

    /// Tourne puis rogne les pages visées (`only` = `nil` : toutes).
    /// `auto` : chaque page est détectée séparément, `quad` ne sert que si la détection échoue.
    /// Renvoie les documents temporaires, à garder en vie jusqu'à l'écriture.
    static func apply(to document: PDFDocument, quad: [CGPoint], rotation: Int, only: Int?, auto: Bool) -> [PDFDocument]? {
        var keep: [PDFDocument] = []
        for i in 0..<document.pageCount where only == nil || only == i {
            guard let page = document.page(at: i) else { continue }
            page.rotation = (page.rotation + rotation + 360) % 360
            var q = quad
            if auto, let image = render(page, scale: 2), let found = detect(image) { q = found }
            if q == fullPage { continue }
            if let area = rectangle(q) {
                page.setBounds(cropBounds(area, in: page.bounds(for: .cropBox), rotation: page.rotation), for: .cropBox)
            } else {
                guard let single = straighten(page, quad: q), let flat = single.page(at: 0) else { return nil }
                keep.append(single)
                document.removePage(at: i)
                document.insert(flat, at: i)
            }
        }
        return keep
    }
}
