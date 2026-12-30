import AppKit
import CoreText

/// Draws report cards and other papers as PDF.
public enum Painter {
    public static func paper(letter: Bool) -> CGSize { letter ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842) }
    /// Every card begins on a page of its own. `each` is called after each card; false stops.
    public static func pdf(_ all: [CardPage], letter: Bool, title: String, each: (Int) -> Bool = { _ in true }) throws -> Data {
        let size = paper(letter: letter), out = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: out), let c = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: title, kCGPDFContextCreator: "Novrin School Desk"] as CFDictionary) else { throw Refusal("The PDF could not be made.") }
        for (n, p) in all.enumerated() {
            autoreleasepool {
                // A little smaller when it then fits on one page
                var k: CGFloat = 1, l = Layout(size)
                for e in p.elements { l.add(e) }
                if l.pages.count > 1 {
                    for x in [0.94, 0.88, 0.82] as [CGFloat] {
                        let m = Layout(CGSize(width: size.width / x, height: size.height / x))
                        for e in p.elements { m.add(e) }
                        if m.pages.count == 1 { (k, l) = (x, m); break }
                    }
                }
                for (i, page) in l.pages.enumerated() {
                    c.beginPDFPage(nil)
                    c.scaleBy(x: k, y: k)
                    for draw in page { draw(c) }
                    if l.pages.count > 1 { Layout.line("\(p.name), page \(i + 1) of \(l.pages.count)", 8.5, .regular, Layout.soft, CGRect(x: Layout.margin, y: 22, width: size.width - 2 * Layout.margin, height: 12), .center)(c) }
                    c.endPDFPage()
                }
            }
            if !each(n + 1) { throw CancellationError() }
        }
        c.closePDF()
        return out as Data
    }
    /// A table over as many pages as it needs, wide or upright.
    public static func table(_ heading: String, _ sub: String, _ rows: [[String]], letter: Bool, isWide: Bool) throws -> Data {
        var size = paper(letter: letter)
        if isWide { size = CGSize(width: size.height, height: size.width) }
        let out = NSMutableData(), l = Layout(size)
        var box = CGRect(origin: .zero, size: size)
        guard let c = CGDataConsumer(data: out).flatMap({ CGContext(consumer: $0, mediaBox: &box, nil) }) else { throw Refusal("The PDF could not be made.") }
        l.add(.title(heading, sub))
        l.table(rows, left: [0], isEven: true)
        for page in l.pages { c.beginPDFPage(nil); page.forEach { $0(c) }; c.endPDFPage() }
        c.closePDF()
        return out as Data
    }
}

/// From the top of the paper down, page by page. y is counted from the bottom, as PDF does.
private final class Layout {
    typealias Draw = (CGContext) -> Void
    static let margin: CGFloat = 46, bottom: CGFloat = 44
    static let ink = CGColor(gray: 0.1, alpha: 1), soft = CGColor(gray: 0.38, alpha: 1), rule = CGColor(gray: 0.72, alpha: 1), shade = CGColor(gray: 0.94, alpha: 1)
    let size: CGSize
    var pages: [[Draw]] = [[]], y: CGFloat
    var width: CGFloat { size.width - 2 * Self.margin }
    private var top: CGFloat { size.height - Self.margin }
    init(_ s: CGSize) { size = s; y = s.height - Self.margin }

    static func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: CGColor = Layout.ink, _ side: NSTextAlignment = .left) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        (p.alignment, p.lineBreakMode, p.lineSpacing) = (side, .byWordWrapping, size * 0.18)
        return NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), NSAttributedString.Key(kCTForegroundColorAttributeName as String): color, .paragraphStyle: p])
    }
    static func height(_ t: NSAttributedString, _ width: CGFloat) -> CGFloat {
        guard t.length > 0 else { return 0 }
        return ceil(CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterCreateWithAttributedString(t), CFRange(), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil).height) + 1
    }
    static func wide(_ t: NSAttributedString) -> CGFloat { ceil(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(t), nil, nil, nil)) }
    /// Wrapped inside a box whose lower left corner is given.
    static func put(_ t: NSAttributedString, _ r: CGRect) -> Draw {
        let f = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(t), CFRange(), CGPath(rect: r, transform: nil), nil)
        return { c in c.textMatrix = .identity; CTFrameDraw(f, c) }
    }
    static func line(_ s: String, _ size: CGFloat, _ w: NSFont.Weight, _ color: CGColor, _ r: CGRect, _ side: NSTextAlignment) -> Draw { put(text(s, size, w, color, side), r) }
    private func draw(_ d: @escaping Draw) { pages[pages.count - 1].append(d) }
    private func newPage() { pages.append([]); y = top }
    private func need(_ h: CGFloat) { if y - h < Self.bottom, y < top { newPage() } }
    /// Text as wide as the page, that goes on on the next one when it must.
    private func flow(_ t: NSAttributedString, inset: CGFloat = 0) {
        guard t.length > 0 else { return }
        let set = CTFramesetterCreateWithAttributedString(t)
        var from = 0
        while from < t.length {
            let room = y - Self.bottom
            if room < 24 { newPage(); continue }
            let r = CGRect(x: Self.margin + inset, y: Self.bottom, width: width - 2 * inset, height: room)
            let f = CTFramesetterCreateFrame(set, CFRange(location: from, length: 0), CGPath(rect: r, transform: nil), nil), seen = CTFrameGetVisibleStringRange(f)
            guard seen.length > 0 else { if y < top { newPage(); continue }; return }
            draw { c in c.textMatrix = .identity; CTFrameDraw(f, c) }
            let used = CTFramesetterSuggestFrameSizeWithConstraints(set, CFRange(location: from, length: seen.length), nil, CGSize(width: r.width, height: .greatestFiniteMagnitude), nil).height
            y -= ceil(used) + 1
            from += seen.length
            if from < t.length { newPage() }
        }
    }

    func add(_ e: CardPage.Element) {
        switch e {
        case .head(let name, let address, let contact, let logo):
            var x = Self.margin, w = width, high: CGFloat = 0
            if let logo, let i = NSBitmapImageRep(data: logo)?.cgImage {
                let k = min(110 / CGFloat(i.width), 62 / CGFloat(i.height)), s = CGSize(width: CGFloat(i.width) * k, height: CGFloat(i.height) * k), at = CGRect(x: Self.margin, y: y - s.height, width: s.width, height: s.height)
                draw { $0.interpolationQuality = .high; $0.draw(i, in: at) }
                (x, w, high) = (x + s.width + 14, w - s.width - 14, s.height)
            }
            var at = y
            for (s, size, weight, color) in [(name, 19.0, NSFont.Weight.semibold, Self.ink), (address, 9.5, .regular, Self.soft), (contact, 9.5, .regular, Self.soft)] where !s.isEmpty {
                let t = Self.text(s, size, weight, color), h = Self.height(t, w)
                draw(Self.put(t, CGRect(x: x, y: at - h, width: w, height: h)))
                at -= h + 2
            }
            y = min(at, y - high) - 6
            let rule = y
            draw { [width] c in c.setFillColor(Self.ink); c.fill(CGRect(x: Self.margin, y: rule, width: width, height: 1.2)) }
            y -= 12
        case .title(let a, let b):
            flow(Self.text(a, 16, .semibold)); flow(Self.text(b, 11, .regular, Self.soft)); y -= 8
        case .facts(let rows):
            for r in rows {
                let a = Self.text(r[0], 10, .regular, Self.soft), t = Self.text(r[1], 10.5, .medium), h = max(Self.height(a, 118), Self.height(t, width - 124))
                need(h)
                draw(Self.put(a, CGRect(x: Self.margin, y: y - h, width: 118, height: h))); draw(Self.put(t, CGRect(x: Self.margin + 124, y: y - h, width: width - 124, height: h)))
                y -= h + 2.5
            }
            y -= 9
        case .table(let rows, let left): table(rows, left: left); y -= 10
        case .text(let heading, let s, let isBoxed):
            if isBoxed {
                need(56)
                if !heading.isEmpty { flow(Self.text(heading, 9.5, .regular, Self.soft)); y -= 2 }
                let start = (pages.count, y)
                y -= 5
                flow(Self.text(s, 10.5), inset: 8)
                if pages.count == start.0 {
                    // Room to write by hand when there is no remark
                    y = min(y - 5, start.1 - 32)
                    let r = CGRect(x: Self.margin, y: y, width: width, height: start.1 - y)
                    draw { c in c.setStrokeColor(Self.rule); c.setLineWidth(0.7); c.stroke(r) }
                }
            } else { if !heading.isEmpty { flow(Self.text(heading, 10.5, .semibold)) }; flow(Self.text(s, 10.5)) }
            y -= 10
        case .small(let all): for s in all { flow(Self.text(s, 8.5, .regular, Self.soft)); y -= 2 }; y -= 6
        case .signatures(let all):
            for from in stride(from: 0, to: all.count, by: 3) {
                let some = Array(all[from..<min(from + 3, all.count)]), w = (width - CGFloat(some.count - 1) * 18) / CGFloat(some.count)
                let texts = some.map { Self.text($0, 9, .regular, Self.soft) }, h = texts.map { Self.height($0, w) }.max() ?? 0
                need(h + 42)
                y -= 36
                for (n, t) in texts.enumerated() {
                    let r = CGRect(x: Self.margin + CGFloat(n) * (w + 18), y: y - h - 3, width: w, height: h), rule = y
                    draw { c in c.setFillColor(Self.ink); c.fill(CGRect(x: r.minX, y: rule, width: w, height: 0.7)) }
                    draw(Self.put(t, r))
                }
                y -= h + 8
            }
            y -= 6
        case .space: y -= 24; if y < Self.bottom { newPage() }
        }
    }
    /// The heading comes again on every page. Smaller letters when there are many columns.
    func table(_ rows: [[String]], left: [Int], isEven: Bool = false) {
        guard let head = rows.first, !head.isEmpty else { return }
        var size: CGFloat = 10, widths: [CGFloat] = []
        for s in [10, 9, 8, 7, 6] as [CGFloat] {
            size = s
            let pad = s * 0.9
            if isEven, head.count > 1 {
                let first = min(width * 0.25, (rows.map { Self.wide(Self.text($0[0], s, .semibold)) }.max() ?? 0) + pad)
                widths = [first] + Array(repeating: (width - first) / CGFloat(head.count - 1), count: head.count - 1)
                // The longest word of a cell must fit
                if s == 6 || rows.allSatisfy({ r in r.dropFirst().allSatisfy { $0.split(whereSeparator: \.isWhitespace).allSatisfy { Self.wide(Self.text(String($0), s, .semibold)) + pad <= widths[1] } } }) { break }
                continue
            }
            widths = head.indices.map { n in
                // The heading may wrap between its words
                let h = head[n].split(separator: " ").map { Self.wide(Self.text(String($0), s, .semibold)) }.max() ?? 0
                return max(h, rows.dropFirst().map { Self.wide(Self.text($0[n], s)) }.max() ?? 0) + pad
            }
            // Long words and names wrap, numbers never
            let fixed = widths.indices.filter { !left.contains($0) }.reduce(0) { $0 + widths[$1] }, room = width - fixed, wants = left.filter { $0 < widths.count }.reduce(0) { $0 + widths[$1] }
            if room >= CGFloat(left.count) * 70 || s == 6 {
                let k = max(room, 40) / max(wants, 1), least = left.filter { $0 < widths.count }.map { n in (n, head[n].split(separator: " ").map { Self.wide(Self.text(String($0), s, .semibold)) + pad }.max() ?? 0) }
                for n in left where n < widths.count { widths[n] *= k }
                // No heading is broken inside a word: the widest column gives what is missing
                for (n, w) in least where widths[n] < w { if let most = left.filter({ $0 < widths.count }).max(by: { widths[$0] < widths[$1] }), most != n { widths[most] -= w - widths[n]; widths[n] = w } }
                break
            }
        }
        // At the very worst it is made to fit
        widths = widths.map { max($0, size * 1.6) }
        let sum = widths.reduce(0, +)
        if sum > width { widths = widths.map { $0 * width / sum } }
        func row(_ n: Int) -> (height: CGFloat, cells: [NSAttributedString]) {
            let t = rows[n].enumerated().map { i, s in Self.text(s, size, n == 0 || i == 0 ? .semibold : .regular, Self.ink, left.contains(i) ? .left : .center) }
            return ((zip(t, widths).map { Self.height($0, $1 - size * 0.8) }.max() ?? 0) + size * 0.7, t)
        }
        func put(_ n: Int, _ r: (height: CGFloat, cells: [NSAttributedString])) {
            var x = Self.margin
            let low = y - r.height, high = r.height
            if n == 0 { draw { [width] c in c.setFillColor(Self.shade); c.fill(CGRect(x: Self.margin, y: low, width: width, height: high)) } }
            for (t, w) in zip(r.cells, widths) {
                draw(Self.put(t, CGRect(x: x + size * 0.4, y: low, width: w - size * 0.8, height: high - size * 0.35)))
                x += w
            }
            draw { [width] c in c.setFillColor(Self.rule); c.fill(CGRect(x: Self.margin, y: low, width: width, height: 0.6)) }
            y = low
        }
        let top = row(0)
        need(top.height + 30)
        put(0, top)
        for n in rows.indices.dropFirst() {
            let r = row(n)
            if y - r.height < Self.bottom { newPage(); put(0, top) }
            put(n, r)
        }
    }
}
