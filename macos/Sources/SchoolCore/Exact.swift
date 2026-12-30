import Foundation

/// A fraction of whole numbers that is never negative and never rounded. Small ones are quick; those that do not fit into 64 bits go on with numbers of any length.
public struct Exact: Sendable {
    private enum Value: Sendable { case small(Int, Int), large(Big, Big) }
    private let value: Value
    private init(_ v: Value) { value = v }

    /// `d` is more than 0.
    public init(_ n: Int, _ d: Int = 1) {
        precondition(n >= 0 && d > 0, "A fraction here is never negative")
        let g = Self.gcd(n, d)
        value = .small(n / g, d / g)
    }
    private static func gcd(_ a: Int, _ b: Int) -> Int { var (a, b) = (a, b); while b != 0 { (a, b) = (b, a % b) }; return max(a, 1) }
    private var large: (n: Big, d: Big) { switch value { case .small(let n, let d): (Big(n), Big(d)); case .large(let n, let d): (n, d) } }

    public static func + (a: Exact, b: Exact) -> Exact {
        if case .small(let n, let d) = a.value, case .small(let m, let e) = b.value {
            let (x, o1) = n.multipliedReportingOverflow(by: e), (y, o2) = m.multipliedReportingOverflow(by: d), (z, o3) = d.multipliedReportingOverflow(by: e), (s, o4) = x.addingReportingOverflow(y)
            if !o1, !o2, !o3, !o4 { return Exact(s, z) }
        }
        let (p, q) = (a.large, b.large)
        return Exact(.large(p.n * q.d + q.n * p.d, p.d * q.d))
    }
    public static func * (a: Exact, b: Exact) -> Exact {
        if case .small(let n, let d) = a.value, case .small(let m, let e) = b.value {
            let (x, o1) = n.multipliedReportingOverflow(by: m), (y, o2) = d.multipliedReportingOverflow(by: e)
            if !o1, !o2 { return Exact(x, y) }
        }
        let (p, q) = (a.large, b.large)
        return Exact(.large(p.n * q.n, p.d * q.d))
    }
    /// `n` is more than 0.
    public static func / (a: Exact, n: Int) -> Exact { a * Exact(1, n) }
    public static func == (a: Exact, b: Exact) -> Bool {
        if case .small(let n, let d) = a.value, case .small(let m, let e) = b.value { return n == m && d == e }
        let (p, q) = (a.large, b.large)
        return !(p.n * q.d < q.n * p.d) && !(q.n * p.d < p.n * q.d)
    }

    /// The nearest number with so many places after the point, in hundredths; a half goes up. 69.5 with 0 places is 7000.
    public func rounded(places: Int) -> Int {
        let ten = [1, 10, 100][min(max(places, 0), 2)]
        // The largest q with 2·q·d ≤ 2·ten·n + d
        return floor(times: 2 * ten, plusOne: true, over: 2) * (100 / ten)
    }
    /// The largest whole q with over·q·d ≤ times·n (+ d).
    private func floor(times: Int, plusOne: Bool, over: Int) -> Int {
        let (n, d) = large, top = n * Big(times) + (plusOne ? d : Big(0)), low = d * Big(over)
        var (a, z) = (0, 1)
        while !(top < low * Big(z)), z < 1 << 61 { z <<= 1 }
        while z - a > 1 { let m = a + (z - a) / 2; if top < low * Big(m) { z = m } else { a = m } }
        return a
    }
    /// For the explanation: the fraction itself when it is short, and always its beginning as a decimal number, cut and not rounded.
    public var words: String {
        if case .small(let n, let d) = value, d > 1, d < 1_000_000, n < 100_000_000 { return "\(n)⁄\(d) = \(decimal)" }
        return decimal
    }
    /// Its beginning as a decimal number, cut and not rounded, with … when it goes on.
    public var decimal: String {
        let six = floor(times: 1_000_000, plusOne: false, over: 1), rest = Day.pad(six % 1_000_000, 6)
        let isWhole = Exact(six, 1_000_000) == self
        var f = rest
        if isWhole { while f.last == "0" { f.removeLast() } }
        return String(six / 1_000_000) + (f.isEmpty ? "" : "." + f) + (isWhole ? "" : "…")
    }
}
extension Exact: Equatable {}

/// A whole number of any length, 32 bits in a piece, the lowest first.
struct Big: Sendable {
    private var p: [UInt32]
    private init(_ p: [UInt32]) { self.p = p; while self.p.last == 0 { self.p.removeLast() } }
    init(_ n: Int) { let u = UInt64(n); self.init([UInt32(truncatingIfNeeded: u), UInt32(u >> 32)]) }
    static func + (a: Big, b: Big) -> Big {
        var out: [UInt32] = [], carry: UInt64 = 0
        out.reserveCapacity(max(a.p.count, b.p.count) + 1)
        for i in 0..<max(a.p.count, b.p.count) {
            carry += UInt64(i < a.p.count ? a.p[i] : 0) + UInt64(i < b.p.count ? b.p[i] : 0)
            out.append(UInt32(truncatingIfNeeded: carry))
            carry >>= 32
        }
        out.append(UInt32(carry))
        return Big(out)
    }
    static func * (a: Big, b: Big) -> Big {
        guard !a.p.isEmpty, !b.p.isEmpty else { return Big([]) }
        var out = [UInt32](repeating: 0, count: a.p.count + b.p.count)
        for i in a.p.indices {
            var carry: UInt64 = 0
            for j in b.p.indices {
                let t = UInt64(a.p[i]) * UInt64(b.p[j]) + UInt64(out[i + j]) + carry
                out[i + j] = UInt32(truncatingIfNeeded: t)
                carry = t >> 32
            }
            out[i + b.p.count] = UInt32(carry)
        }
        return Big(out)
    }
    static func < (a: Big, b: Big) -> Bool {
        if a.p.count != b.p.count { return a.p.count < b.p.count }
        for i in a.p.indices.reversed() where a.p[i] != b.p[i] { return a.p[i] < b.p[i] }
        return false
    }
}
