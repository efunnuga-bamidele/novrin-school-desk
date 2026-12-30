import NovrinUI
import SchoolCore
import SwiftUI

struct SettingsPage: View {
    let model: DeskModel, files: Files
    private var s: Settings { model.document.settings }
    private func set(_ title: String, _ body: (inout Settings) -> Void) { model.attempt { try $0.change(title) { body(&$0.settings) } } }
    var body: some View {
        Scroll(title: "Settings") {
            Pane(title: "Whose data these are") {
                Note("These are data about children. They are only on this Mac, in one file of this app. The app has no internet connection and sends nothing.")
                Hint(text: model.isProtected ? "The file, its older versions and new safe copies are encrypted with your password." : "The file is not encrypted: whoever can use your account on this Mac can read it. Set a password, or turn on FileVault in System Settings, Privacy & Security.", isBad: !model.isProtected)
                Flow {
                    if model.isProtected {
                        Button("Cover the Window Now") { model.cover() }
                        Button("Change the Password…") { model.sheet = .password(.change) }
                        Button("Take It Away…") { model.sheet = .password(.end) }
                    } else { Button("Set a Password…") { model.sheet = .password(.set) } }
                    Button("Show the File in Finder") { files.show(model.keeper.file) }
                }
                .modifier(PaneButton()).disabled(model.isBusy)
                if model.isProtected { SettingLine(title: "Cover the window after", note: "Without use. Also when the Mac sleeps or its screen is locked. Your work stays as it is behind the cover.") { Choice("Cover the window after", [0, 2, 5, 10, 20, 30, 60].map { ($0, $0 == 0 ? "Never" : "\($0) minutes") } + ([0, 2, 5, 10, 20, 30, 60].contains(s.coverAfter) ? [] : [(s.coverAfter, "\(s.coverAfter) minutes")]), s.coverAfter) { x in set("Change Covering") { $0.coverAfter = x } }.fixedSize() } }
            }
            Pane(title: "How things are written") {
                SettingLine(title: "Decimals", note: "You can type a point or a comma at any time.") { Choice("Decimals", [(false, "72.5"), (true, "72,5")], s.comma) { x in set("Change Decimals") { $0.comma = x } }.fixedSize() }
                SettingLine(title: "Names of pupils", note: "Lists are always sorted by last name.") { Choice("Names of pupils", [(false, "First name in front"), (true, "Last name in front")], s.lastFirst) { x in set("Change Names") { $0.lastFirst = x } }.fixedSize() }
                SettingLine(title: "Paper") { Choice("Paper", [(false, "A4"), (true, "US Letter")], s.letterPaper) { x in set("Change Paper") { $0.letterPaper = x } }.fixedSize() }
                SettingLine(title: "Position in the class", note: "Shown on cards of open terms, such as 3rd of 28. Many schools have given this up; it is off unless you want it.") { Toggle("Position in the class", isOn: Binding { s.positions } set: { x in set("Change Positions") { $0.positions = x } }).labelsHidden().toggleStyle(.switch) }
            }
            Pane(title: "Safe copy") {
                Note("Your data is only on this Mac. A safe copy is one file with everything. Keep one on another disk. " + (model.isProtected ? "It has the same password as now." : "It is not encrypted."))
                Flow {
                    Button("Save a Safe Copy…") { files.saveCopy() }
                    Button("Bring Back…") { files.pickCopy() }
                }
                .modifier(PaneButton()).disabled(model.isBusy)
            }
            Pane(title: "Earlier versions") {
                Note(model.copies.isEmpty ? "None yet. The app makes them by itself while you work." : "The app makes them by itself, at most one an hour, and keeps the newest and one for each of the latest days.")
                CopyList(model: model, button: "Bring Back…") { c in
                    Task { do { try await model.ask(toRestore: c.url, name: "the version of \(CopyList.words(c))") } catch Trouble.password { model.sheet = .open(c.url) } catch { model.messages.append("This version cannot be opened: \(error.localizedDescription)") } }
                }
            }
            Pane(title: "Tables for other programs") {
                Button("Save Everything as CSV…") { files.saveTables() }.modifier(PaneButton()).disabled(model.isBusy)
                Note("A new folder with tables of pupils, classes, marks, results, registers, homework and timetable. Numbers, Excel and others open them. No text in them can work as a formula. They are not encrypted.")
            }
            Pane(title: "What this app does not do") {
                Note("It sends no messages and no cards to anybody. It has no several users at once, no fees and no photographs. Its averages follow the ways of counting that you choose; whether these are the rules of your school is for you to check.")
            }
        }
        .onAppear { model.lookForCopies() }
    }
}
/// The older copies with their day.
struct CopyList: View {
    let model: DeskModel, button: String
    let use: (Keeper.Copy) -> Void
    var body: some View {
        ForEach(model.copies) { c in
            HStack { Text(verbatim: Self.words(c)).font(.system(size: 13)).monospacedDigit(); Spacer(); Button(button) { use(c) }.modifier(PaneButton()).accessibilityLabel("\(button) \(Self.words(c))") }
        }
    }
    static func words(_ c: Keeper.Copy) -> String { Day(text: String(c.stamp.prefix(10))).map { "\($0.short), \(c.stamp.dropFirst(11).prefix(5).replacingOccurrences(of: ".", with: ":"))" } ?? c.stamp }
}
