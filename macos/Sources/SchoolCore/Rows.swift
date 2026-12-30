import Foundation

/// Many things with numbers, in the order of their numbers. Kept in small pieces that copies share, so that hundreds of steps for undo need little room.
public struct Rows<T: Identifiable & Equatable & Sendable>: Sendable, Equatable, RandomAccessCollection where T.ID == Int {
    private var pieces: [[T]] = []
    /// How many come before each piece.
    private var before: [Int] = []
    public private(set) var count = 0
    private static var size: Int { 256 }

    public init() {}
    /// Nil when a number is used twice.
    public init?(_ all: [T]) {
        var a = all
        if !zip(a, a.dropFirst()).allSatisfy({ $0.id < $1.id }) {
            a.sort { $0.id < $1.id }
            guard zip(a, a.dropFirst()).allSatisfy({ $0.id < $1.id }) else { return nil }
        }
        pieces = stride(from: 0, to: a.count, by: Self.size).map { Array(a[$0..<Swift.min($0 + Self.size, a.count)]) }
        number(from: 0)
    }
    private mutating func number(from n: Int) {
        before.removeSubrange(n...)
        var at = n == 0 ? 0 : before[n - 1] + pieces[n - 1].count
        for p in pieces[n...] { before.append(at); at += p.count }
        count = at
    }
    public var startIndex: Int { 0 }
    public var endIndex: Int { count }
    public subscript(i: Int) -> T {
        var (a, z) = (0, before.count)
        while z - a > 1 { let m = (a + z) / 2; if before[m] <= i { a = m } else { z = m } }
        return pieces[a][i - before[a]]
    }
    /// Quick over all.
    public func forEach(_ body: (T) throws -> Void) rethrows { for p in pieces { for x in p { try body(x) } } }
    private func place(_ id: Int) -> (piece: Int, at: Int, isThere: Bool) {
        var (a, z) = (0, pieces.count)
        while z - a > 1 { let m = (a + z) / 2; if pieces[m][0].id <= id { a = m } else { z = m } }
        guard a < pieces.count else { return (0, 0, false) }
        let p = pieces[a]
        var (l, r) = (0, p.count)
        while l < r { let m = (l + r) / 2; if p[m].id < id { l = m + 1 } else { r = m } }
        return (a, l, l < p.count && p[l].id == id)
    }
    /// The one with this number.
    public subscript(id id: Int) -> T? { let p = place(id); return p.isThere ? pieces[p.piece][p.at] : nil }
    /// In its place, new or instead of the one with the same number.
    public mutating func put(_ x: T) {
        guard !pieces.isEmpty else { pieces = [[x]]; number(from: 0); return }
        let p = place(x.id)
        if p.isThere { if pieces[p.piece][p.at] != x { pieces[p.piece][p.at] = x }; return }
        if p.piece == pieces.count - 1, p.at == pieces[p.piece].count, p.at >= Self.size { pieces.append([x]); number(from: pieces.count - 1); return }
        pieces[p.piece].insert(x, at: p.at)
        if pieces[p.piece].count > Self.size * 2 {
            let half = pieces[p.piece].count / 2, tail = Array(pieces[p.piece][half...])
            pieces[p.piece].removeSubrange(half...)
            pieces.insert(tail, at: p.piece + 1)
        }
        number(from: p.piece)
    }
    @discardableResult public mutating func remove(_ id: Int) -> T? {
        let p = place(id)
        guard p.isThere else { return nil }
        let x = pieces[p.piece].remove(at: p.at)
        if pieces[p.piece].isEmpty { pieces.remove(at: p.piece) }
        number(from: p.piece)
        return x
    }
    public mutating func removeAll(where isGone: (T) -> Bool) {
        var first: Int?
        for n in pieces.indices where pieces[n].contains(where: isGone) { pieces[n].removeAll(where: isGone); first = first ?? n }
        guard first != nil else { return }
        pieces.removeAll(where: \.isEmpty)
        number(from: 0)
    }
    /// Changes those that `body` changes.
    public mutating func update(_ body: (inout T) -> Void) {
        for n in pieces.indices { for i in pieces[n].indices { var x = pieces[n][i]; body(&x); if x != pieces[n][i] { pieces[n][i] = x } } }
    }
    public static func == (a: Rows, b: Rows) -> Bool { a.count == b.count && (a.pieces == b.pieces || a.elementsEqual(b)) }
}
extension Rows: Encodable where T: Encodable {
    public func encode(to e: any Encoder) throws { var c = e.unkeyedContainer(); for p in pieces { for x in p { try c.encode(x) } } }
}
extension Rows: Decodable where T: Decodable {
    public init(from d: any Decoder) throws {
        let c = try d.singleValueContainer()
        guard let r = Rows(try c.decode([T].self)) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "a number is used twice") }
        self = r
    }
}
