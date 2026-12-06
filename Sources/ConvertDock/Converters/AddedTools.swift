import AppKit
import AVFoundation
import CoreText
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import ModelIO
import NaturalLanguage
import PDFKit
import Translation
import UniformTypeIdentifiers
import Vision

/// Outils ajoutés par-dessus les familles existantes : PDF, image, audio, vidéo, données.
enum AddedTools {
    static var all: [Tool] {
        pdf + documents + images + audio + video + data
    }

    // MARK: PDF

    private static var pdf: [Tool] {
        [
            Tool(id: "pdf.pages", title: "Keep selected pages", subtitle: "Example: 2-5 or 1,3,7",
                 symbol: "book.pages", category: .pdf, inputs: [.pdf],
                 keywords: ["pages", "plage", "extraire", "garder", "range", "sélection"],
                 configure: { url in await TextPrompt.pages(url) }) { inputs, ctx in
                let spec = ctx.parameters.text ?? ""
                return try inputs.map { url in
                    let document = try PDFTools.open(url)
                    let indexes = try PageList.indexes(spec, count: document.pageCount)
                    let copy = PDFDocument()
                    for index in indexes {
                        if let page = document.page(at: index) { copy.insert(page, at: copy.pageCount) }
                    }
                    let out = ctx.output(for: url, ext: "pdf", suffix: L("pages"))
                    guard copy.write(to: out) else { throw ToolError.failed(L("Failed to write the PDF.")) }
                    return out
                }
            },
            Tool(id: "pdf.blank", title: "Remove blank pages", subtitle: "Drops nearly white pages",
                 symbol: "doc.badge.minus", category: .pdf, inputs: [.pdf],
                 keywords: ["blanc", "vide", "blank", "pages", "supprimer", "scan"]) { inputs, ctx in
                try inputs.map { url in
                    let document = try PDFTools.open(url)
                    let copy = PDFDocument()
                    var removed = 0
                    for i in 0..<document.pageCount {
                        guard let page = document.page(at: i) else { continue }
                        if PageList.isBlank(page) { removed += 1 } else { copy.insert(page, at: copy.pageCount) }
                        ctx.progress(Double(i + 1) / Double(document.pageCount))
                    }
                    guard removed > 0 else { throw ToolError.failed(L("No blank pages.")) }
                    guard copy.pageCount > 0 else { throw ToolError.failed(L("Every page is blank.")) }
                    let out = ctx.output(for: url, ext: "pdf", suffix: L("trimmed"))
                    guard copy.write(to: out) else { throw ToolError.failed(L("Failed to write the PDF.")) }
                    return out
                }
            },
            Tool(id: "pdf.gray", title: "Grayscale PDF", subtitle: "Every page in black and white",
                 symbol: "circle.lefthalf.filled", category: .pdf, inputs: [.pdf],
                 keywords: ["gris", "noir", "blanc", "grayscale", "impression", "print"]) { inputs, ctx in
                try inputs.map { url in
                    let document = try PDFTools.open(url)
                    let copy = PDFDocument()
                    for i in 0..<document.pageCount {
                        guard let page = document.page(at: i), let image = PDFCrop.render(page, scale: 2) else { continue }
                        let filter = CIFilter.colorControls()
                        filter.inputImage = CIImage(cgImage: image)
                        filter.saturation = 0
                        guard let pageImage = PDFPage(image: NSImage(cgImage: try ImageIOHelpers.render(filter.outputImage!), size: page.bounds(for: .cropBox).size)) else { continue }
                        copy.insert(pageImage, at: copy.pageCount)
                        ctx.progress(Double(i + 1) / Double(document.pageCount))
                    }
                    guard copy.pageCount > 0 else { throw ToolError.failed(L("Failed to render the image.")) }
                    let out = ctx.output(for: url, ext: "pdf", suffix: L("B&W"))
                    guard copy.write(to: out) else { throw ToolError.failed(L("Failed to write the PDF.")) }
                    return out
                }
            },
            Tool(id: "pdf.a4", title: "Fit on A4", subtitle: "Each page centered on A4",
                 symbol: "doc.plaintext", category: .pdf, inputs: [.pdf],
                 keywords: ["a4", "imprimer", "print", "page", "format", "redimensionner"]) { inputs, ctx in
                try inputs.map { url in
                    let out = ctx.output(for: url, ext: "pdf", suffix: "A4")
                    try PageList.fitA4(try PDFTools.open(url), to: out, progress: ctx.progress)
                    return out
                }
            },
            Tool(id: "pdf.sign", title: "Sign the PDF", subtitle: "Visible name, not a certificate",
                 symbol: "signature", category: .pdf, inputs: [.pdf],
                 keywords: ["signer", "signature", "paraphe", "sign"],
                 configure: { url in await TextPrompt.signature(url) }) { inputs, ctx in
                let name = ctx.parameters.text ?? ""
                guard !name.isEmpty else { throw ToolError.failed(L("No signature entered.")) }
                return try inputs.map { url in
                    let document = try PDFTools.open(url)
                    for i in 0..<document.pageCount {
                        guard let page = document.page(at: i) else { continue }
                        let bounds = page.bounds(for: .cropBox)
                        let box = CGRect(x: bounds.maxX - 190, y: bounds.minY + 28, width: 170, height: 44)
                        let note = PDFAnnotation(bounds: box, forType: .freeText, withProperties: nil)
                        note.contents = name
                        note.font = NSFont(name: "Snell Roundhand", size: 16) ?? .systemFont(ofSize: 14)
                        note.fontColor = .black
                        note.color = .clear
                        page.addAnnotation(note)
                    }
                    let out = ctx.output(for: url, ext: "pdf", suffix: L("signed"))
                    guard document.write(to: out) else { throw ToolError.failed(L("Failed to write the PDF.")) }
                    return out
                }
            },
            Tool(id: "pdf.images", title: "Extract images from PDF", subtitle: "Embedded pictures, not a render of the page",
                 symbol: "photo.stack", category: .pdf, inputs: [.pdf],
                 keywords: ["images", "photos", "extraire", "extract", "pdf"]) { inputs, ctx in
                try inputs.map { url in
                    let folder = try PDFTools.makeFolder(for: url, name: L("images"))
                    let count = try PDFImages.extract(url, to: folder)
                    guard count > 0 else { throw ToolError.failed(L("No images found in this PDF.")) }
                    return folder
                }
            },
        ]
    }

    // MARK: Documents

    private static var documents: [Tool] {
        [
            Tool(id: "doc.html.to.md", title: "HTML → Markdown", subtitle: "Headings, links, lists, emphasis",
                 symbol: "chevron.left.forwardslash.chevron.right", category: .document, inputs: [.html],
                 keywords: ["html", "markdown", "md", "convertir"]) { inputs, ctx in
                try inputs.map { url in
                    let markdown = HTMLMarkdown.convert(try String(contentsOf: url, encoding: .utf8))
                    guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolError.failed(L("No text detected.")) }
                    let out = ctx.output(for: url, ext: "md")
                    try markdown.write(to: out, atomically: true, encoding: .utf8)
                    return out
                }
            },
            Tool(id: "doc.images", title: "Extract images from Word", subtitle: "Pictures embedded in the DOCX",
                 symbol: "photo.stack", category: .document, inputs: [.docx],
                 keywords: ["images", "photos", "docx", "word", "extraire", "extract"]) { inputs, ctx in
                try inputs.map { url in
                    let unpacked = try PackedFile.unzip(url)
                    defer { try? FileManager.default.removeItem(at: unpacked) }
                    let pictures = PackedFile.files(under: unpacked) { $0.path.contains("/word/media/") && $0.contentType?.conforms(to: .image) == true }
                    guard !pictures.isEmpty else { throw ToolError.failed(L("No images in this document.")) }
                    let folder = try PDFTools.makeFolder(for: url, name: L("images"))
                    for (index, picture) in pictures.enumerated() {
                        let ext = picture.pathExtension.isEmpty ? "bin" : picture.pathExtension
                        try FileManager.default.copyItem(at: picture, to: folder.appendingPathComponent(String(format: "image-%02d.%@", index + 1, ext)))
                    }
                    return folder
                }
            },
            Tool(id: "ai.translate", title: "Translate", subtitle: "On-device, to the language you type",
                 symbol: "character.bubble", category: .intelligence,
                 inputs: [.plainText, .rtf, .html, .markdown, .docx, .doc, .odt, .pdf],
                 keywords: ["traduire", "translate", "langue", "language", "anglais", "français"],
                 configure: { url in await TextPrompt.language(url) }) { inputs, ctx in
                let code = (ctx.parameters.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard code.count >= 2 else { throw ToolError.failed(L("No language entered.")) }
                var outputs: [URL] = []
                for url in inputs {
                    let text: String
                    if url.contentType?.conforms(to: .pdf) == true {
                        text = try PDFTools.open(url).string ?? ""
                    } else {
                        text = try await DocumentTools.load(url).string
                    }
                    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolError.failed(L("No text detected.")) }
                    let out = ctx.output(for: url, ext: "txt", suffix: code)
                    try await OnDeviceTranslator.translate(text, to: code).write(to: out, atomically: true, encoding: .utf8)
                    outputs.append(out)
                }
                return outputs
            },
            Tool(id: "ai.classify", title: "Classify image", subtitle: "What is in the photo → .txt",
                 symbol: "eye", category: .intelligence, inputs: [.image],
                 keywords: ["classifier", "décrire", "describe", "reconnaître", "vision", "contenu"]) { inputs, ctx in
                try inputs.map { url in
                    let request = VNClassifyImageRequest()
                    try VNImageRequestHandler(cgImage: try ImageIOHelpers.load(url, maxPixelSize: 1024)).perform([request])
                    let ranked = request.results ?? []
                    let lines = (ranked.filter { $0.confidence >= 0.01 }.isEmpty ? Array(ranked.prefix(5)) : ranked.filter { $0.confidence >= 0.01 })
                        .prefix(12)
                        .map { String(format: "%@  %.0f%%", $0.identifier, $0.confidence * 100) }
                    guard !lines.isEmpty else { throw ToolError.failed(L("Nothing recognized.")) }
                    let out = ctx.output(for: url, ext: "txt", suffix: L("labels"))
                    try lines.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
                    return out
                }
            },
        ]
    }

    // MARK: Images

    private static var images: [Tool] {
        [
            Tool(id: "image.contact", title: "Image contact sheet", subtitle: "Every picture on one JPEG",
                 symbol: "square.grid.3x3", category: .image, inputs: [.image],
                 keywords: ["planche", "contact", "grille", "sheet", "miniatures"],
                 combinesInputs: true, minimumInputs: 2) { inputs, ctx in
                let frames = try inputs.prefix(36).map { try ImageIOHelpers.load($0, maxPixelSize: 480) }
                let out = ctx.output(for: inputs[0], ext: "jpg", suffix: L("contact sheet"))
                try ImageIOHelpers.write(try ContactGrid.make(frames), to: out, type: .jpeg, quality: 0.88)
                return [out]
            },
            Tool(id: "image.border", title: "Add a white border", subtitle: "Even padding around the picture",
                 symbol: "square.dashed", category: .image, inputs: [.image],
                 keywords: ["bordure", "cadre", "marge", "padding", "border", "blanc"]) { inputs, ctx in
                try inputs.map { url in
                    let image = try ImageIOHelpers.load(url)
                    let pad = max(8, min(image.width, image.height) / 25)
                    guard let canvas = ImageIOHelpers.context(width: image.width + pad * 2, height: image.height + pad * 2) else {
                        throw ToolError.failed(L("Failed to render the image."))
                    }
                    canvas.setFillColor(.white)
                    canvas.fill(CGRect(x: 0, y: 0, width: image.width + pad * 2, height: image.height + pad * 2))
                    canvas.draw(image, in: CGRect(x: pad, y: pad, width: image.width, height: image.height))
                    guard let result = canvas.makeImage() else { throw ToolError.failed(L("Failed to render the image.")) }
                    let (type, ext) = ImageIOHelpers.sameFormat(for: url)
                    let out = ctx.output(for: url, ext: ext, suffix: L("border"))
                    try ImageIOHelpers.write(result, to: out, type: type, quality: 0.92)
                    return out
                }
            },
            Tool(id: "image.dpi", title: "Set 300 DPI", subtitle: "For print, same pixels",
                 symbol: "ruler", category: .image, inputs: [.image],
                 keywords: ["dpi", "ppp", "impression", "print", "résolution", "300"]) { inputs, ctx in
                try inputs.map { url in
                    let image = try ImageIOHelpers.load(url)
                    let (type, ext) = ImageIOHelpers.sameFormat(for: url)
                    let out = ctx.output(for: url, ext: ext, suffix: "300dpi")
                    try ImageIOHelpers.write(image, to: out, type: type, quality: 0.92, dpi: 300)
                    return out
                }
            },
            Tool(id: "image.enhance", title: "Auto enhance", subtitle: "Exposure, contrast and color, on device",
                 symbol: "wand.and.stars", category: .image, inputs: [.image],
                 keywords: ["améliorer", "enhance", "auto", "contraste", "expo", "couleur"]) { inputs, ctx in
                try inputs.map { url in
                    var image = CIImage(cgImage: try ImageIOHelpers.load(url))
                    for filter in image.autoAdjustmentFilters(options: [.enhance: true, .redEye: false]) {
                        filter.setValue(image, forKey: kCIInputImageKey)
                        image = (filter.outputImage ?? image).cropped(to: image.extent)
                    }
                    let (type, ext) = ImageIOHelpers.sameFormat(for: url)
                    let out = ctx.output(for: url, ext: ext, suffix: L("enhanced"))
                    try ImageIOHelpers.write(try ImageIOHelpers.render(image), to: out, type: type, quality: 0.92)
                    return out
                }
            },
            Tool(id: "image.deskew", title: "Straighten a document", subtitle: "Finds the page and flattens it",
                 symbol: "doc.viewfinder", category: .image, inputs: [.image],
                 keywords: ["redresser", "deskew", "perspective", "scan", "document"]) { inputs, ctx in
                try inputs.map { url in
                    let image = try ImageIOHelpers.load(url, maxPixelSize: 2000)
                    let request = VNDetectRectanglesRequest()
                    request.maximumObservations = 1
                    request.minimumConfidence = 0.5
                    request.minimumAspectRatio = 0.2
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    guard let found = request.results?.first else { throw ToolError.failed(L("No document detected.")) }
                    let ci = CIImage(cgImage: image)
                    let filter = CIFilter.perspectiveCorrection()
                    filter.inputImage = ci
                    let width = ci.extent.width, height = ci.extent.height
                    func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * width, y: p.y * height) }
                    filter.topLeft = point(found.topLeft)
                    filter.topRight = point(found.topRight)
                    filter.bottomLeft = point(found.bottomLeft)
                    filter.bottomRight = point(found.bottomRight)
                    guard let output = filter.outputImage else { throw ToolError.failed(L("Failed to render the image.")) }
                    let out = ctx.output(for: url, ext: "png", suffix: L("straightened"))
                    try ImageIOHelpers.write(try ImageIOHelpers.render(output), to: out, type: .png)
                    return out
                }
            },
            Tool(id: "image.live", title: "Split a Live Photo", subtitle: "Still JPEG, plus the movie beside it",
                 symbol: "livephoto", category: .image, inputs: [UTType("public.heic") ?? .heic],
                 keywords: ["live photo", "heic", "mov", "séparer", "photo"]) { inputs, ctx in
                try inputs.flatMap { url -> [URL] in
                    let still = ctx.output(for: url, ext: "jpg")
                    try ImageIOHelpers.write(try ImageIOHelpers.load(url), to: still, type: .jpeg, quality: 0.92)
                    var outputs = [still]
                    let movie = url.deletingPathExtension().appendingPathExtension("mov")
                    if FileManager.default.fileExists(atPath: movie.path) {
                        let copy = ctx.output(for: url, ext: "mov")
                        try FileManager.default.copyItem(at: movie, to: copy)
                        outputs.append(copy)
                    }
                    return outputs
                }
            },
            Tool(id: "image.depth", title: "Extract depth map", subtitle: "Portrait HEIC disparity → PNG",
                 symbol: "square.3.layers.3d.down.right", category: .image, inputs: [UTType("public.heic") ?? .heic],
                 keywords: ["profondeur", "depth", "portrait", "disparity", "heic"]) { inputs, ctx in
                try inputs.map { url in
                    let disparity = CIImage(contentsOf: url, options: [.auxiliaryDisparity: true])
                    let depth = disparity ?? CIImage(contentsOf: url, options: [.auxiliaryDepth: true])
                    guard let depth, depth.extent.width > 1, depth.extent.height > 1 else {
                        throw ToolError.failed(L("No depth map in this photo."))
                    }
                    let out = ctx.output(for: url, ext: "png", suffix: L("depth"))
                    try ImageIOHelpers.write(try ImageIOHelpers.render(depth), to: out, type: .png)
                    return out
                }
            },
            Tool(id: "image.gif.fast", title: "Animated GIF, 8 fps", subtitle: "Shorter delay than the default GIF",
                 symbol: "play.square.stack", category: .image, inputs: [.image],
                 keywords: ["gif", "fps", "animation", "rapide"],
                 combinesInputs: true, minimumInputs: 2) { inputs, ctx in
                let frames = try inputs.map { try ImageIOHelpers.load($0, maxPixelSize: 640) }
                let out = ctx.output(for: inputs[0], ext: "gif", suffix: "8fps")
                try ImageIOHelpers.writeMulti(frames, to: out, type: .gif, frameDelay: 1 / 8)
                return [out]
            },
        ]
    }

    // MARK: Audio

    private static var audio: [Tool] {
        [
            Tool(id: "audio.wave", title: "Draw a waveform", subtitle: "Peaks of the file → PNG",
                 symbol: "waveform.path", category: .audio, inputs: [.audio],
                 keywords: ["waveform", "forme", "onde", "aperçu", "png"]) { inputs, ctx in
                try inputs.map { url in
                    let out = ctx.output(for: url, ext: "png", suffix: L("waveform"))
                    try ImageIOHelpers.write(try Waveform.draw(url), to: out, type: .png)
                    return out
                }
            },
            Tool(id: "audio.fade", title: "Fade in and out", subtitle: "1.5 s at each end → M4A",
                 symbol: "waveform.path.ecg", category: .audio, inputs: [.audio],
                 keywords: ["fondu", "fade", "entrée", "sortie", "volume"]) { inputs, ctx in
                try inputs.map { url in
                    let out = ctx.output(for: url, ext: "m4a", suffix: L("fade"))
                    let tmp = try AudioShape.fade(url, seconds: 1.5, progress: ctx.progress)
                    defer { try? FileManager.default.removeItem(at: tmp) }
                    try AudioTools.transcode(tmp, to: out, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVEncoderBitRateKey: 192_000]) { _ in }
                    return out
                }
            },
            Tool(id: "audio.silence", title: "Cut silence", subtitle: "Drops pauses longer than 0.35 s → M4A",
                 symbol: "waveform.slash", category: .audio, inputs: [.audio],
                 keywords: ["silence", "pause", "couper", "podcast", "trim"]) { inputs, ctx in
                try inputs.map { url in
                    let out = ctx.output(for: url, ext: "m4a", suffix: L("trimmed"))
                    let tmp = try AudioShape.dropSilence(url, progress: ctx.progress)
                    defer { try? FileManager.default.removeItem(at: tmp) }
                    try AudioTools.transcode(tmp, to: out, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVEncoderBitRateKey: 192_000]) { _ in }
                    return out
                }
            },
            Tool(id: "audio.voice", title: "Isolate the voice", subtitle: "Cuts rumble and hiss, keeps the voice band → M4A",
                 symbol: "person.wave.2", category: .audio, inputs: [.audio],
                 keywords: ["voix", "voice", "isoler", "isolate", "bruit", "podcast"]) { inputs, ctx in
                try inputs.map { url in
                    let out = ctx.output(for: url, ext: "m4a", suffix: L("voice"))
                    let tmp = try AudioShape.voiceBand(url, progress: ctx.progress)
                    defer { try? FileManager.default.removeItem(at: tmp) }
                    try AudioTools.transcode(tmp, to: out, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVEncoderBitRateKey: 160_000]) { _ in }
                    return out
                }
            },
        ]
    }

    // MARK: Vidéo

    private static var video: [Tool] {
        [
            Tool(id: "video.letterbox", title: "Letterbox to 16:9", subtitle: "Black bars, no upscale",
                 symbol: "rectangle.arrowtriangle.2.inward", category: .video, inputs: [.movie],
                 keywords: ["letterbox", "16:9", "bandes", "noir", "cadre"]) { inputs, ctx in
                try await inputs.asyncMap { url in
                    let out = ctx.output(for: url, ext: "mp4", suffix: "16x9")
                    try await VideoFrame.export(url, to: out, mode: .letterbox, progress: ctx.progress)
                    return out
                }
            },
            Tool(id: "video.square", title: "Crop video to square", subtitle: "Centered, for profile and feeds",
                 symbol: "crop", category: .video, inputs: [.movie],
                 keywords: ["carré", "square", "crop", "rogner", "instagram"]) { inputs, ctx in
                try await inputs.asyncMap { url in
                    let out = ctx.output(for: url, ext: "mp4", suffix: L("square"))
                    try await VideoFrame.export(url, to: out, mode: .square, progress: ctx.progress)
                    return out
                }
            },
            Tool(id: "video.burn", title: "Burn in subtitles", subtitle: "Select a video and an .srt or .vtt",
                 symbol: "captions.bubble", category: .video, inputs: [.movie], inputExtensions: ["srt", "vtt"],
                 keywords: ["sous-titres", "incruster", "burn", "srt", "vtt", "captions"],
                 combinesInputs: true, minimumInputs: 2) { inputs, ctx in
                let subtitles = inputs.first { ["srt", "vtt"].contains($0.pathExtension.lowercased()) }
                let movie = inputs.first { $0 != subtitles && ($0.contentType?.conforms(to: .movie) == true) }
                guard let movie, let subtitles else { throw ToolError.unsupported(L("Select a video and a subtitle file.")) }
                let cues = Subtitles.parse(try String(contentsOf: subtitles, encoding: .utf8))
                guard !cues.isEmpty else { throw ToolError.failed(L("No subtitles found.")) }
                let out = ctx.output(for: movie, ext: "mp4", suffix: L("subtitled"))
                try await VideoFrame.export(movie, to: out, mode: .burn(cues), progress: ctx.progress)
                return [out]
            },
            Tool(id: "video.gif.15", title: "GIF, 15 fps", subtitle: "Smoother, 12 s max, 640 px",
                 symbol: "play.square.stack", category: .video, inputs: [.movie],
                 keywords: ["gif", "fps", "15", "animation"]) { inputs, ctx in
                try await inputs.asyncMap { url in
                    let out = ctx.output(for: url, ext: "gif", suffix: "15fps")
                    try await VideoTools.makeGIF(url, to: out, fps: 15, maxSide: 640, maxSeconds: 12, progress: ctx.progress)
                    return out
                }
            },
            Tool(id: "video.gif.tiny", title: "GIF, small", subtitle: "8 fps, 320 px, 15 s max",
                 symbol: "play.square.stack", category: .video, inputs: [.movie],
                 keywords: ["gif", "petit", "léger", "fps"]) { inputs, ctx in
                try await inputs.asyncMap { url in
                    let out = ctx.output(for: url, ext: "gif", suffix: L("small"))
                    try await VideoTools.makeGIF(url, to: out, fps: 8, maxSide: 320, maxSeconds: 15, progress: ctx.progress)
                    return out
                }
            },
        ]
    }

    // MARK: Données, 3D, archives

    private static var data: [Tool] {
        var tools = [
            Tool(id: "data.base64.decode", title: "Decode Base64", subtitle: "Text → the original bytes",
                 symbol: "number.square", category: .data, inputs: [.plainText], inputExtensions: ["b64", "base64"],
                 keywords: ["base64", "décoder", "decode"]) { inputs, ctx in
                try inputs.map { url in
                    let cleaned = try String(contentsOf: url, encoding: .utf8).components(separatedBy: .whitespacesAndNewlines).joined()
                    guard let data = Data(base64Encoded: cleaned), !data.isEmpty else { throw ToolError.failed(L("This is not valid Base64.")) }
                    let out = ctx.output(for: url, ext: PackedFile.sniff(data))
                    try data.write(to: out)
                    return out
                }
            },
            Tool(id: "data.info", title: "Show file info", subtitle: "Size, duration, pixels, tracks → .txt",
                 symbol: "info.circle", category: .data, inputs: [.image, .movie, .audio, .pdf],
                 keywords: ["info", "durée", "codec", "fps", "bitrate", "taille", "métadonnées"]) { inputs, ctx in
                var outputs: [URL] = []
                for url in inputs {
                    let out = ctx.output(for: url, ext: "txt", suffix: "info")
                    try await FileFacts.describe(url).write(to: out, atomically: true, encoding: .utf8)
                    outputs.append(out)
                }
                return outputs
            },
            Tool(id: "data.numbers.csv", title: "Numbers → CSV", subtitle: "Spreadsheets that store a CSV inside",
                 symbol: "tablecells", category: .data, inputs: [], inputExtensions: ["numbers"],
                 keywords: ["numbers", "csv", "tableur", "apple"]) { inputs, ctx in
                try inputs.map { url in
                    let unpacked = try PackedFile.unzip(url)
                    defer { try? FileManager.default.removeItem(at: unpacked) }
                    let sheets = PackedFile.files(under: unpacked) { $0.pathExtension.lowercased() == "csv" }
                    guard !sheets.isEmpty else {
                        throw ToolError.unsupported(L("This Numbers file uses Apple's private format. Export it as CSV from Numbers."))
                    }
                    if sheets.count == 1 {
                        let out = ctx.output(for: url, ext: "csv")
                        try FileManager.default.copyItem(at: sheets[0], to: out)
                        return out
                    }
                    let folder = try PDFTools.makeFolder(for: url, name: "CSV")
                    for sheet in sheets {
                        try FileManager.default.copyItem(at: sheet, to: folder.appendingPathComponent(sheet.lastPathComponent))
                    }
                    return folder
                }
            },
            Tool(id: "archive.images.jpg", title: "Unzip images to JPEG", subtitle: "Extract a ZIP, then convert every picture",
                 symbol: "photo.on.rectangle.angled", category: .archive, inputs: [.zip],
                 keywords: ["zip", "images", "jpeg", "jpg", "extraire", "convertir", "pipeline"]) { inputs, ctx in
                try inputs.map { url in
                    let unpacked = try PackedFile.unzip(url)
                    defer { try? FileManager.default.removeItem(at: unpacked) }
                    let pictures = PackedFile.files(under: unpacked) { $0.contentType?.conforms(to: .image) == true }
                    guard !pictures.isEmpty else { throw ToolError.failed(L("No images in this document.")) }
                    let folder = try PDFTools.makeFolder(for: url, name: "JPEG")
                    for (index, picture) in pictures.enumerated() {
                        try ImageIOHelpers.write(try ImageIOHelpers.load(picture), to: folder.appendingPathComponent(String(format: "image-%02d.jpg", index + 1)), type: .jpeg, quality: 0.88)
                        ctx.progress(Double(index + 1) / Double(pictures.count))
                    }
                    return folder
                }
            },
            Tool(id: "3d.gltf.obj", title: "glTF → OBJ", subtitle: "When this Mac can read glTF",
                 symbol: "cube.transparent", category: .model, inputs: [], inputExtensions: ["gltf", "glb"],
                 keywords: ["gltf", "glb", "3d", "obj"]) { inputs, ctx in
                try inputs.map { url in
                    let ext = url.pathExtension.lowercased()
                    guard MDLAsset.canImportFileExtension(ext) else { throw ToolError.unsupported(L("This Mac cannot read glTF.")) }
                    let asset = MDLAsset(url: url)
                    guard asset.count > 0 else { throw ToolError.unreadable(url) }
                    let outExt = MDLAsset.canExportFileExtension("obj") ? "obj" : "usdz"
                    let out = ctx.output(for: url, ext: outExt)
                    try asset.export(to: out)
                    return out
                }
            },
        ]
        return tools
    }
}

// MARK: - Pages PDF

private enum PageList {
    static func indexes(_ spec: String, count: Int) throws -> [Int] {
        let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError.failed(L("No pages entered.")) }
        var set = IndexSet()
        for raw in trimmed.split(separator: ",") {
            let piece = raw.trimmingCharacters(in: .whitespaces)
            let bits = piece.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            if bits.count == 2 {
                guard let start = bits[0].isEmpty ? 1 : Int(bits[0]), let end = bits[1].isEmpty ? count : Int(bits[1]), start >= 1, end >= start else { continue }
                let upper = min(end, count)
                if start <= upper { set.insert(integersIn: (start - 1)..<upper) }
            } else if let number = Int(piece), number >= 1, number <= count {
                set.insert(number - 1)
            }
        }
        let pages = set.sorted()
        guard !pages.isEmpty else { throw ToolError.failed(L("No page in that range.")) }
        return pages
    }

    static func isBlank(_ page: PDFPage) -> Bool {
        guard let image = PDFCrop.render(page, scale: 0.2),
              let canvas = ImageIOHelpers.context(width: image.width, height: image.height),
              let data = canvas.data else { return false }
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: canvas.bytesPerRow * image.height)
        var white = 0, total = 0
        for y in stride(from: 0, to: image.height, by: 3) {
            for x in stride(from: 0, to: image.width, by: 3) {
                let i = y * canvas.bytesPerRow + x * 4
                total += 1
                if pixels[i] > 248, pixels[i + 1] > 248, pixels[i + 2] > 248 { white += 1 }
            }
        }
        return total > 0 && Double(white) / Double(total) > 0.985
    }

    static func fitA4(_ document: PDFDocument, to out: URL, progress: (Double) -> Void) throws {
        let dest = PDFDocument()
        let paper = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            let bounds = page.bounds(for: .cropBox)
            let size = page.rotation % 180 == 0 ? bounds.size : CGSize(width: bounds.height, height: bounds.width)
            let data = NSMutableData()
            var box = paper
            guard let consumer = CGDataConsumer(data: data as CFMutableData), let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else {
                throw ToolError.failed(L("Failed to create the PDF."))
            }
            pdf.beginPDFPage(nil)
            let scale = min(paper.width / max(size.width, 1), paper.height / max(size.height, 1))
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            pdf.translateBy(x: (paper.width - fitted.width) / 2, y: (paper.height - fitted.height) / 2)
            pdf.scaleBy(x: scale, y: scale)
            page.draw(with: .cropBox, to: pdf)
            pdf.endPDFPage()
            pdf.closePDF()
            if let piece = PDFDocument(data: data as Data), let fittedPage = piece.page(at: 0) {
                dest.insert(fittedPage, at: dest.pageCount)
            }
            progress(Double(i + 1) / Double(max(document.pageCount, 1)))
        }
        guard dest.pageCount > 0, dest.write(to: out) else { throw ToolError.failed(L("Failed to write the PDF.")) }
    }
}

// MARK: - Images embarquées

private enum PDFImages {
    final class Box { var files: [(Data, String)] = [] }

    static func extract(_ url: URL, to folder: URL) throws -> Int {
        guard let document = CGPDFDocument(url as CFURL) else { throw ToolError.unreadable(url) }
        guard document.numberOfPages > 0 else { return 0 }
        let box = Box()
        for index in 1...document.numberOfPages {
            guard let page = document.page(at: index), let pageDict = page.dictionary else { continue }
            var resources: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(pageDict, "Resources", &resources), let resources else { continue }
            var xobject: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(resources, "XObject", &xobject), let xobject else { continue }
            let info = Unmanaged.passUnretained(box).toOpaque()
            CGPDFDictionaryApplyFunction(xobject, { _, object, info in
                guard let info else { return }
                let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
                var stream: CGPDFStreamRef?
                guard withUnsafeMutablePointer(to: &stream, { CGPDFObjectGetValue(object, .stream, $0) }), let stream else { return }
                guard let streamDict = CGPDFStreamGetDictionary(stream) else { return }
                var subtype: UnsafePointer<Int8>?
                if CGPDFDictionaryGetName(streamDict, "Subtype", &subtype), let subtype, String(cString: subtype) != "Image" { return }
                var format = CGPDFDataFormat.raw
                guard let data = CGPDFStreamCopyData(stream, &format) as Data?, data.count > 32 else { return }
                let ext: String
                switch format {
                case .jpegEncoded: ext = "jpg"
                case .JPEG2000: ext = "jp2"
                default:
                    if data.starts(with: [0xFF, 0xD8]) { ext = "jpg" }
                    else if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { ext = "png" }
                    else { return }
                }
                box.files.append((data, ext))
            }, info)
        }
        for (index, file) in box.files.enumerated() {
            try file.0.write(to: folder.appendingPathComponent(String(format: "image-%02d.%@", index + 1, file.1)))
        }
        return box.files.count
    }
}

private enum HTMLMarkdown {
    static func convert(_ html: String) -> String {
        var text = replacing(html, "(?is)<script\\b[^>]*>.*?</script>", "")
        text = replacing(text, "(?is)<style\\b[^>]*>.*?</style>", "")
        text = replacing(text, "(?is)<!--.*?-->", "")
        text = replacing(text, "(?is)<h1\\b[^>]*>(.*?)</h1>", "\n# $1\n\n")
        text = replacing(text, "(?is)<h2\\b[^>]*>(.*?)</h2>", "\n## $1\n\n")
        text = replacing(text, "(?is)<h3\\b[^>]*>(.*?)</h3>", "\n### $1\n\n")
        text = replacing(text, "(?is)<a\\b[^>]*href=[\"']([^\"']+)[\"'][^>]*>(.*?)</a>", "[$2]($1)")
        text = replacing(text, "(?is)<(strong|b)\\b[^>]*>(.*?)</\\1>", "**$2**")
        text = replacing(text, "(?is)<(em|i)\\b[^>]*>(.*?)</\\1>", "*$2*")
        text = replacing(text, "(?is)<code\\b[^>]*>(.*?)</code>", "`$1`")
        text = replacing(text, "(?is)<li\\b[^>]*>(.*?)</li>", "\n- $1")
        text = replacing(text, "(?is)<br\\s*/?>", "\n")
        text = replacing(text, "(?is)</p>", "\n\n")
        text = replacing(text, "(?is)<[^>]+>", "")
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
        text = replacing(text, "[ \\t]+\\n", "\n")
        text = replacing(text, "\\n{3,}", "\n\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    private static func replacing(_ text: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}

private enum PackedFile {
    static func unzip(_ url: URL) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cd-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Shell.run("/usr/bin/ditto", ["-x", "-k", url.path, folder.path])
        return folder
    }

    static func files(under folder: URL, matching: (URL) -> Bool) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter { url in
            (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true && matching(url)
        }
    }

    static func sniff(_ data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.starts(with: [0xFF, 0xD8]) { return "jpg" }
        if data.starts(with: [0x25, 0x50, 0x44, 0x46]) { return "pdf" }
        if data.starts(with: [0x47, 0x49, 0x46]) { return "gif" }
        if data.starts(with: [0x52, 0x49, 0x46, 0x46]) { return "wav" }
        if data.starts(with: [0x7B]) || data.starts(with: [0x5B]) { return "json" }
        return "bin"
    }
}

private enum ContactGrid {
    static func make(_ frames: [CGImage]) throws -> CGImage {
        guard let first = frames.first else { throw ToolError.failed(L("Failed to render the image.")) }
        let columns = max(1, Int(Double(frames.count).squareRoot().rounded(.up)))
        let rows = Int((Double(frames.count) / Double(columns)).rounded(.up))
        let gap = 8
        let cellW = first.width, cellH = first.height
        let width = columns * cellW + (columns + 1) * gap
        let height = rows * cellH + (rows + 1) * gap
        guard let sheet = ImageIOHelpers.context(width: width, height: height) else { throw ToolError.failed(L("Failed to render the image.")) }
        sheet.setFillColor(CGColor(gray: 0.1, alpha: 1))
        sheet.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, frame) in frames.enumerated() {
            let column = index % columns
            let row = index / columns
            let x = gap + column * (cellW + gap)
            let y = height - (row + 1) * (cellH + gap)
            let scale = min(CGFloat(cellW) / CGFloat(frame.width), CGFloat(cellH) / CGFloat(frame.height))
            let w = CGFloat(frame.width) * scale, h = CGFloat(frame.height) * scale
            sheet.draw(frame, in: CGRect(x: CGFloat(x) + (CGFloat(cellW) - w) / 2, y: CGFloat(y) + (CGFloat(cellH) - h) / 2, width: w, height: h))
        }
        guard let image = sheet.makeImage() else { throw ToolError.failed(L("Failed to render the image.")) }
        return image
    }
}

private enum OnDeviceTranslator {
    static func translate(_ text: String, to code: String) async throws -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2000)))
        let sourceCode = recognizer.dominantLanguage?.rawValue ?? "en"
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: code)
        if sourceCode.hasPrefix(code) || code.hasPrefix(sourceCode) { return text }
        let status = await LanguageAvailability().status(from: source, to: target)
        guard status == .installed else {
            throw ToolError.failed(L("Download the translation languages in System Settings › General › Language & Region, then try again."))
        }
        let chunk = String(text.prefix(4000))
        let session = TranslationSession(installedSource: source, target: target)
        return try await session.translate(chunk).targetText
    }
}

private enum FileFacts {
    static func describe(_ url: URL) async throws -> String {
        var lines = [url.lastPathComponent]
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            lines.append("Size: \(size) bytes")
        }
        if url.contentType?.conforms(to: .image) == true,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let width = props[kCGImagePropertyPixelWidth], let height = props[kCGImagePropertyPixelHeight] {
                lines.append("Pixels: \(width) × \(height)")
            }
            if let dpi = props[kCGImagePropertyDPIWidth] { lines.append("DPI: \(dpi)") }
        }
        if url.contentType?.conforms(to: .pdf) == true {
            lines.append("Pages: \(try PDFTools.open(url).pageCount)")
        }
        if url.contentType?.conforms(to: .movie) == true || url.contentType?.conforms(to: .audio) == true {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            if duration.isFinite, duration > 0 { lines.append(String(format: "Duration: %.2f s", duration)) }
            for kind in [AVMediaType.video, .audio] {
                for track in try await asset.loadTracks(withMediaType: kind) {
                    let size = try await track.load(.naturalSize)
                    let rate = try await track.load(.nominalFrameRate)
                    var line = "Track: \(kind.rawValue)"
                    if kind == .video, abs(size.width) > 1 { line += String(format: " %.0f×%.0f", abs(size.width), abs(size.height)) }
                    if kind == .video, rate > 0 { line += String(format: " %.2f fps", rate) }
                    lines.append(line)
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

// MARK: - Audio

private enum Waveform {
    static func draw(_ url: URL) throws -> CGImage {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let total = min(file.length, AVAudioFramePosition(format.sampleRate * 45))
        let columns = 900
        var peaks = [Float](repeating: 0, count: columns)
        let capacity: AVAudioFrameCount = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw ToolError.failed(L("Not enough memory.")) }
        let perColumn = max(1, Int(total) / columns)
        var seen = 0
        while file.framePosition < total {
            try file.read(into: buffer, frameCount: min(capacity, AVAudioFrameCount(total - file.framePosition)))
            let frames = Int(buffer.frameLength)
            if frames == 0 { break }
            let channels = Int(format.channelCount)
            let samples = buffer.floatChannelData!
            for i in 0..<frames {
                var peak: Float = 0
                for channel in 0..<channels { peak = max(peak, abs(samples[channel][i])) }
                let column = min(columns - 1, (seen + i) / perColumn)
                peaks[column] = max(peaks[column], peak)
            }
            seen += frames
        }
        guard let canvas = ImageIOHelpers.context(width: columns, height: 280) else { throw ToolError.failed(L("Failed to render the image.")) }
        canvas.setFillColor(CGColor(gray: 0.12, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: columns, height: 280))
        canvas.setFillColor(CGColor(red: 0.95, green: 0.55, blue: 0.2, alpha: 1))
        for (index, peak) in peaks.enumerated() {
            let h = max(1, CGFloat(peak) * 250)
            canvas.fill(CGRect(x: CGFloat(index), y: (280 - h) / 2, width: 1, height: h))
        }
        guard let image = canvas.makeImage() else { throw ToolError.failed(L("Failed to render the image.")) }
        return image
    }
}

private enum AudioShape {
    static func fade(_ url: URL, seconds: Double, progress: (Double) -> Void) throws -> URL {
        let input = try AVAudioFile(forReading: url)
        let format = input.processingFormat
        let total = input.length
        let fadeFrames = AVAudioFramePosition(seconds * format.sampleRate)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        let output = try AVAudioFile(forWriting: tmp, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let capacity: AVAudioFrameCount = 65536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw ToolError.failed(L("Not enough memory.")) }
        while input.framePosition < total {
            let position = input.framePosition
            try input.read(into: buffer, frameCount: min(capacity, AVAudioFrameCount(total - position)))
            let frames = Int(buffer.frameLength)
            if frames == 0 { break }
            let channels = buffer.floatChannelData!
            for channel in 0..<Int(format.channelCount) {
                let samples = channels[channel]
                for i in 0..<frames {
                    let at = position + AVAudioFramePosition(i)
                    var gain: Float = 1
                    if at < fadeFrames { gain = Float(at) / Float(max(fadeFrames, 1)) }
                    let tail = total - fadeFrames
                    if at > tail { gain = Float(max(0, total - at)) / Float(max(fadeFrames, 1)) }
                    samples[i] *= gain
                }
            }
            try output.write(from: buffer)
            progress(Double(input.framePosition) / Double(max(total, 1)))
        }
        return tmp
    }

    static func dropSilence(_ url: URL, progress: (Double) -> Void) throws -> URL {
        let input = try AVAudioFile(forReading: url)
        let format = input.processingFormat
        let total = input.length
        let minSilence = AVAudioFramePosition(0.35 * format.sampleRate)
        let pad = AVAudioFramePosition(0.05 * format.sampleRate)
        var regions: [(AVAudioFramePosition, AVAudioFramePosition)] = []
        var regionStart: AVAudioFramePosition = 0
        var silenceStart: AVAudioFramePosition?
        var sounding = false
        let capacity: AVAudioFrameCount = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw ToolError.failed(L("Not enough memory.")) }
        while input.framePosition < total {
            let position = input.framePosition
            try input.read(into: buffer, frameCount: min(capacity, AVAudioFrameCount(total - position)))
            let frames = Int(buffer.frameLength)
            if frames == 0 { break }
            var sum: Float = 0
            let channels = Int(format.channelCount)
            let samples = buffer.floatChannelData!
            for channel in 0..<channels {
                for i in 0..<frames { sum += samples[channel][i] * samples[channel][i] }
            }
            let rms = sqrt(sum / Float(max(frames * channels, 1)))
            if rms >= 0.008 {
                if !sounding { sounding = true; regionStart = max(0, position - pad) }
                silenceStart = nil
            } else if sounding {
                if silenceStart == nil { silenceStart = position }
                if position + AVAudioFramePosition(frames) - (silenceStart ?? position) >= minSilence {
                    regions.append((regionStart, (silenceStart ?? position) + pad))
                    sounding = false
                    silenceStart = nil
                }
            }
        }
        if sounding { regions.append((regionStart, total)) }
        guard !regions.isEmpty else { throw ToolError.failed(L("This file is silent.")) }
        input.framePosition = 0
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        let output = try AVAudioFile(forWriting: tmp, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        for (index, region) in regions.enumerated() {
            input.framePosition = region.0
            var left = region.1 - region.0
            while left > 0 {
                try input.read(into: buffer, frameCount: min(capacity, AVAudioFrameCount(left)))
                if buffer.frameLength == 0 { break }
                try output.write(from: buffer)
                left -= AVAudioFramePosition(buffer.frameLength)
            }
            progress(Double(index + 1) / Double(regions.count))
        }
        return tmp
    }

    static func voiceBand(_ url: URL, progress: (Double) -> Void) throws -> URL {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let eq = AVAudioUnitEQ(numberOfBands: 3)
        eq.bands[0].filterType = .lowShelf
        eq.bands[0].frequency = 140
        eq.bands[0].gain = -24
        eq.bands[1].filterType = .parametric
        eq.bands[1].frequency = 1800
        eq.bands[1].bandwidth = 1.4
        eq.bands[1].gain = 5
        eq.bands[2].filterType = .highShelf
        eq.bands[2].frequency = 6500
        eq.bands[2].gain = -14
        for band in eq.bands { band.bypass = false }
        engine.attach(player)
        engine.attach(eq)
        engine.connect(player, to: eq, format: format)
        engine.connect(eq, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start()
        player.scheduleFile(file, at: nil)
        player.play()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        let output = try AVAudioFile(forWriting: tmp, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else {
            throw ToolError.failed(L("Not enough memory."))
        }
        while engine.manualRenderingSampleTime < file.length {
            let frames = min(buffer.frameCapacity, AVAudioFrameCount(file.length - engine.manualRenderingSampleTime))
            let status = try engine.renderOffline(frames, to: buffer)
            if status == .success { try output.write(from: buffer) }
            else { break }
            progress(Double(engine.manualRenderingSampleTime) / Double(max(file.length, 1)))
        }
        engine.stop()
        return tmp
    }
}

// MARK: - Vidéo

private enum VideoFrame {
    enum Mode {
        case letterbox
        case square
        case burn([SpeechTools.Segment])
    }

    static func export(_ url: URL, to out: URL, mode: Mode, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: url)
        guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw ToolError.failed(L("This file has no video track.")) }
        let duration = try await asset.load(.duration)
        let natural = try await source.load(.naturalSize)
        let preferred = try await source.load(.preferredTransform)
        let oriented = natural.applying(preferred)
        let sourceWidth = abs(oriented.width), sourceHeight = abs(oriented.height)
        let (render, scale, tx, ty): (CGSize, CGFloat, CGFloat, CGFloat)
        switch mode {
        case .letterbox:
            var width = sourceWidth
            var height = width * 9 / 16
            if height < sourceHeight { height = sourceHeight; width = height * 16 / 9 }
            width = even(width); height = even(height)
            let fit = min(width / sourceWidth, height / sourceHeight)
            render = CGSize(width: width, height: height)
            scale = fit
            tx = (width - sourceWidth * fit) / 2
            ty = (height - sourceHeight * fit) / 2
        case .square:
            let side = even(min(sourceWidth, sourceHeight))
            let fit = max(side / sourceWidth, side / sourceHeight)
            render = CGSize(width: side, height: side)
            scale = fit
            tx = (side - sourceWidth * fit) / 2
            ty = (side - sourceHeight * fit) / 2
        case .burn:
            render = CGSize(width: even(sourceWidth), height: even(sourceHeight))
            scale = 1
            tx = 0
            ty = 0
        }
        let mix = AVMutableComposition()
        guard let video = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolError.failed(L("Failed to render the image."))
        }
        let range = CMTimeRange(start: .zero, duration: duration)
        try video.insertTimeRange(range, of: source, at: .zero)
        if let audio = try await asset.loadTracks(withMediaType: .audio).first,
           let copy = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try copy.insertTimeRange(range, of: audio, at: .zero)
        }
        let composition = AVMutableVideoComposition()
        composition.renderSize = render
        let fps = max(1, (try? await source.load(.nominalFrameRate)) ?? 30)
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(min(600, max(1, Int(fps.rounded())))))
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = range
        instruction.backgroundColor = CGColor(gray: 0, alpha: 1)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: video)
        var transform = preferred.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        transform = transform.concatenating(CGAffineTransform(translationX: tx, y: ty))
        if case .burn(let cues) = mode {
            // Le compositeur personnalisé reçoit les images brutes : la rotation se fait ici, pas dans l'instruction.
            layer.setTransform(.identity, at: .zero)
            SubtitleCompositor.configure(cues: cues, transform: preferred)
            composition.customVideoCompositorClass = SubtitleCompositor.self
        } else {
            layer.setTransform(transform, at: .zero)
        }
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]
        try await VideoTools.exportAsset(mix, preset: AVAssetExportPresetHighestQuality, to: out, type: .mp4, videoComposition: composition, progress: progress)
    }

    private static func even(_ value: CGFloat) -> CGFloat { max(2, (value / 2).rounded(.up) * 2) }

}

/// Incruste le texte dans chaque image. L'outil d'animation Core Animation de ce système rend une image blanche.
final class SubtitleCompositor: NSObject, AVVideoCompositing {
    private static let lock = NSLock()
    private static var cues: [SpeechTools.Segment] = []
    private static var transform = CGAffineTransform.identity
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    static func configure(cues: [SpeechTools.Segment], transform: CGAffineTransform) {
        lock.lock()
        self.cues = cues
        self.transform = transform
        lock.unlock()
    }

    var sourcePixelBufferAttributes: [String: Any]? = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]
    var requiredPixelBufferAttributesForRenderContext: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let trackID = request.sourceTrackIDs.first?.int32Value,
              let source = request.sourceFrame(byTrackID: trackID),
              let destination = request.renderContext.newPixelBuffer() else {
            request.finish(with: NSError(domain: "ConvertDock", code: 1))
            return
        }
        Self.lock.lock()
        let cues = Self.cues
        let transform = Self.transform
        Self.lock.unlock()
        var image = CIImage(cvPixelBuffer: source).transformed(by: transform)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let bounds = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(destination), height: CVPixelBufferGetHeight(destination))
        context.render(image, to: destination, bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
        let time = request.compositionTime.seconds
        if let cue = cues.first(where: { time >= $0.start && time < $0.end }) {
            draw(cue.text, on: destination)
        }
        request.finish(withComposedVideoFrame: destination)
    }

    func cancelAllPendingVideoCompositionRequests() {}

    private func draw(_ text: String, on buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        let fontSize = max(16, CGFloat(height) / 14)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: CGColor(gray: 1, alpha: 1),
        ]))
        let textWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let x = max(8, (CGFloat(width) - textWidth) / 2)
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.55))
        ctx.fill(CGRect(x: x - 8, y: 12, width: textWidth + 16, height: fontSize + 12))
        ctx.textPosition = CGPoint(x: x, y: 18)
        CTLineDraw(line, ctx)
    }
}
