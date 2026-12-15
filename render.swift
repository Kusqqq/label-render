// Draws short text labels with the macOS system font and writes one PNG per label.
// usage: swift render.swift spec.json out
import AppKit
import CoreText
import Foundation

struct Variant: Decodable { let name: String; let size: Double; let weight: String; let tracking: Double?; let maxWidth: Double?; let tighten: Bool? }
struct Item: Decodable { let id: String; let text: String }
struct Spec: Decodable { let scale: Double; let variants: [Variant]; let items: [Item] }

let weights: [String: NSFont.Weight] = [
    "ultralight": .ultraLight, "thin": .thin, "light": .light, "regular": .regular,
    "medium": .medium, "semibold": .semibold, "bold": .bold, "heavy": .heavy, "black": .black,
]

let args = CommandLine.arguments
let outURL = URL(fileURLWithPath: args[2])
let spec = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let fm = FileManager.default
var meta: [[String: Any]] = []
let pad: CGFloat = 4
let s = CGFloat(spec.scale)

for v in spec.variants {
    let dir = outURL.appendingPathComponent(v.name)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let font = NSFont.systemFont(ofSize: CGFloat(v.size), weight: weights[v.weight] ?? .regular)
    for item in spec.items {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
            NSAttributedString.Key(kCTLanguageAttributeName as String): "ja",
        ]
        if let t = v.tracking { attrs[.kern] = CGFloat(t) }
        // Optional: let the AppKit text system truncate (and tighten before truncating, like a UILabel
        // with allowsDefaultTighteningForTruncation) inside a box maxWidth wide, text centered in the box.
        if v.tighten == true, let mw = v.maxWidth {
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byTruncatingTail
            para.alignment = .center
            para.allowsDefaultTighteningForTruncation = true
            var tattrs = attrs
            tattrs[.paragraphStyle] = para
            let str = NSAttributedString(string: item.text, attributes: tattrs)
            let full = CTLineCreateWithAttributedString(str)
            var asc: CGFloat = 0
            var desc: CGFloat = 0
            var lead: CGFloat = 0
            let fullW = CGFloat(CTLineGetTypographicBounds(full, &asc, &desc, &lead))
            let w = CGFloat(mw)
            let hPt: CGFloat = CGFloat(v.size) * 2.0 + pad * 2
            let pw = Int(ceil((w + pad * 2) * s))
            let ph = Int(ceil(hPt * s))
            guard let tctx = CGContext(
                data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            tctx.scaleBy(x: s, y: s)
            tctx.translateBy(x: 0, y: CGFloat(ph) / s)
            tctx.scaleBy(x: 1, y: -1)
            tctx.setAllowsAntialiasing(true)
            tctx.setShouldAntialias(true)
            tctx.setAllowsFontSmoothing(false)
            tctx.setShouldSmoothFonts(false)
            tctx.setAllowsFontSubpixelPositioning(true)
            tctx.setShouldSubpixelPositionFonts(true)
            let gctx = NSGraphicsContext(cgContext: tctx, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gctx
            let box = NSRect(x: pad, y: pad, width: w, height: CGFloat(ph) / s - pad * 2)
            str.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            NSGraphicsContext.restoreGraphicsState()
            guard let timg = tctx.makeImage(),
                  let tpng = NSBitmapImageRep(cgImage: timg).representation(using: .png, properties: [:])
            else { continue }
            try tpng.write(to: dir.appendingPathComponent(item.id + ".png"))
            // The first baseline is taken to be asc below the top of the box (checked by fitting, not exact).
            let tdesc: CGFloat = CGFloat(ph) / s - pad * 2 - asc
            meta.append([
                "id": item.id, "variant": v.name, "text": item.text,
                "width": Double(w), "ascent": Double(asc), "descent": Double(tdesc),
                "pad": Double(pad), "scale": spec.scale, "pixelWidth": pw, "pixelHeight": ph, "fonts": [String](),
                "truncated": fullW > w, "fullWidth": Double(fullW),
            ])
            continue
        }
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: item.text, attributes: attrs))
        // Tail truncation with an ellipsis, like a one-line label that is too wide.
        var truncated = false
        if let mw = v.maxWidth, CTLineGetTypographicBounds(line, nil, nil, nil) > mw {
            // Japanese text gets the ellipsis from the Japanese font (dots at mid height), as on iOS.
            var tokenAttrs = attrs
            if item.text.unicodeScalars.contains(where: { $0.value >= 0x3040 && $0.value <= 0x9FFF }) {
                let jp: CTFont = CTFontCreateForString(font as CTFont, "\u{3042}" as CFString, CFRange(location: 0, length: 1))
                tokenAttrs[.font] = jp as NSFont
            }
            let token = CTLineCreateWithAttributedString(NSAttributedString(string: "\u{2026}", attributes: tokenAttrs))
            if let t = CTLineCreateTruncatedLine(line, mw, .end, token) {
                line = t
                truncated = true
            }
        }
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let pw = Int(ceil((width + pad * 2) * s))
        let ph = Int(ceil((ascent + descent + pad * 2) * s))
        guard let ctx = CGContext(
            data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { continue }
        ctx.scaleBy(x: s, y: s)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(false)
        ctx.setShouldSmoothFonts(false)
        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.textPosition = CGPoint(x: pad, y: pad + descent)
        CTLineDraw(line, ctx)
        guard let img = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
        else { continue }
        try png.write(to: dir.appendingPathComponent(item.id + ".png"))

        var fonts: [String] = []
        let runs = CTLineGetGlyphRuns(line) as NSArray
        for r in runs {
            let run = r as! CTRun
            let a = CTRunGetAttributes(run) as NSDictionary
            if let f = a[kCTFontAttributeName as String] {
                let name = CTFontCopyPostScriptName(f as! CTFont) as String
                if !fonts.contains(name) { fonts.append(name) }
            }
        }
        meta.append([
            "id": item.id, "variant": v.name, "text": item.text,
            "width": Double(width), "ascent": Double(ascent), "descent": Double(descent),
            "pad": Double(pad), "scale": spec.scale, "pixelWidth": pw, "pixelHeight": ph, "fonts": fonts,
            "truncated": truncated,
        ])
    }
}
try JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys])
    .write(to: outURL.appendingPathComponent("meta.json"))
print("rendered \(meta.count) labels")
