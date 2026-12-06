<p align="center">
  <img src="docs/icon.png" width="128" alt="ConvertDock icon">
</p>

<h1 align="center">ConvertDock</h1>

<p align="center">
  <b>A native macOS file converter, built with Liquid Glass.</b><br>
  Drop a file on the icon → pick an action → done.<br>
  188 tools · 100% on-device · English & Français
</p>

<p align="center">
  <img src="docs/main-window.png" width="820" alt="ConvertDock main window">
</p>

<p align="center"><a href="#français">🇫🇷 Version française plus bas</a></p>

## How it works

- **Drop a file on the ConvertDock icon** (in the Dock or on your Desktop): a glass panel opens with **every conversion available** for that file.
- **Type to search** — it understands natural queries like `pdf to png`, `wav vers mp3`, `heic en jpg`, `mov → mp4`, `pdf2png`. When a format can't be produced (MKV, OGG…), it tells you why and offers the closest equivalent.
- Navigate with **↑ ↓**, run with **↩**, close with **Esc**.
- Or use the main window: drag & drop, search, category filters, job history.
- In Finder: right-click › **Services** › **Convert with ConvertDock**.
- **From Spotlight**: type `png to webp`, `vers mp3`, `remove background`… — ConvertDock's tools show up as results; pick one to choose a file and run it. **Search in App** opens your query directly in ConvertDock.

<p align="center">
  <img src="docs/quick-panel.png" width="400" alt="Quick panel">
  &nbsp;
  <img src="docs/before-after.png" width="400" alt="Before / after preview">
</p>

Everything runs **on your Mac** using Apple frameworks (Vision, Speech, Core Image, ImageIO, AVFoundation, AVKit, PDFKit, Model I/O, AppKit), plus two open-source encoders for MP3 and WebP. No file ever leaves your computer.

## Tools

| Category | Actions |
|---|---|
| ✨ **AI** | Remove background · Cut out and crop (sticker) · **Manual cutout** (magic wand, eraser, restore brush) · **PNG → SVG** in color or black & white · OCR (image → text) · **Transcribe audio/video to text** · **Generate subtitles (.srt)** · **Read text aloud to audio** · **Translate** · **Classify an image** · Blur faces · Upscale ×2 · Make a PDF searchable |
| 🖼️ **Images** | Convert to PNG, JPEG, HEIC, **WebP** (lossy or lossless), AVIF, TIFF, GIF, BMP, ICO, PSD, JPEG 2000, OpenEXR, TGA, KTX, DDS, PDF · macOS `.icns` icon · **Favicon pack** (ICO + PNG 16→512 + HTML + manifest) · SVG → PNG @1x/@2x/@3x · Shrink, resize · Compress · Black & white · Rotate · Flip · Strip EXIF/GPS · Combine into a PDF · Animated GIF · Extract GIF frames · Rotate left · Flip vertically · Crop to square · Invert colors · **Watermark** · Show EXIF metadata · **Color palette** (SVG + hex) · **QR code** (create from text/link, read QR and barcodes) · **Contact sheet** · White border · **300 DPI** · Auto enhance · Straighten a document · **Split a Live Photo** · Depth map · GIF at 8 fps |
| 🎬 **Video** | **Trim** · MP4 (H.264) · HEVC (H.265) · **ProRes 422 / 4444** · MOV · M4V · 1080p · 720p · 480p · Remove sound · Speed up ×2 / slow down ×0.5 · Rotate 90° (lossless) · Extract audio (M4A or MP3) · Video → GIF · Capture a frame · Extract all frames · **Compress for email (≤ 25 MB)** · **Join videos** · **Replace the soundtrack** · Contact sheet (16 thumbnails) · **Letterbox 16:9** · Crop to square · **Burn in subtitles** · GIF at 15 fps or small |
| 🎧 **Audio** | **Trim** · **MP3** (high-quality VBR or 320 kbps) · **iPhone ringtone (.m4r)** · M4A (AAC, also 256 / 96 kbps) · Opus · WAV · AIFF · CAF · FLAC · Apple Lossless · **Normalize volume** · Convert to mono · **Join audio files** · **Waveform** · Fade in and out · **Cut silence** · Isolate the voice |
| 📄 **Documents** | Markdown, RTF, DOCX, DOC, ODT, HTML, TXT, **EPUB** → PDF, Word, ODT, RTF, RTFD, HTML, Web Archive, TXT · Markdown → styled HTML · **HTML → Markdown** · Code → PDF · Word count · Subtitles SRT ⇄ WebVTT · **Extract images from Word** |
| 📕 **PDF** | PDF → PNG / JPEG / TXT / RTF / **Word (DOCX)** · Merge · Split pages · Compress · Rotate · **Add / remove a password** · **Number the pages** · **Watermark** · Reverse page order · **Keep a page range** · Remove blank pages · Grayscale · Fit on A4 · **Visible signature** · **Extract embedded images** |
| 🧊 **3D** | OBJ, STL, PLY, USD, USDZ, Alembic → **USDZ** (AR Quick Look), OBJ, STL (3D printing), PLY, USD · **glTF / GLB → OBJ** when this Mac can read glTF |
| `{}` **Data** | JSON ⇄ YAML · JSON ⇄ Plist · JSON ⇄ CSV · CSV → HTML / Markdown table · Plist binary ⇄ XML · Format / minify JSON · Base64 · **Decode Base64** · SHA-256 · MD5 · XML → JSON · CSV ⇄ TSV · **Excel (XLSX) → CSV** · **SQLite → CSV** · **Numbers → CSV** (when a CSV is stored inside) · Hex dump · **File info** |
| 🗜️ **Archives** | ZIP · **ZIP with password** · TAR.GZ · TAR.XZ · TAR.BZ2 · Apple Archive (.aar) · **Disk image (.dmg)** · Decompress (zip, **rar**, **7z**, tar, gz, bz2, xz, aar, **iso**, **dmg**, cab, lzh, cpio, xar/pkg, jar, ipa, apk, epub…) · **Unzip images to JPEG** |

> Still not supported: writing MKV, OGG, EPUB, XLSX. The smart search explains this and offers the closest format.

### Results you can check — and fix

Every tool that produces an image shows the result right away with a **before / after slider**. After a background removal, **Touch up** opens the manual cutout editor pre-filled with the automatic result. If no subject is detected at all, the editor opens by itself so you can click the background away with the magic wand.

### Trim audio & video

**Trim** opens macOS's native trimming UI (the one from QuickTime Player). MOV / MP4 / M4V are cut **without re-encoding** (instant and lossless); WAV / AIFF / CAF / FLAC are cut sample-accurately in their original format.

### PNG → SVG

The vectorizer quantizes colors (k-means), traces each color layer with Vision (`VNDetectContoursRequest`), simplifies the contours and smooths them into Bézier curves while keeping sharp corners. Great for logos, icons and flat illustrations.

## Install

Requires **macOS 26 (Tahoe) or later** and the developer tools (Xcode, or just `xcode-select --install`).

```bash
git clone https://github.com/sivelswhy/ConvertDock.git
cd ConvertDock
make install
```

`make install` builds a release app, installs it in `/Applications`, registers it with macOS (drop-on-icon, Finder service) and creates a **Desktop shortcut**. To skip the shortcut: `NO_DESKTOP_ALIAS=1 make install`.

```bash
make app     # build build/ConvertDock.app
make run     # build and launch
```

> The app is ad-hoc signed. If macOS refuses to open it after a download, right-click › Open.

## Command line

```bash
CD=/Applications/ConvertDock.app/Contents/MacOS/ConvertDock
$CD --list                                    # list tools and their identifiers
$CD --search "wav to mp3"                     # try the smart search
$CD --spotlight "png en webp"                 # query the app's Spotlight index
$CD --run ai.removebg photo.jpg               # remove background
$CD --run ai.vectorize.color logo.png         # PNG → SVG
$CD --run video.trim --trim 12.5 30 film.mov  # keep 12.5 s → 30 s
$CD --run pdf.merge a.pdf b.pdf c.pdf         # merge
$CD --run pdf.encrypt --text secret doc.pdf   # tools that ask for text (password, watermark)
```

## Settings

- Where to save results: next to the original (default), Downloads or Desktop
- Reveal in Finder when done, completion sound
- Auto-close the quick panel when done

## Localization

Source strings are English; translations live in `Resources/<lang>.lproj/Localizable.strings` (French included). The app follows the system language.

```bash
./Scripts/check-localization.sh   # lists keys missing from the French file
python3 Scripts/fr-translations.py  # regenerates fr.lproj/Localizable.strings
```

Search works in both languages whatever the UI language: French keywords (`détourer`, `compresser`, `vers`, `en`…) and English ones are all understood.

## Architecture

```
Sources/ConvertDock/
├── App/          AppKit lifecycle, menus, floating glass panel (NSGlassEffectView), CLI
├── Core/         Tool model, registry, smart search, job runner, output location
├── Converters/   One file per family: images, Vision, vectorizer, video, audio, trim, documents, PDF, data, archives
└── UI/           Liquid Glass SwiftUI views, before/after preview, cutout editor, trim editor
```

Adding a tool = adding a `Tool` (English title, SF Symbol, accepted types, keywords, `run` function) in one of the `Converters/` files, plus its French translation. It automatically shows up in search, the grid and the quick panel for compatible files.

> The project builds with Command Line Tools only: since `@State` is a macro in the macOS 27 SDK (whose plugin ships with Xcode), views use the `ViewState` alias that points straight at the property wrapper.

---

## Français

**ConvertDock** est un convertisseur de fichiers natif pour macOS, en Liquid Glass, entièrement traduit en français (l'app suit la langue du système).

- **Déposez un fichier sur l'icône** (Dock ou Bureau) : un panneau en verre propose toutes les conversions possibles.
- **Depuis Spotlight** : tapez « png en webp », « vers mp3 », « détourer »… les outils de ConvertDock apparaissent dans les résultats.
- **Recherche naturelle** : « pdf en png », « wav vers mp3 », « heic en jpg »… Si un format n'est pas disponible (MKV, OGG…), l'app l'explique et propose l'équivalent.
- **188 outils** : détourage automatique et manuel, PNG → SVG, OCR, transcription et sous-titres, lecture à voix haute, traduction, pack favicon, **MP3** et **WebP**, conversions d'images (bordure, 300 PPP, Live Photo), vidéo (ProRes, 16:9, sous-titres incrustés), audio (Opus, sonnerie iPhone, silence, forme d'onde), documents (dont EPUB, HTML → Markdown), PDF (mot de passe, plage de pages, pages blanches, A4, signature), 3D (USDZ, STL, OBJ, glTF), données (YAML, Excel → CSV, Base64, Numbers → CSV), archives (**RAR**, **7z**, ISO, DMG, ZIP avec mot de passe), QR codes, palette de couleurs, compression vidéo pour l'e-mail, **trim audio/vidéo**. Favoris, récents, et collage depuis le presse-papiers.
- **Aperçu avant/après** de chaque résultat image, et bouton **Retoucher** après un détourage.
- 100 % local, aucune dépendance.

Installation : `git clone https://github.com/sivelswhy/ConvertDock.git && cd ConvertDock && make install` (macOS 26 minimum).

## Third-party libraries

| Library | Used for | License |
|---|---|---|
| [libwebp](https://chromium.googlesource.com/webm/libwebp) via [libwebp-Xcode](https://github.com/SDWebImage/libwebp-Xcode) | WebP encoding | BSD 3-Clause |
| [LAME 3.100](https://lame.sourceforge.io) (vendored in `Sources/CLame`) | MP3 encoding | LGPL 2.0 — see `Sources/CLame/COPYING` |
| [7-Zip](https://www.7-zip.org) (official `7zz` binary, downloaded by `Scripts/build-app.sh`) | RAR and 7z extraction | LGPL 2.1 + unRAR restriction — see `7-Zip License.txt` in the app |

LAME's full source is included in this repository, so you can modify and rebuild it as the LGPL allows.

## License

ConvertDock is MIT-licensed. Bundled libraries keep their own licenses (see above).
