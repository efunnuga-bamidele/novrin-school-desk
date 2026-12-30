import NovrinUI
import SchoolCore
import SwiftUI

/// How a result comes about: every mark, every weight, and the rounding at the end.
struct ExplainView: View {
    let model: DeskModel, pupil: ID, subject: ID
    var body: some View {
        let d = model.document, comma = d.settings.comma
        if let b = model.book, let r = b.result(pupil, subject: subject) {
            let p = b.frame.pupils[id: pupil], places = b.frame.classes[id: r.klass].flatMap { b.frame.scales[id: $0.scale] }?.places ?? 0
            Reading(model: model, title: "\(b.frame.subjects[id: subject]?.name ?? "?"): \(p?.name(lastFirst: b.frame.lastFirst) ?? "?")") {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Say.result(r, comma: comma)).font(.system(size: 30, weight: .semibold)).monospacedDigit()
                    if let s = r.step { Note(s.remark) }
                    Spacer()
                    Note(b.term.name + (b.term.isClosed ? ", closed" : ""))
                }
                if let t = r.trouble { Hint(text: t) }
                if !r.gaps.isEmpty { VStack(alignment: .leading, spacing: 3) { Hint(text: "Not everything is there yet:"); ForEach(r.gaps, id: \.self) { Note("• " + $0) } } }
                ForEach(r.parts, id: \.part.id) { x in part(x, comma) }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Put together").font(.system(size: 13.5, weight: .semibold))
                    let used = r.parts.filter { $0.value != nil }
                    if used.isEmpty { Note("Nothing counts yet, so there is no result.") } else {
                        Note(used.map { "\(value($0.value.map { $0 * Exact(100) }, comma)) % × \(Numbers.text($0.part.weight, comma: comma))" }.joined(separator: " + ") + ", divided by \(Numbers.text(r.weights.used, comma: comma))")
                        if r.weights.used != r.weights.all { Note("Parts without a value are left out, and the others count for them.") }
                        Text("= \(value(r.exact, comma)) %, rounded once at the end to \(Numbers.count(places, "decimal")): \(r.rounded.map { Say.percent($0, comma: comma) } ?? "–")").font(.system(size: 13.5, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        if let s = r.step { Note("The grade comes from the rounded number: from \(Say.percent(s.from, comma: comma)) on it is \(s.grade).") }
                        Note("Exactly in the middle is rounded up.")
                    }
                }
            }
        } else { Reading(model: model, title: "No result", height: 80) { Note("This pupil has no result in this subject any more.") } }
    }
    private func value(_ e: Exact?, _ comma: Bool) -> String { e.map { comma ? $0.words.replacingOccurrences(of: ".", with: ",") : $0.words } ?? "–" }
    private func part(_ x: PartLine, _ comma: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(verbatim: "\(x.part.name), weight \(Numbers.text(x.part.weight, comma: comma))").font(.system(size: 13.5, weight: .semibold)); Spacer(); Text(x.value == nil ? "no value" : "\(value(x.value.map { $0 * Exact(100) }, comma)) %").font(.system(size: 13.5, weight: .semibold)).monospacedDigit() }
            Note(x.part.byPoints ? "All points added up, divided by all highest points." : "Each work in percent, then their average by weight.")
            if x.works.isEmpty { Note("No work yet.") }
            ForEach(x.works, id: \.work) { w in
                HStack(spacing: 10) {
                    Text(verbatim: w.title).lineLimit(1).frame(width: 190, alignment: .leading)
                    Text(w.mark == nil ? "–" : { if case .points = w.mark! { "\(Say.mark(w.mark, comma: comma)) of \(Numbers.text(w.highest, comma: comma))" } else { Say.mark(w.mark) } }()).monospacedDigit().frame(width: 110, alignment: .leading)
                    Text(x.part.byPoints ? "" : "weight \(Numbers.text(w.weight, comma: comma))").frame(width: 90, alignment: .leading)
                    Text(say(w.use)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12.5)).foregroundStyle(w.use == .counted ? Tone.ink : Tone.inkSecondary).accessibilityElement(children: .combine)
            }
        }
        .padding(12).background(Tone.ink.opacity(0.04), in: .rect(cornerRadius: 10))
    }
    private func say(_ u: WorkLine.Use) -> String { switch u { case .counted: "counts"; case .missingAsZero: "missing, counts as 0"; case .missingLeftOut: "missing, left out"; case .excused: "excused, left out"; case .notEntered: "not entered yet, left out"; case .noWeight: "weight 0, does not count" } }
}
struct OverallView: View {
    let model: DeskModel, pupil: ID
    var body: some View {
        let d = model.document, comma = d.settings.comma
        if let b = model.book, b.home(pupil) != nil {
            let all = b.results(pupil), m = b.overall(pupil), p = b.frame.pupils[id: pupil]
            Reading(model: model, title: "Overall: \(p?.name(lastFirst: b.frame.lastFirst) ?? "?")", height: 400) {
                Text(Say.mean(m, comma: comma)).font(.system(size: 30, weight: .semibold)).monospacedDigit()
                Note("The exact results of all subjects, each times the weight of its subject, divided by all these weights, and rounded once at the end. So it can differ by one from a sum of the rounded results.")
                ForEach(all, id: \.subject) { r in
                    HStack(spacing: 10) {
                        Text(verbatim: b.frame.subjects[id: r.subject]?.name ?? "?").lineLimit(1).frame(width: 170, alignment: .leading)
                        Text(Say.result(r, comma: comma)).monospacedDigit().frame(width: 80, alignment: .leading)
                        Text(r.exact.map { let t = $0.decimal; return (comma ? t.replacingOccurrences(of: ".", with: ",") : t) + " %" } ?? "–").monospacedDigit().foregroundStyle(Tone.inkSecondary).frame(width: 110, alignment: .leading)
                        Text("weight \(Numbers.text(r.weight, comma: comma))").frame(width: 90, alignment: .leading)
                        Text(r.rounded == nil ? "no result yet, left out" : r.isFull ? "" : "not complete yet").lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 13)).accessibilityElement(children: .combine)
                }
                if let e = m.exact { Text("= \(comma ? e.words.replacingOccurrences(of: ".", with: ",") : e.words) %, rounded to \(m.rounded.map { Say.percent($0, comma: comma) } ?? "–")").font(.system(size: 13.5, weight: .medium)) }
                ForEach(m.gaps, id: \.self) { Note("• " + $0) }
                if b.frame.positions {
                    let q = b.position(pupil)
                    Note(q.place.map { "\(Numbers.ordinal($0)) of \(q.of) in the class. Equal results share a place." } ?? "No position: only pupils with complete results have one.")
                }
            }
        } else { Reading(model: model, title: "No result", height: 80) { Note("This pupil has no results in this term.") } }
    }
}
struct CorrectionsView: View {
    let model: DeskModel, t: Term
    private struct Line: Identifiable { var id: Int, c: Correction }
    var body: some View {
        let d = model.document, all = t.log.enumerated().reversed().map { Line(id: $0, c: $1) }
        Reading(model: model, title: "Corrections in \(t.name)", height: all.isEmpty ? 60 : 420) {
            if all.isEmpty { Note("None. Nothing has changed since the term was closed.") }
            Longer(all: all, step: 50) { l in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "\(model.day(at: l.c.at).long) · \(l.c.pupil == 0 ? "The whole term" : d.pupils[id: l.c.pupil].map(d.name) ?? "Removed pupil")").font(.system(size: 13, weight: .semibold))
                    Text(verbatim: l.c.reason).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(l.c.lines.enumerated()), id: \.offset) { Note($0.element.text) }
                }
                .padding(.bottom, 6)
            }
        }
    }
}
struct ReopenForm: View {
    let model: DeskModel, t: Term
    @State private var reason = ""
    var body: some View {
        Form(model: model, title: "Open \(t.name) again?", button: "Open Again", isReady: { !reason.isBlank }, go: { try model.edit { try $0.reopen(t.id, reason: reason, at: model.moment) }; return "\(t.name) is open again" }) {
            Note("For one wrong mark this is not needed: type the right one into the table, and you are asked for the reason.")
            Note("While the term is open, everything in it can change, and today’s names, scales and ways of counting are used. When you close it, every card that changed gets a note with this reason.")
            Labelled("Reason") { TextLine("Reason", $reason) }
            Hint(text: "The reason is printed on the cards that change. Name no child in it.", isBad: false)
        }
    }
}
