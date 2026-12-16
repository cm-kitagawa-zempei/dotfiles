// Clip Annotate のアイコン（1024x1024 の PNG）を描く。
// AppIcon.icns を作り直すときだけ使う。手順は modules/home/clip-annotate.nix のコメントを参照。
//   swift icon.swift icon.png

import AppKit

let size: CGFloat = 1024
let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// 土台: macOS のアイコンの枠に合わせた角丸の四角
let base = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.28))
ctx.addPath(base)
ctx.setFillColor(rgb(0x8fb4ff))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(base)
ctx.clip()
let gradient = CGGradient(
    colorsSpace: nil, colors: [rgb(0xa5ecf7), rgb(0x8ea6ff)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(
    gradient, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 724, y: 100),
    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// 画像を表す白いカード。少し傾けて、顔を描く
ctx.saveGState()
ctx.translateBy(x: 480, y: 545)
ctx.rotate(by: 6 * .pi / 180)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: rgb(0x2b3a8c, 0.35))
ctx.addPath(rounded(CGRect(x: -255, y: -205, width: 510, height: 410), 64))
ctx.setFillColor(rgb(0xffffff))
ctx.fillPath()
ctx.restoreGState()

// 目
for x in [-82.0, 82.0] {
    ctx.setFillColor(rgb(0x4a3b47))
    ctx.fillEllipse(in: CGRect(x: x - 27, y: 28, width: 54, height: 66))
    ctx.setFillColor(rgb(0xffffff))
    ctx.fillEllipse(in: CGRect(x: x - 2, y: 62, width: 20, height: 20))
}
// ほっぺ
ctx.setFillColor(rgb(0xff8fb1, 0.75))
for x in [-150.0, 150.0] {
    ctx.fillEllipse(in: CGRect(x: x - 36, y: -14, width: 72, height: 44))
}
// 口
ctx.setStrokeColor(rgb(0x4a3b47))
ctx.setLineWidth(15)
ctx.setLineCap(.round)
ctx.addArc(center: CGPoint(x: 0, y: 34), radius: 40, startAngle: 215 * .pi / 180, endAngle: 325 * .pi / 180, clockwise: false)
ctx.strokePath()
// ハイライト
ctx.addPath(rounded(CGRect(x: -170, y: -150, width: 340, height: 62), 31))
ctx.setFillColor(rgb(0xffd60a, 0.9))
ctx.fillPath()
ctx.restoreGState()

// 赤い矢印。白い縁を付けてシールのように見せる
let tail = CGPoint(x: 850, y: 226), tip = CGPoint(x: 692, y: 384)
let len = hypot(tip.x - tail.x, tip.y - tail.y)
let d = CGPoint(x: (tip.x - tail.x) / len, y: (tip.y - tail.y) / len)
let n = CGPoint(x: -d.y, y: d.x)
let head: CGFloat = 122, halfHead: CGFloat = 82, halfShaft: CGFloat = 27
let neck = CGPoint(x: tip.x - d.x * head, y: tip.y - d.y * head)
func offset(_ p: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: p.x + n.x * k, y: p.y + n.y * k) }
let arrow = CGMutablePath()
arrow.addLines(between: [
    offset(tail, halfShaft), offset(neck, halfShaft), offset(neck, halfHead), tip,
    offset(neck, -halfHead), offset(neck, -halfShaft), offset(tail, -halfShaft),
])
arrow.closeSubpath()
ctx.setLineJoin(.round)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0x2b3a8c, 0.35))
ctx.addPath(arrow)
ctx.setStrokeColor(rgb(0xffffff))
ctx.setFillColor(rgb(0xffffff))
ctx.setLineWidth(54)
ctx.drawPath(using: .fillStroke)
ctx.restoreGState()
ctx.addPath(arrow)
ctx.setStrokeColor(rgb(0xff4d5e))
ctx.setFillColor(rgb(0xff4d5e))
ctx.setLineWidth(22)
ctx.drawPath(using: .fillStroke)

// きらめき
func sparkle(_ c: CGPoint, _ r: CGFloat) {
    let p = CGMutablePath()
    for i in 0..<8 {
        let a = CGFloat(i) * .pi / 4 + .pi / 2
        let k = i % 2 == 0 ? r : r * 0.3
        let q = CGPoint(x: c.x + cos(a) * k, y: c.y + sin(a) * k)
        if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
    }
    p.closeSubpath()
    ctx.addPath(p)
    ctx.setFillColor(rgb(0xffffff, 0.95))
    ctx.fillPath()
}
sparkle(CGPoint(x: 792, y: 792), 58)
sparkle(CGPoint(x: 858, y: 700), 26)
sparkle(CGPoint(x: 212, y: 262), 34)
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
