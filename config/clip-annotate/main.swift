// Clip Annotate: クリップボードの画像に枠・ハイライト・矢印・文字・番号・モザイクを
// 描き込み、結果をクリップボードへ戻すアプリ。
// 座標はすべて画像のピクセル単位（左上が原点）で持ち、画面表示と書き出しで同じ描画処理を使う。

import AppKit
import CoreImage

// MARK: - モデル

enum Tool: Int, CaseIterable {
    case select, rect, highlight, arrow, text, number, mosaic

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .rect: return "rectangle"
        case .highlight: return "highlighter"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .number: return "1.circle"
        case .mosaic: return "checkerboard.rectangle"
        }
    }

    var label: String {
        switch self {
        case .select: return "選択"
        case .rect: return "枠"
        case .highlight: return "ハイライト"
        case .arrow: return "矢印"
        case .text: return "文字"
        case .number: return "番号"
        case .mosaic: return "モザイク"
        }
    }

    var key: String {
        switch self {
        case .select: return "v"
        case .rect: return "r"
        case .highlight: return "h"
        case .arrow: return "a"
        case .text: return "t"
        case .number: return "n"
        case .mosaic: return "b"
        }
    }
}

let palette: [NSColor] = [
    NSColor(srgbRed: 0.93, green: 0.18, blue: 0.16, alpha: 1),  // 赤
    NSColor(srgbRed: 1.00, green: 0.84, blue: 0.04, alpha: 1),  // 黄
    NSColor(srgbRed: 0.04, green: 0.52, blue: 1.00, alpha: 1),  // 青
    NSColor(srgbRed: 0.13, green: 0.69, blue: 0.30, alpha: 1),  // 緑
    NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),
    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
]
let sizeMultipliers: [CGFloat] = [0.6, 1.0, 1.6]

extension NSColor {
    /// この色の上や縁に重ねても読める色（白か黒）
    var contrast: NSColor {
        let c = usingColorSpace(.sRGB) ?? self
        let l = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return l > 0.6 ? .black : .white
    }
}

func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

func distance(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y
    let len2 = dx * dx + dy * dy
    if len2 == 0 { return distance(p, a) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
    return distance(p, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
}

struct Annotation {
    var id = UUID()
    var kind: Tool
    var p1: CGPoint
    var p2: CGPoint
    var color: NSColor
    /// 線の太さ（画像のピクセル単位）。文字や番号の大きさもこれに比例させる
    var width: CGFloat
    var text = ""
    var number = 0

    var rect: CGRect {
        CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
    }
    var fontSize: CGFloat { width * 6 }
    var badgeRadius: CGFloat { width * 3 }
    /// 2点をドラッグして形を変えられるか
    var hasHandles: Bool { kind != .text && kind != .number }

    var font: NSFont { NSFont.boldSystemFont(ofSize: fontSize) }
    var textSize: CGSize {
        NSAttributedString(string: text.isEmpty ? " " : text, attributes: [.font: font]).size()
    }

    var bounds: CGRect {
        switch kind {
        case .text: return CGRect(origin: p1, size: textSize)
        case .number:
            return CGRect(x: p1.x - badgeRadius, y: p1.y - badgeRadius, width: badgeRadius * 2, height: badgeRadius * 2)
        case .arrow: return rect.insetBy(dx: -width * 2, dy: -width * 2)
        case .rect: return rect.insetBy(dx: -width / 2, dy: -width / 2)
        default: return rect
        }
    }

    func hit(_ p: CGPoint, tol: CGFloat) -> Bool {
        switch kind {
        case .arrow:
            return distance(p, toSegment: p1, p2) <= width * 1.5 + tol
        case .rect:
            // 枠の中にある別の注釈をクリックできるよう、線の上だけを当たりにする
            let d = width / 2 + tol
            return rect.insetBy(dx: -d, dy: -d).contains(p) && !rect.insetBy(dx: d, dy: d).contains(p)
        default:
            return bounds.insetBy(dx: -tol, dy: -tol).contains(p)
        }
    }

    /// 左上原点の座標系で描く。文字を描くので NSGraphicsContext.current も同じ ctx を指していること
    func draw(in ctx: CGContext, mosaic: CGImage?, imageHeight: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineJoin(.round)

        switch kind {
        case .select:
            break

        case .rect:
            let r = rect
            let corner = min(width, r.width / 2, r.height / 2)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.strokePath()

        case .highlight:
            // 乗算だと暗い背景のスクリーンショットで見えなくなるので、半透明で重ねる
            ctx.setFillColor(color.withAlphaComponent(0.35).cgColor)
            ctx.fill(rect)

        case .arrow:
            let len = distance(p1, p2)
            guard len > 0.5 else { return }
            let d = CGPoint(x: (p2.x - p1.x) / len, y: (p2.y - p1.y) / len)
            let n = CGPoint(x: -d.y, y: d.x)
            let head = min(width * 4.5, len * 0.7)
            let base = CGPoint(x: p2.x - d.x * head, y: p2.y - d.y * head)
            ctx.setStrokeColor(color.cgColor)
            ctx.setFillColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            ctx.move(to: p1)
            ctx.addLine(to: CGPoint(x: base.x + d.x * head * 0.2, y: base.y + d.y * head * 0.2))
            ctx.strokePath()
            let half = head * 0.55
            ctx.move(to: p2)
            ctx.addLine(to: CGPoint(x: base.x + n.x * half, y: base.y + n.y * half))
            ctx.addLine(to: CGPoint(x: base.x - n.x * half, y: base.y - n.y * half))
            ctx.closePath()
            ctx.fillPath()

        case .mosaic:
            ctx.clip(to: rect)
            if let mosaic {
                ctx.translateBy(x: 0, y: imageHeight)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(mosaic, in: CGRect(x: 0, y: 0, width: mosaic.width, height: mosaic.height))
            } else {
                ctx.setFillColor(NSColor.gray.cgColor)
                ctx.fill(rect)
            }

        case .text:
            // 背景に埋もれないよう、先に縁取りを描いてから中を塗る
            NSAttributedString(
                string: text,
                attributes: [.font: font, .strokeColor: color.contrast, .strokeWidth: 20.0]
            ).draw(at: p1)
            NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]).draw(at: p1)

        case .number:
            let circle = bounds
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: circle)
            ctx.setStrokeColor(color.contrast.cgColor)
            ctx.setLineWidth(width * 0.3)
            ctx.strokeEllipse(in: circle)
            let label = NSAttributedString(
                string: "\(number)",
                attributes: [
                    .font: NSFont.boldSystemFont(ofSize: badgeRadius * 1.25),
                    .foregroundColor: color.contrast,
                ])
            let size = label.size()
            label.draw(at: CGPoint(x: p1.x - size.width / 2, y: p1.y - size.height / 2))
        }
    }
}

// MARK: - 画像の読み書き

/// NSImage から一番解像度の高いビットマップと、その表示サイズ（ポイント）を取り出す
func bitmap(from image: NSImage) -> (CGImage, CGSize)? {
    let reps = image.representations.compactMap { $0 as? NSBitmapImageRep }
    if let best = reps.max(by: { $0.pixelsWide < $1.pixelsWide }), let cg = best.cgImage {
        return (cg, best.size)
    }
    var r = CGRect(origin: .zero, size: image.size)
    if let cg = image.cgImage(forProposedRect: &r, context: nil, hints: nil) {
        return (cg, image.size)
    }
    return nil
}

func imageFromPasteboard() -> NSImage? {
    let pb = NSPasteboard.general
    // Finder でコピーした画像ファイルはアイコンの画像も一緒に載るので、ファイルを先に見る
    let options: [NSPasteboard.ReadingOptionKey: Any] = [
        .urlReadingFileURLsOnly: true,
        .urlReadingContentsConformToTypes: ["public.image"],
    ]
    if let urls = pb.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
        let url = urls.first, let image = NSImage(contentsOf: url)
    {
        return image
    }
    if pb.availableType(from: [.png, .tiff]) != nil {
        return NSImage(pasteboard: pb)
    }
    return nil
}

func makeMosaic(_ image: CGImage, block: CGFloat) -> CGImage? {
    let input = CIImage(cgImage: image)
    guard let filter = CIFilter(name: "CIPixellate") else { return nil }
    filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
    filter.setValue(block, forKey: kCIInputScaleKey)
    filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
    guard let output = filter.outputImage else { return nil }
    return CIContext().createCGImage(output, from: input.extent)
}

// MARK: - キャンバス

final class CanvasView: NSView, NSTextFieldDelegate {
    private(set) var image: CGImage?
    private var pointSize = CGSize.zero
    private var mosaic: CGImage?

    private(set) var annotations: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var selectedID: UUID?

    private(set) var tool: Tool = .rect
    private(set) var colorIndex = 0
    private(set) var sizeIndex = 1
    var onStateChange: (() -> Void)?

    private enum Drag {
        case none, create, move(last: CGPoint), handle(Int)
    }
    private var drag = Drag.none
    private var dragCheckpointed = false

    private var editor: NSTextField?
    private var editingID: UUID?
    private var preEditSnapshot: [Annotation] = []

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: 状態

    /// 太さの基準。画像の大きさに比例させ、縮小表示されるブログ上でも同じ見た目になるようにする
    private var unit: CGFloat {
        guard let image else { return 4 }
        return max(2, CGFloat(max(image.width, image.height)) / 220)
    }
    private var currentWidth: CGFloat { unit * sizeMultipliers[sizeIndex] }
    private var selectedIndex: Int? { annotations.firstIndex { $0.id == selectedID } }

    /// 元の解像度どおりに表示したときのウィンドウ内の大きさ（ポイント）
    var naturalSize: CGSize { pointSize }

    func setImage(_ nsImage: NSImage) {
        guard let (cg, size) = bitmap(from: nsImage) else { return }
        commitEditing()
        image = cg
        pointSize = size.width > 0 ? size : CGSize(width: cg.width, height: cg.height)
        mosaic = nil
        annotations = []
        undoStack = []
        redoStack = []
        selectedID = nil
        changed()
    }

    func setTool(_ t: Tool) {
        commitEditing()
        tool = t
        if t != .select { selectedID = nil }
        window?.invalidateCursorRects(for: self)
        changed()
    }

    func setColor(_ index: Int) {
        colorIndex = index
        if let i = selectedIndex {
            checkpoint()
            annotations[i].color = palette[index]
        }
        editor?.textColor = palette[index]
        if let id = editingID, let i = annotations.firstIndex(where: { $0.id == id }) {
            annotations[i].color = palette[index]
        }
        changed()
    }

    func setSize(_ index: Int) {
        sizeIndex = index
        if let i = selectedIndex {
            checkpoint()
            annotations[i].width = currentWidth
        }
        changed()
    }

    private func changed() {
        needsDisplay = true
        onStateChange?()
    }

    private func checkpoint() {
        undoStack.append(annotations)
        redoStack.removeAll()
    }

    // MARK: 座標

    private var fit: (scale: CGFloat, origin: CGPoint) {
        guard let image else { return (1, .zero) }
        let pad: CGFloat = 16
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let s = min((bounds.width - pad * 2) / w, (bounds.height - pad * 2) / h, pointSize.width / w)
        let scale = max(s, 0.01)
        return (scale, CGPoint(x: (bounds.width - w * scale) / 2, y: (bounds.height - h * scale) / 2))
    }

    private func imagePoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        let f = fit
        return CGPoint(x: (p.x - f.origin.x) / f.scale, y: (p.y - f.origin.y) / f.scale)
    }

    // MARK: 描画

    /// 画像と注釈を、画像のピクセル座標（左上原点）で描く
    private func drawScene(_ ctx: CGContext) {
        guard let image else { return }
        let h = CGFloat(image.height)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: h))
        ctx.restoreGState()

        if mosaic == nil, annotations.contains(where: { $0.kind == .mosaic }) {
            mosaic = makeMosaic(image, block: max(8, unit * 2.5))
        }
        for a in annotations where a.id != editingID {
            a.draw(in: ctx, mosaic: mosaic, imageHeight: h)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.16, alpha: 1).setFill()
        bounds.fill()
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        guard image != nil else {
            let message = NSAttributedString(
                string: "クリップボードに画像がありません。\n画像をコピーしてから ⌘V で貼り付けてください。",
                attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(white: 0.75, alpha: 1)])
            let size = message.size()
            message.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
            return
        }

        let f = fit
        ctx.saveGState()
        ctx.translateBy(x: f.origin.x, y: f.origin.y)
        ctx.scaleBy(x: f.scale, y: f.scale)
        drawScene(ctx)

        if let i = selectedIndex {
            let a = annotations[i]
            let px = 1 / f.scale
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(px)
            ctx.setLineDash(phase: 0, lengths: [4 * px, 3 * px])
            ctx.stroke(a.bounds.insetBy(dx: -3 * px, dy: -3 * px))
            ctx.setLineDash(phase: 0, lengths: [])
            if a.hasHandles {
                for p in [a.p1, a.p2] {
                    let r = CGRect(x: p.x - 4 * px, y: p.y - 4 * px, width: 8 * px, height: 8 * px)
                    ctx.setFillColor(NSColor.white.cgColor)
                    ctx.fillEllipse(in: r)
                    ctx.strokeEllipse(in: r)
                }
            }
        }
        ctx.restoreGState()
    }

    /// 注釈を焼き込んだ画像を、元画像と同じピクセル数で作る
    func render() -> CGImage? {
        guard let image else { return nil }
        commitEditing()
        let w = image.width, h = image.height
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        var space = image.colorSpace
        if space?.model != .rgb { space = nil }
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let make = { (cs: CGColorSpace) in
            CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: info)
        }
        guard let ctx = space.flatMap(make) ?? make(srgb) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawScene(ctx)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    func pngData() -> Data? {
        guard let cg = render() else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        rep.size = pointSize  // Retina のスクリーンショットを貼り付け先で倍の大きさにしない
        return rep.representation(using: .png, properties: [:])
    }

    @discardableResult
    func copyToPasteboard() -> Bool {
        guard let png = pngData() else { return false }
        let pb = NSPasteboard.general
        pb.declareTypes([.png, .tiff], owner: nil)
        pb.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation {
            pb.setData(tiff, forType: .tiff)
        }
        return true
    }

    // MARK: マウス

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: tool == .select ? .arrow : (tool == .text ? .iBeam : .crosshair))
    }

    override func mouseDown(with event: NSEvent) {
        guard image != nil else { return }
        if editor != nil {
            // 入力中に外をクリックしたら確定だけする
            commitEditing()
            return
        }
        window?.makeFirstResponder(self)
        let p = imagePoint(event)
        let tol = 6 / fit.scale
        drag = .none
        dragCheckpointed = false

        switch tool {
        case .select:
            if let i = selectedIndex, annotations[i].hasHandles {
                if distance(p, annotations[i].p1) <= tol * 1.5 { drag = .handle(0); return }
                if distance(p, annotations[i].p2) <= tol * 1.5 { drag = .handle(1); return }
            }
            if let i = annotations.lastIndex(where: { $0.hit(p, tol: tol) }) {
                selectedID = annotations[i].id
                if event.clickCount == 2, annotations[i].kind == .text {
                    beginEditing(annotations[i].id, snapshot: annotations)
                } else {
                    drag = .move(last: p)
                }
            } else {
                selectedID = nil
            }

        case .text:
            if let i = annotations.lastIndex(where: { $0.kind == .text && $0.hit(p, tol: tol) }) {
                beginEditing(annotations[i].id, snapshot: annotations)
            } else {
                let snapshot = annotations
                var a = Annotation(kind: .text, p1: p, p2: p, color: palette[colorIndex], width: currentWidth)
                a.p1.y -= a.fontSize * 0.6  // クリックした高さに文字の中央が来るようにする
                a.p2 = a.p1
                annotations.append(a)
                beginEditing(a.id, snapshot: snapshot)
            }

        case .number:
            checkpoint()
            var a = Annotation(kind: .number, p1: p, p2: p, color: palette[colorIndex], width: currentWidth)
            a.number = (annotations.filter { $0.kind == .number }.map(\.number).max() ?? 0) + 1
            annotations.append(a)

        default:
            checkpoint()
            annotations.append(Annotation(kind: tool, p1: p, p2: p, color: palette[colorIndex], width: currentWidth))
            drag = .create
        }
        changed()
    }

    /// Shift を押している間、矢印を45度刻みにそろえる
    private func snapped(_ p: CGPoint, from origin: CGPoint, kind: Tool, event: NSEvent) -> CGPoint {
        guard kind == .arrow, event.modifierFlags.contains(.shift) else { return p }
        let len = distance(p, origin)
        let step = CGFloat.pi / 4
        let angle = (atan2(p.y - origin.y, p.x - origin.x) / step).rounded() * step
        return CGPoint(x: origin.x + cos(angle) * len, y: origin.y + sin(angle) * len)
    }

    override func mouseDragged(with event: NSEvent) {
        let p = imagePoint(event)
        switch drag {
        case .none:
            return
        case .create:
            let i = annotations.count - 1
            annotations[i].p2 = snapped(p, from: annotations[i].p1, kind: annotations[i].kind, event: event)
        case .move(let last):
            guard let i = selectedIndex else { return }
            if !dragCheckpointed { checkpoint(); dragCheckpointed = true }
            let dx = p.x - last.x, dy = p.y - last.y
            annotations[i].p1.x += dx; annotations[i].p1.y += dy
            annotations[i].p2.x += dx; annotations[i].p2.y += dy
            drag = .move(last: p)
        case .handle(let which):
            guard let i = selectedIndex else { return }
            if !dragCheckpointed { checkpoint(); dragCheckpointed = true }
            let a = annotations[i]
            if which == 0 {
                annotations[i].p1 = snapped(p, from: a.p2, kind: a.kind, event: event)
            } else {
                annotations[i].p2 = snapped(p, from: a.p1, kind: a.kind, event: event)
            }
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if case .create = drag, let a = annotations.last {
            // クリックだけで終わった小さすぎる図形は捨てる
            let tooSmall = a.kind == .arrow ? distance(a.p1, a.p2) < 4 : (a.rect.width < 4 || a.rect.height < 4)
            if tooSmall {
                annotations.removeLast()
                undoStack.removeLast()
            }
        }
        drag = .none
        changed()
    }

    // MARK: 文字入力

    private func beginEditing(_ id: UUID, snapshot: [Annotation]) {
        guard let a = annotations.first(where: { $0.id == id }) else { return }
        let f = fit
        let font = NSFont.boldSystemFont(ofSize: a.fontSize * f.scale)
        let field = NSTextField(string: a.text)
        field.font = font
        field.textColor = a.color
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        // 枠なしの NSTextField は文字の左に2ptの余白を持つ
        let x = f.origin.x + a.p1.x * f.scale - 2
        let y = f.origin.y + a.p1.y * f.scale
        let height = ceil(font.ascender - font.descender + font.leading) + 4
        field.frame = CGRect(x: x, y: y, width: max(80, bounds.maxX - x - 8), height: height)
        addSubview(field)
        editor = field
        editingID = id
        preEditSnapshot = snapshot
        selectedID = nil
        window?.makeFirstResponder(field)
        needsDisplay = true
    }

    private func commitEditing() {
        guard let field = editor, let id = editingID else { return }
        editor = nil
        editingID = nil
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()

        let before = preEditSnapshot.first { $0.id == id }
        if let i = annotations.firstIndex(where: { $0.id == id }) {
            if text.isEmpty {
                annotations.remove(at: i)
            } else {
                annotations[i].text = text
            }
        }
        let after = annotations.first { $0.id == id }
        if before?.text != after?.text || before?.color != after?.color {
            undoStack.append(preEditSnapshot)
            redoStack.removeAll()
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.editor == nil else { return }
            self.window?.makeFirstResponder(self)
        }
        changed()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitEditing()
    }

    // MARK: キーボードとメニュー

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            switch event.keyCode {
            case 51, 117:  // delete
                delete(nil)
                return
            case 53:  // esc
                selectedID = nil
                changed()
                return
            default:
                break
            }
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if let t = Tool.allCases.first(where: { $0.key == key }) {
                setTool(t)
                return
            }
            if let n = Int(key), (1...palette.count).contains(n) {
                setColor(n - 1)
                return
            }
        }
        super.keyDown(with: event)
    }

    @objc func delete(_ sender: Any?) {
        guard let i = selectedIndex else { return }
        checkpoint()
        annotations.remove(at: i)
        selectedID = nil
        changed()
    }

    @objc func undo(_ sender: Any?) {
        if editor != nil { window?.undoManager?.undo(); return }
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        selectedID = nil
        changed()
    }

    @objc func redo(_ sender: Any?) {
        if editor != nil { window?.undoManager?.redo(); return }
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        selectedID = nil
        changed()
    }

    @objc func copy(_ sender: Any?) {
        copyToPasteboard()
    }

    @objc func paste(_ sender: Any?) {
        guard let image = imageFromPasteboard() else { NSSound.beep(); return }
        setImage(image)
        (NSApp.delegate as? AppDelegate)?.fitWindow()
    }

    @objc func copyAndClose(_ sender: Any?) {
        guard copyToPasteboard() else { NSSound.beep(); return }
        NSApp.terminate(nil)
    }

    @objc func savePNG(_ sender: Any?) {
        guard let png = pngData(), let window else { NSSound.beep(); return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "annotated-\(formatter.string(from: Date())).png"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try png.write(to: url)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}

// MARK: - ツールバー

final class Swatch: NSButton {
    var swatchColor = NSColor.red
    var isOn = false { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 24) }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 4.5, dy: 4.5))
        swatchColor.setFill()
        circle.fill()
        NSColor.tertiaryLabelColor.setStroke()
        circle.lineWidth = 1
        circle.stroke()
        if isOn {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
            ring.lineWidth = 2
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
        }
    }
}

final class ToolbarView: NSView {
    private let canvas: CanvasView
    private let tools = NSSegmentedControl()
    private let sizes = NSSegmentedControl()
    private var swatches: [Swatch] = []

    init(canvas: CanvasView) {
        self.canvas = canvas
        super.init(frame: .zero)

        tools.segmentCount = Tool.allCases.count
        tools.trackingMode = .selectOne
        for t in Tool.allCases {
            if let symbol = NSImage(systemSymbolName: t.symbol, accessibilityDescription: t.label) {
                tools.setImage(symbol, forSegment: t.rawValue)
            } else {
                tools.setLabel(t.label, forSegment: t.rawValue)
            }
            tools.setToolTip("\(t.label)（\(t.key.uppercased())）", forSegment: t.rawValue)
            tools.setWidth(38, forSegment: t.rawValue)
        }
        tools.target = self
        tools.action = #selector(toolChanged)

        for (i, color) in palette.enumerated() {
            let s = Swatch(title: "", target: self, action: #selector(colorChanged(_:)))
            s.isBordered = false
            s.swatchColor = color
            s.tag = i
            s.toolTip = "色（\(i + 1)）"
            swatches.append(s)
        }
        let colors = NSStackView(views: swatches)
        colors.spacing = 2

        sizes.segmentCount = 3
        sizes.trackingMode = .selectOne
        for (i, label) in ["小", "中", "大"].enumerated() {
            sizes.setLabel(label, forSegment: i)
        }
        sizes.target = self
        sizes.action = #selector(sizeChanged)

        let done = NSButton(title: "コピーして閉じる ⌘↩", target: canvas, action: #selector(CanvasView.copyAndClose(_:)))
        done.bezelStyle = .rounded
        done.bezelColor = .controlAccentColor

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [tools, colors, sizes, spacer, done])
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        sync()
    }

    required init?(coder: NSCoder) { fatalError() }

    func sync() {
        tools.selectedSegment = canvas.tool.rawValue
        sizes.selectedSegment = canvas.sizeIndex
        for s in swatches { s.isOn = s.tag == canvas.colorIndex }
    }

    @objc private func toolChanged() {
        if let t = Tool(rawValue: tools.selectedSegment) { canvas.setTool(t) }
    }
    @objc private func colorChanged(_ sender: Swatch) { canvas.setColor(sender.tag) }
    @objc private func sizeChanged() { canvas.setSize(sizes.selectedSegment) }
}

// MARK: - アプリ

final class AppDelegate: NSObject, NSApplicationDelegate {
    let canvas = CanvasView()
    private var window: NSWindow?
    private let toolbarHeight: CGFloat = 44

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        // 「このアプリケーションで開く」で画像ファイルを渡されたときは、先に open urls が呼ばれている
        if canvas.image == nil, let image = imageFromPasteboard() {
            canvas.setImage(image)
        }

        let toolbar = ToolbarView(canvas: canvas)
        canvas.onStateChange = { [weak toolbar] in toolbar?.sync() }
        let content = NSView()
        for v in [toolbar, canvas] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: content.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: toolbarHeight),
            canvas.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        w.title = "Clip Annotate"
        w.contentView = content
        w.contentMinSize = NSSize(width: 720, height: 360)
        w.isReleasedWhenClosed = false
        window = w
        fitWindow()
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(canvas)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, let image = NSImage(contentsOf: url) else { return }
        canvas.setImage(image)
        fitWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// 画像を元の解像度で表示できる大きさにウィンドウを合わせる（画面に収まる範囲で）
    func fitWindow() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let natural = canvas.naturalSize
        let width = min(max(natural.width + 32, 760), visible.width * 0.9)
        let height = min(max(natural.height + 32, 380) + toolbarHeight, visible.height * 0.9)
        window.setContentSize(NSSize(width: width, height: height))
        window.center()
    }

    private func buildMenu() {
        let main = NSMenu()
        func item(_ title: String, _ action: Selector, _ key: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        add("Clip Annotate", [item("Clip Annotate を終了", #selector(NSApplication.terminate(_:)), "q")])
        add("ファイル", [
            item("コピーして閉じる", #selector(CanvasView.copyAndClose(_:)), "\r"),
            item("PNG で保存…", #selector(CanvasView.savePNG(_:)), "s"),
            .separator(),
            item("閉じる", #selector(NSWindow.performClose(_:)), "w"),
        ])
        add("編集", [
            item("取り消す", #selector(CanvasView.undo(_:)), "z"),
            item("やり直す", #selector(CanvasView.redo(_:)), "z", [.command, .shift]),
            .separator(),
            item("カット", #selector(NSText.cut(_:)), "x"),
            item("コピー", #selector(NSText.copy(_:)), "c"),
            item("ペースト", #selector(NSText.paste(_:)), "v"),
            item("すべてを選択", #selector(NSText.selectAll(_:)), "a"),
        ])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
