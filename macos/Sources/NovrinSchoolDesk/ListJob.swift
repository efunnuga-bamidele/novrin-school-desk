import Foundation
import Observation
import SchoolCore

/// A list of pupils from a file, while it is looked at.
@MainActor @Observable final class ListJob: Identifiable {
    let id = UUID()
    let file: String, data: Data
    private(set) var list: PupilList
    private(set) var lines: [PupilList.Line] = []
    private(set) var isLooking = false
    var letters: Letters?
    var separator: String?
    var from: Day
    var makes = true
    /// Lines that somebody took out or put in by hand.
    var other: Set<Int> = []
    var problem: String?
    @ObservationIgnored private var turn = 0
    let document: Document, year: Int
    init(file: String, data: Data, list: PupilList, document: Document, year: Int, from: Day) { (self.file, self.data, self.list, self.document, self.year, self.from) = (file, data, list, document, year, from) }

    func isWanted(_ l: PupilList.Line) -> Bool { l.problems.isEmpty && (other.contains(l.id) ? l.isDouble : !l.isDouble) }
    var wanted: [PupilList.Line] { lines.filter(isWanted) }
    func change(_ body: (inout PupilList) -> Void) { body(&list); look() }
    /// The columns stay as they were set when only the letters change.
    func readAgain() {
        do throws(Refusal) {
            var new = try PupilList(data, letters: letters, separator: separator)
            if new.columns.count == list.columns.count { (new.columns, new.hasHead) = (list.columns, list.hasHead); new.lookAtDays() }
            (list, problem, other) = (new, nil, [])
            look()
        } catch { problem = error.text }
    }
    /// Beside the window: a list can have many thousand lines.
    func look() {
        turn += 1
        let now = turn, l = list, d = document, y = year
        isLooking = true
        Task {
            let new = (try? await apart { l.lines(for: d, year: y) }) ?? []
            guard now == turn else { return }
            (lines, isLooking) = (new, false)
        }
    }
}
