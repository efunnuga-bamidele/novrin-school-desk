import Foundation

/// What a new file begins with. Schools differ, so everything ready-made is called an example.
public enum Start {
    public static let example = " (example)"
    public static func document() -> Document {
        var d = Document()
        func counting(_ name: String, _ parts: [(String, Int, Bool)]) { let id = d.number(); d.countings.put(Counting(id: id, name: name + example, parts: parts.map { Part(id: d.number(), name: $0.0, weight: $0.1 * 100, byPoints: $0.2) })) }
        counting("Tests 40, exam 60", [("Tests", 40, false), ("Exam", 60, false)])
        counting("Tests 40, homework 20, exam 40", [("Tests", 40, false), ("Homework", 20, false), ("Exam", 40, false)])
        counting("Continuous assessment 40, exam 60, as often in Nigeria", [("Continuous assessment", 40, true), ("Exam", 60, true)])
        counting("All marks alike", [("Marks", 100, false)])
        func scale(_ name: String, _ places: Int, _ steps: [Step]) { d.scales.put(Scale(id: d.number(), name: name + example, places: places, steps: steps)) }
        scale("Percent", 0, [])
        scale("A to F", 0, [Step(9000, "A", "Excellent"), Step(8000, "B", "Good"), Step(7000, "C", "Satisfactory"), Step(6000, "D", "Sufficient"), Step(0, "F", "Fail")])
        scale("A1 to F9, as often in Nigeria", 0, [Step(7500, "A1", "Excellent"), Step(7000, "B2", "Very good"), Step(6500, "B3", "Good"), Step(6000, "C4", "Credit"), Step(5500, "C5", "Credit"), Step(5000, "C6", "Credit"), Step(4500, "D7", "Pass"), Step(4000, "E8", "Pass"), Step(0, "F9", "Fail")])
        for (n, e) in [("Ill", true), ("Family", true), ("School event", true), ("Skipped", false)] { d.reasons.put(Reason(id: d.number(), name: n, isExcused: e)) }
        d.cards.put(card("Report card" + example, &d))
        return d
    }
    public static func card(_ name: String, _ d: inout Document) -> Card {
        let id = d.number()
        let blocks = [
            Block(.head), Block(.title, text: "Report card"), Block(.pupil), Block(.marks, extras: [.parts, .grade, .words]), Block(.overall), Block(.attendance),
            Block(.remark, text: "Remark of the class teacher", slot: 0), Block(.remark, text: "Remark of the head", slot: 1), Block(.signatures, text: "Class teacher\nHead\nParent or guardian"), Block(.key),
        ]
        return Card(id: id, name: name, blocks: blocks.map { var b = $0; b.id = d.number(); return b })
    }
    /// Eight lessons with a break, to be changed.
    public static func periods(_ d: inout Document) -> [Period] {
        [("1", 480, 525, false), ("2", 525, 570, false), ("3", 570, 615, false), ("Break", 615, 640, true), ("4", 640, 685, false), ("5", 685, 730, false), ("6", 730, 775, false), ("Lunch", 775, 815, true), ("7", 815, 860, false), ("8", 860, 905, false)].map { Period(id: d.number(), name: $0.0, from: $0.1, to: $0.2, isBreak: $0.3) }
    }
}
