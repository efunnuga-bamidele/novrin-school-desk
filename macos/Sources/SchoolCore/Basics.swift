import Foundation

public typealias ID = Int

/// Something is not done, in words for the user.
public struct Refusal: Error, Equatable, LocalizedError, Sendable {
    public let text: String
    public init(_ text: String) { self.text = text }
    public var errorDescription: String? { text }
}

public enum Limits {
    public static let text = 200, note = 4_000
    public static let bytes = 20_000_000, fileLines = 100_000, columns = 50
    public static let file = 300_000_000
    public static let pupils = 10_000, classes = 1_000, courses = 10_000, marks = 2_000_000, entries = 6_000_000
    /// For one course.
    public static let works = 300, homework = 1_000
    /// Different highest points in one course: they are the denominators of its fractions.
    public static let highs = 40
    public static let parts = 12, steps = 30, few = 60, some = 2_000
    /// Hundredths.
    public static let points = 100_000, weight = 100_000
    public static let lessons = 6_000, wants = 3_000, perWeek = 60
    public static let logo = 1_500_000
    /// Numbers of things fit into 31 bits.
    public static let id = 2_000_000_000
}

/// Points, weights and percents are whole hundredths.
public enum Numbers {
    /// `17.5`, without needless zeros but with at least `least` places.
    public static func text(_ n: Int, least: Int = 0, comma: Bool = false) -> String {
        let m = n.magnitude, whole = String(m / 100), rest = Day.pad(Int(m % 100), 2)
        var f = rest
        while f.count > least, f.last == "0" { f.removeLast() }
        return (n < 0 ? "−" : "") + whole + (f.isEmpty ? "" : (comma ? "," : ".") + f)
    }
    /// A number that is not negative, with a point or a comma and at most two places. Nothing is guessed or rounded.
    public static func read(_ s: String) -> Int? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        let p = t.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(p.count), let whole = Day.digits(p[0]), whole <= 10_000_000 else { return nil }
        guard p.count == 2 else { return whole * 100 }
        guard (1...2).contains(p[1].count), let f = Day.digits(p[1]) else { return nil }
        return whole * 100 + (p[1].count == 1 ? f * 10 : f)
    }
    /// A whole number in a range.
    public static func whole(_ s: String, _ range: ClosedRange<Int>) -> Int? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count < 10, let n = Day.digits(t), range.contains(n) else { return nil }
        return n
    }
    /// `08:15` or `8.15` as minutes since midnight.
    public static func time(_ s: String) -> Int? {
        let p = s.trimmingCharacters(in: .whitespaces).split(omittingEmptySubsequences: false) { ":.".contains($0) }
        guard p.count == 2, (1...2).contains(p[0].count), p[1].count == 2, let h = Day.digits(p[0]), let m = Day.digits(p[1]), h < 24, m < 60 else { return nil }
        return h * 60 + m
    }
    public static func time(_ m: Int) -> String { Day.pad(m / 60, 2) + ":" + Day.pad(m % 60, 2) }
    /// 1st, 2nd, 3rd, 4th, 11th
    public static func ordinal(_ n: Int) -> String {
        let end = (11...13).contains(n % 100) ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th"
        return "\(n)\(end)"
    }
    public static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }
}
