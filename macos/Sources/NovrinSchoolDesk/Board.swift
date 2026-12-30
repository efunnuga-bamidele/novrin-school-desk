import AppKit
import NovrinUI
import SchoolCore
import SwiftUI

/// A table to be filled by keyboard: names on the left, one column for each work, lesson or piece of homework.
struct Board {
    enum Tone { case plain, soft, faint, alarm, good, strong }
    struct Cell: Equatable { var text: String, tone = Tone.plain; /** For VoiceOver, when the text alone does not say it. */ var words: String?; var isFixed = false }
    struct Row: Equatable { var id: ID, title: String, sub = "" }
    enum Kind: Equatable {
        /// Something is typed and taken with Return, Tab or an arrow. These letters are an entry by themselves.
        case typed(alone: String)
        /// Every key is an entry.
        case keys
        /// Can only be clicked.
        case fixed
    }
    struct Column: Equatable { var id: ID, title: String, sub = "", width: CGFloat = 74, kind: Kind; /** What a click on its head does. */ var headWords: String? }
    /// Another one begins at the top again.
    var key: String
    var name: String
    var rows: [Row], columns: [Column]
    var cell: (ID, ID) -> Cell
    /// Takes an entry, or says why not. Empty takes the old one away.
    var enter: (_ row: ID, _ column: ID, _ text: String) -> String? = { _, _, _ in nil }
    var click: ((ID, ID) -> Void)?
    var head: ((ID) -> Void)?
    var choose: ((ID) -> Void)?
    var menu: ((ID, ID) -> [(String, @MainActor () -> Void)])?
}

struct BoardView: NSViewRepresentable {
    let board: Board, model: DeskModel
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    func makeNSView(context: Context) -> BoardBox { BoardBox(model) }
    func updateNSView(_ v: BoardBox, context: Context) { v.show(board, isLight: skin.isLight, accent: NSColor(skin.accent(palette))) }
}

struct BoardLook { var isLight = false, accent = NSColor.controlAccentColor
    var ink: NSColor { isLight ? NSColor(Tone.ink) : .white }
    var soft: NSColor { isLight ? NSColor(Tone.inkSecondary) : NSColor.white.withAlphaComponent(0.78) }
    var alarm: NSColor { isLight ? NSColor(Color(hex: 0xA84300)) : NSColor(Tone.warning) }
    var good: NSColor { isLight ? NSColor(Color(hex: 0x23703A)) : NSColor(Color(hex: 0xB6FF9A)) }
    var rule: NSColor { ink.withAlphaComponent(isLight ? 0.09 : 0.13) }
    var stripe: NSColor { ink.withAlphaComponent(0.025) }
    func color(_ t: Board.Tone) -> NSColor { switch t { case .plain, .strong: ink; case .soft: soft; case .faint: ink.withAlphaComponent(isLight ? 0.5 : 0.6); case .alarm: alarm; case .good: good } }
}
private enum Size { static let row: CGFloat = 27, head: CGFloat = 50, name: CGFloat = 232 }

final class BoardBox: NSView {
    let bodyView: BoardBody
    private let scroll = NSScrollView(), names: BoardNames, heads: BoardHeads
    /// As wide as the longest name, within limits.
    private var nameWidth = Size.name
    init(_ m: DeskModel) {
        bodyView = BoardBody(m)
        names = BoardNames(bodyView)
        heads = BoardHeads(bodyView)
        super.init(frame: .zero)
        (scroll.drawsBackground, scroll.hasVerticalScroller, scroll.hasHorizontalScroller, scroll.autohidesScrollers) = (false, true, true, true)
        scroll.documentView = bodyView
        scroll.contentView.postsBoundsChangedNotifications = true
        [scroll, names, heads].forEach(addSubview)
        for v in [names, heads] as [NSView] { v.clipsToBounds = true }
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    required init?(coder: NSCoder) { fatalError("not from a file") }
    override var isFlipped: Bool { true }
    @objc private func scrolled() { (names.needsDisplay, heads.needsDisplay) = (true, true) }
    override func layout() {
        super.layout()
        let name = min(nameWidth, bounds.width * 0.4)
        heads.frame = CGRect(x: name, y: 0, width: max(0, bounds.width - name), height: Size.head)
        names.frame = CGRect(x: 0, y: Size.head, width: name, height: max(0, bounds.height - Size.head))
        scroll.frame = CGRect(x: name, y: Size.head, width: max(0, bounds.width - name), height: max(0, bounds.height - Size.head))
        // The first scroller takes room from the table, which then fits again
        for _ in 0..<2 { bodyView.fit(); scroll.tile() }
        bodyView.fit()
    }
    override func scrollWheel(with e: NSEvent) { scroll.scrollWheel(with: e) }
    func show(_ b: Board, isLight: Bool, accent: NSColor) {
        bodyView.look = BoardLook(isLight: isLight, accent: accent)
        let isNew = bodyView.show(b)
        let font = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 13, weight: .medium)], small = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 11)]
        let wide = b.rows.lazy.map { ($0.title as NSString).size(withAttributes: font).width + ($0.sub.isEmpty ? 0 : ($0.sub as NSString).size(withAttributes: small).width + 10) }.max() ?? 0
        let name = min(max(Size.name, ceil(wide) + 20), 330)
        if name != nameWidth { nameWidth = name; needsLayout = true }
        if isNew { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }
        (names.needsDisplay, heads.needsDisplay) = (true, true)
    }
}
private func write(_ s: String, _ r: CGRect, _ font: NSFont, _ color: NSColor, _ side: NSTextAlignment = .left) {
    let p = NSMutableParagraphStyle()
    (p.alignment, p.lineBreakMode) = (side, .byTruncatingTail)
    (s as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
}

/// The names. They stay at their place when the table moves sideways.
private final class BoardNames: NSView {
    unowned let main: BoardBody
    init(_ b: BoardBody) { main = b; super.init(frame: .zero); setAccessibilityElement(false) }
    required init?(coder: NSCoder) { fatalError("not from a file") }
    override var isFlipped: Bool { true }
    private var offset: CGFloat { main.enclosingScrollView?.contentView.bounds.minY ?? 0 }
    override func draw(_ dirty: NSRect) {
        let l = main.look, all = main.board.rows, first = max(0, Int(offset / Size.row)), last = min(all.count, Int((offset + bounds.height) / Size.row) + 1)
        guard first < last else { return }
        for n in first..<last {
            let r = CGRect(x: 0, y: CGFloat(n) * Size.row - offset, width: bounds.width, height: Size.row)
            if n % 2 == 1 { l.stripe.setFill(); r.fill(using: .sourceOver) }
            if main.at?.row == n { l.accent.withAlphaComponent(0.16).setFill(); r.fill(using: .sourceOver) }
            let sub = all[n].sub.isEmpty ? 0 : min(96, ceil((all[n].sub as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width) + 2)
            write(all[n].title, CGRect(x: 8, y: r.minY + 5, width: r.width - 16 - (sub > 0 ? sub + 6 : 0), height: 18), .systemFont(ofSize: 13, weight: .medium), l.ink)
            if sub > 0 { write(all[n].sub, CGRect(x: r.maxX - sub - 8, y: r.minY + 7, width: sub, height: 15), .systemFont(ofSize: 11), l.soft, .right) }
            l.rule.setFill(); CGRect(x: 0, y: r.maxY - 1, width: r.width, height: 1).fill(using: .sourceOver)
        }
        l.rule.setFill(); CGRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill(using: .sourceOver)
    }
    override func mouseDown(with e: NSEvent) {
        let n = Int((convert(e.locationInWindow, from: nil).y + offset) / Size.row)
        guard main.isCurrent, main.board.rows.indices.contains(n) else { return }
        main.finishTyping()
        if !main.isAsked, main.board.rows.indices.contains(n) { main.board.choose?(main.board.rows[n].id) }
    }
}
/// What stands over the columns.
private final class BoardHeads: NSView {
    unowned let main: BoardBody
    init(_ b: BoardBody) { main = b; super.init(frame: .zero); setAccessibilityElement(false) }
    required init?(coder: NSCoder) { fatalError("not from a file") }
    override var isFlipped: Bool { true }
    private var offset: CGFloat { main.enclosingScrollView?.contentView.bounds.minX ?? 0 }
    override func draw(_ dirty: NSRect) {
        let l = main.look
        for (n, c) in main.board.columns.enumerated() {
            let r = CGRect(x: main.left(n) - offset, y: 0, width: c.width, height: bounds.height)
            guard r.intersects(bounds) else { continue }
            if main.at?.column == n { l.accent.withAlphaComponent(0.16).setFill(); r.fill(using: .sourceOver) }
            write(c.title, CGRect(x: r.minX + 4, y: c.sub.isEmpty ? 16 : 7, width: r.width - 8, height: 18), .systemFont(ofSize: 12, weight: .semibold), c.headWords == nil ? l.ink : l.accent, .center)
            write(c.sub, CGRect(x: r.minX + 3, y: 25, width: r.width - 6, height: 16), .systemFont(ofSize: 10.5), l.soft, .center)
        }
        l.rule.setFill(); CGRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill(using: .sourceOver)
    }
    override func mouseDown(with e: NSEvent) {
        let x = convert(e.locationInWindow, from: nil).x + offset
        guard main.isCurrent, let n = main.column(at: x), main.board.columns[n].headWords != nil else { return }
        let id = main.board.columns[n].id
        main.press(head: id)
    }
}

final class BoardBody: NSView {
    private let model: DeskModel
    fileprivate(set) var board = Board(key: "", name: "", rows: [], columns: [], cell: { _, _ in .init(text: "") })
    fileprivate var look = BoardLook()
    fileprivate var edges: [CGFloat] = [0]
    private(set) var at: (row: Int, column: Int)?
    /// What is being typed, with everything that is needed to take it, even when the table shows something else already.
    private var entry: (row: ID, column: ID, text: String, isBad: Bool, take: (ID, ID, String) -> String?)?
    private var cells: [NSAccessibilityElement] = [], cellsFor = ""
    var isTyping: Bool { entry != nil }
    /// The page it was made for. While that page fades away, its table must not take what is meant for the next one.
    private let page: Section
    var isCurrent: Bool { model.section == page && model.isOpen }
    /// The entry before was taken and put up a question of its own: nothing else opens then.
    fileprivate var isAsked: Bool { model.sheet != nil }
    init(_ m: DeskModel) { model = m; page = m.section; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("not from a file") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { isCurrent }
    /// The keys go to the new table at once, unless a field has them.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let w = window, isCurrent, w.firstResponder === w || w.firstResponder is BoardBody { w.makeFirstResponder(self) }
    }

    fileprivate func left(_ n: Int) -> CGFloat { edges[n] }
    fileprivate func column(at x: CGFloat) -> Int? { board.columns.indices.first { edges[$0] <= x && x < edges[$0 + 1] } }
    private func box(_ r: Int, _ c: Int) -> CGRect { CGRect(x: edges[c], y: CGFloat(r) * Size.row, width: board.columns[c].width, height: Size.row) }
    fileprivate func fit() {
        let clip = enclosingScrollView?.contentView.bounds.size ?? .zero
        let s = CGSize(width: max(edges.last ?? 0, clip.width), height: max(CGFloat(board.rows.count) * Size.row, clip.height))
        if frame.size != s { setFrameSize(s) }
    }
    /// True when it is another table.
    fileprivate func show(_ b: Board) -> Bool {
        let isNew = b.key != board.key
        // The chosen place stays with the pupil and the work, not with the line number
        let old = at.map { (board.rows[$0.row].id, board.columns[$0.column].id) }
        board = b
        edges = b.columns.reduce(into: [0]) { $0.append($0.last! + $1.width) }
        if isNew { at = nil } else if let old, let r = b.rows.firstIndex(where: { $0.id == old.0 }), let c = b.columns.firstIndex(where: { $0.id == old.1 }) { at = (r, c) } else { at = nil }
        if at == nil, let c = b.columns.firstIndex(where: { $0.kind != .fixed }), !b.rows.isEmpty { at = (0, c) }
        cellsFor = ""
        fit()
        needsDisplay = true
        return isNew
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        guard !board.rows.isEmpty, !board.columns.isEmpty else { return }
        let first = max(0, Int(dirty.minY / Size.row)), last = min(board.rows.count, Int(dirty.maxY / Size.row) + 1), isHere = window?.firstResponder === self
        guard first < last else { return }
        for r in first..<last {
            let line = CGRect(x: dirty.minX, y: CGFloat(r) * Size.row, width: dirty.width, height: Size.row)
            if r % 2 == 1 { look.stripe.setFill(); line.fill(using: .sourceOver) }
            look.rule.setFill(); CGRect(x: dirty.minX, y: line.maxY - 1, width: dirty.width, height: 1).fill(using: .sourceOver)
            for c in board.columns.indices where edges[c] < dirty.maxX && edges[c + 1] > dirty.minX {
                let b = box(r, c), x = board.cell(board.rows[r].id, board.columns[c].id)
                look.rule.setFill(); CGRect(x: b.maxX - 1, y: b.minY, width: 1, height: b.height).fill(using: .sourceOver)
                let typed = entry.flatMap { $0.row == board.rows[r].id && $0.column == board.columns[c].id ? $0 : nil }
                if let typed {
                    (typed.isBad ? look.alarm : look.accent).withAlphaComponent(0.22).setFill(); b.fill(using: .sourceOver)
                    write(typed.text + "|", CGRect(x: b.minX + 4, y: b.minY + 5, width: b.width - 8, height: 18), .monospacedDigitSystemFont(ofSize: 13, weight: .semibold), look.ink, .center)
                } else {
                    write(x.text, CGRect(x: b.minX + 4, y: b.minY + 5, width: b.width - 8, height: 18), .monospacedDigitSystemFont(ofSize: 13, weight: x.tone == .strong || x.tone == .alarm ? .semibold : .regular), look.color(x.tone), .center)
                }
                if let a = at, a == (r, c) {
                    let p = NSBezierPath(roundedRect: b.insetBy(dx: 1.5, dy: 1.5), xRadius: 4, yRadius: 4)
                    p.lineWidth = isHere ? 2 : 1
                    (typed?.isBad == true ? look.alarm : look.accent).withAlphaComponent(isHere ? 1 : 0.55).setStroke()
                    p.stroke()
                }
            }
        }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { finishTyping(); needsDisplay = true; return true }
    override func viewWillMove(toWindow w: NSWindow?) { if w == nil { finishTyping() }; super.viewWillMove(toWindow: w) }

    // MARK: Entries

    private func refresh() { needsDisplay = true; superview?.superview?.superview?.subviews.forEach { $0.needsDisplay = true } }
    private func go(_ r: Int, _ c: Int) {
        guard board.rows.indices.contains(r), board.columns.indices.contains(c) else { return }
        at = (r, c)
        scrollToVisible(box(r, c).insetBy(dx: -8, dy: -4))
        refresh()
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }
    private func move(_ dr: Int, _ dc: Int) {
        guard let a = at else { return }
        go(min(max(a.row + dr, 0), board.rows.count - 1), min(max(a.column + dc, 0), board.columns.count - 1))
    }
    /// False when it was refused: then it stays to be put right.
    @discardableResult private func take() -> Bool {
        guard let e = entry else { return true }
        entry = nil
        if let why = e.take(e.row, e.column, e.text) {
            entry = e
            entry?.isBad = true
            model.typing = self
            model.say(why)
            refresh()
            return false
        }
        refresh()
        return true
    }
    /// The table goes away, or something else needs what is typed.
    func finishTyping() {
        guard let e = entry else { return }
        entry = nil
        refresh()
        if let why = e.take(e.row, e.column, e.text) { model.messages.append("“\(e.text)” was not entered. \(why)") }
    }
    fileprivate func press(head id: ID) { guard isCurrent else { return }; finishTyping(); if !isAsked { board.head?(id) } }
    func cancelTyping() { entry = nil; refresh() }
    private func put(_ text: String) -> Bool {
        guard let a = at, !board.cell(board.rows[a.row].id, board.columns[a.column].id).isFixed else { NSSound.beep(); return false }
        if let why = board.enter(board.rows[a.row].id, board.columns[a.column].id, text) { model.say(why); return false }
        return true
    }
    override func keyDown(with e: NSEvent) {
        guard isCurrent else { return }
        guard let a = at, !e.modifierFlags.contains(.command), !e.modifierFlags.contains(.control) else { return super.keyDown(with: e) }
        switch e.keyCode {
        case 126: if take() { move(-1, 0) }
        case 125, 36, 76: if board.columns[a.column].kind == .fixed, e.keyCode != 125 { board.click?(board.rows[a.row].id, board.columns[a.column].id) } else if take() { move(1, 0) }
        case 123: if take() { move(0, -1) }
        case 124: if take() { move(0, 1) }
        case 48:
            guard take() else { return }
            let back = e.modifierFlags.contains(.shift)
            if a.column == (back ? 0 : board.columns.count - 1) { if back { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) } } else { move(0, back ? -1 : 1) }
        case 116: if take() { move(-10, 0) }
        case 121: if take() { move(10, 0) }
        case 53: if entry != nil { cancelTyping() } else { super.keyDown(with: e) }
        case 51, 117:
            if entry != nil { entry!.text.removeLast(); entry!.isBad = false; if entry!.text.isEmpty { entry = nil }; refresh() } else if board.columns[a.column].kind != .fixed { _ = put("") }
        default: guard let s = e.characters, !s.isEmpty, s.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) }) else { return super.keyDown(with: e) }; type(s)
        }
    }
    private func type(_ s: String) {
        guard let a = at else { return }
        switch board.columns[a.column].kind {
        case .fixed: NSSound.beep()
        case .keys: if put(s) { move(1, 0) }
        case .typed(let alone):
            if entry == nil, alone.contains(s.lowercased()) { if put(s) { move(1, 0) }; return }
            guard !board.cell(board.rows[a.row].id, board.columns[a.column].id).isFixed else { NSSound.beep(); return }
            if entry == nil { entry = (board.rows[a.row].id, board.columns[a.column].id, "", false, board.enter); model.typing = self }
            guard entry!.text.count + s.count <= 12 else { NSSound.beep(); return }
            entry!.text += s
            entry!.isBad = false
            refresh()
        }
    }

    // MARK: The mouse

    private func place(_ e: NSEvent) -> (Int, Int)? {
        let p = convert(e.locationInWindow, from: nil), r = Int(p.y / Size.row)
        guard board.rows.indices.contains(r), let c = column(at: p.x) else { return nil }
        return (r, c)
    }
    override func mouseDown(with e: NSEvent) {
        guard isCurrent, let p = place(e) else { return }
        guard take(), !isAsked else { return }
        window?.makeFirstResponder(self)
        guard board.rows.indices.contains(p.0), board.columns.indices.contains(p.1) else { return }
        go(p.0, p.1)
        if board.columns[p.1].kind == .fixed { board.click?(board.rows[p.0].id, board.columns[p.1].id) }
    }
    override func menu(for e: NSEvent) -> NSMenu? {
        guard isCurrent, let p = place(e), take(), !isAsked, board.rows.indices.contains(p.0) else { return nil }
        go(p.0, p.1)
        guard !board.cell(board.rows[p.0].id, board.columns[p.1].id).isFixed, let all = board.menu?(board.rows[p.0].id, board.columns[p.1].id), !all.isEmpty else { return nil }
        let m = NSMenu()
        for (t, go) in all { m.addItem(ActionItem(t) { go() }) }
        return m
    }

    // MARK: For VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { board.name }
    override func accessibilityChildren() -> [Any]? {
        let seen = visibleRect, first = max(0, Int(seen.minY / Size.row) - 5), last = min(board.rows.count, Int(seen.maxY / Size.row) + 6), key = "\(first) \(last) \(model.editor.revision) \(board.key)"
        if key == cellsFor { return cells }
        cellsFor = key
        cells = board.columns.enumerated().compactMap { n, c in
            guard let w = c.headWords else { return nil }
            let e = BoardCell { [weak self] in self?.press(head: c.id) }
            e.setAccessibilityLabel(w)
            e.setAccessibilityFrameInParentSpace(.zero)
            return e
        }
        if first < last {
            for r in first..<last {
                let row = board.rows[r]
                for (n, c) in board.columns.enumerated() {
                    let x = board.cell(row.id, c.id)
                    let e = BoardCell { [weak self] in
                        guard let self, self.isCurrent, self.take(), !self.isAsked else { return }
                        self.window?.makeFirstResponder(self)
                        self.go(r, n)
                        if c.kind == .fixed { self.board.click?(row.id, c.id) }
                    }
                    e.setAccessibilityLabel("\(row.title), \(c.title): \(x.words ?? (x.text.isEmpty ? "empty" : x.text))")
                    let b = box(r, n)
                    e.setAccessibilityFrameInParentSpace(NSRect(x: b.minX, y: bounds.height - b.maxY, width: b.width, height: b.height))
                    cells.append(e)
                }
            }
        }
        for e in cells { e.setAccessibilityParent(self); e.setAccessibilityRole(.button) }
        return cells
    }
}
private final class BoardCell: NSAccessibilityElement {
    private let press: @MainActor () -> Void
    init(_ p: @escaping @MainActor () -> Void) { press = p; super.init() }
    override func accessibilityPerformPress() -> Bool { let p = press; MainActor.assumeIsolated { p() }; return true }
    override func isAccessibilityEnabled() -> Bool { true }
}
