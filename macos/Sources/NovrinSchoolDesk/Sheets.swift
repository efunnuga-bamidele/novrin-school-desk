import NovrinUI
import SchoolCore
import SwiftUI

struct SheetView: View {
    let model: DeskModel, sheet: DeskModel.Sheet, files: Files
    var body: some View {
        let d = model.document
        Group {
            switch sheet {
            case .pupil(let p, let k): PupilForm(model: model, old: p, klass: k)
            case .move(let id): if let p = d.pupils[id: id] { MoveForm(model: model, p: p) }
            case .erase(let id): if let p = d.pupils[id: id] { EraseForm(model: model, p: p) }
            case .list(let j): ListForm(model: model, j: j)
            case .klass(let k): KlassForm(model: model, old: k)
            case .course(let c): CourseForm(model: model, old: c)
            case .without(let id): if let c = d.courses[id: id] { WithoutForm(model: model, c: c) }
            case .promote(let id): if let k = d.classes[id: id] { PromoteForm(model: model, k: k) }
            case .work(let w, let c): WorkForm(model: model, old: w, course: c)
            case .homework(let h, let c): HomeworkForm(model: model, old: h, course: c)
            case .year(let y): YearForm(model: model, old: y)
            case .nextYear(let id): if let y = d.years[id: id] { NextYearForm(model: model, y: y) }
            case .reopen(let id): if let t = d.years.flatMap(\.terms).first(where: { $0.id == id }) { ReopenForm(model: model, t: t) }
            case .corrections(let id): if let t = d.years.flatMap(\.terms).first(where: { $0.id == id }) { CorrectionsView(model: model, t: t) }
            case .subject(let x): SubjectForm(model: model, old: x)
            case .teacher(let x): TeacherForm(model: model, old: x)
            case .room(let x): RoomForm(model: model, old: x)
            case .reason(let x): ReasonForm(model: model, old: x)
            case .counting(let x): CountingForm(model: model, old: x)
            case .scale(let x): ScaleForm(model: model, old: x)
            case .card(let x): CardForm(model: model, old: x)
            case .plan(let x): PlanForm(model: model, old: x)
            case .lesson(let l, let p): if let p = d.plans[id: p] { LessonForm(model: model, plan: p, old: l) }
            case .wants(let id): if let p = d.plans[id: id] { WantsForm(model: model, p: p) }
            case .helper(let id): if let p = d.plans[id: id] { HelperForm(model: model, p: p) }
            case .explain(let p, let s): ExplainView(model: model, pupil: p, subject: s)
            case .overall(let p): OverallView(model: model, pupil: p)
            case .remarks(let p): RemarksForm(model: model, pupil: p).id(p)
            case .correct(let c): CorrectForm(model: model, c: c)
            case .ask(let a): AskForm(model: model, a: a)
            case .restore(let r): RestoreForm(model: model, r: r)
            case .password(let w): PasswordForm(model: model, word: w)
            case .open(let u): OpenForm(model: model, u: u)
            }
        }
        .padding(22).background(Tone.paper).foregroundStyle(Tone.ink)
        .disabled(model.isCovered)
        .overlay { if model.isCovered { CoverView(model: model) } }
        .environment(model).environment(\.skin, .light).environment(\.colorScheme, .light).environment(\.palette, model.section.palette).tint(model.section.palette.main)
    }
}
/// A form with its buttons. What the app refuses is said in the form, and nothing has changed then.
struct Form<Content: View>: View {
    let model: DeskModel, title: String, button: String
    var width: CGFloat = 460
    /// A long form scrolls inside this height.
    var height: CGFloat?
    /// What would be lost with Cancel.
    var loss: () -> String? = { nil }
    var isReady: () -> Bool = { true }
    /// Changes the document, or throws why not. The text is said afterwards.
    let go: () throws -> String?
    @ViewBuilder let content: Content
    @State private var problem: String?
    @State private var isLeaving = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: title).font(.system(size: 18, weight: .semibold)).lineLimit(2).accessibilityAddTraits(.isHeader)
            if let height { ScrollView { VStack(alignment: .leading, spacing: 14) { content }.frame(width: width - 18, alignment: .leading).padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: height) } else { content }
            if let problem { Hint(text: problem) }
            HStack {
                Spacer()
                Button("Cancel") { if loss() != nil { isLeaving = true } else { model.sheet = nil } }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction)
                Button(button) {
                    // A day that is still being typed is taken over when its field ends; only then is the form read
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    DispatchQueue.main.async { finish() }
                }
                .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!isReady() || !model.unread.isEmpty || model.isCovered)
            }
        }
        .frame(width: width)
        .onChange(of: loss(), initial: true) { model.loss = loss() }
        .alert(loss() ?? "", isPresented: $isLeaving) {
            Button("Leave Without It", role: .destructive) { model.sheet = nil }
            Button("Stay", role: .cancel) {}
        }
    }
    private func finish() {
        guard isReady(), model.unread.isEmpty, model.sheet != nil, !model.isCovered else { return }
        do { try model.finish(go) } catch { problem = error.localizedDescription }
    }
}
/// Something to read, with one button.
struct Reading<Content: View>: View {
    let model: DeskModel, title: String
    var width: CGFloat = 620, height: CGFloat = 460
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: title).font(.system(size: 18, weight: .semibold)).lineLimit(2).textSelection(.enabled).accessibilityAddTraits(.isHeader)
            ScrollView { VStack(alignment: .leading, spacing: 12) { content }.frame(width: width - 18, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: height)
            HStack { Spacer(); Button("Done") { model.sheet = nil }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction) }
        }
        .frame(width: width).onExitCommand { if !model.isCovered { model.sheet = nil } }
    }
}
struct Switch: View {
    let title: String
    @Binding var isOn: Bool
    init(_ t: String, _ b: Binding<Bool>) { (title, _isOn) = (t, b) }
    var body: some View { Toggle(isOn: $isOn) { Text(verbatim: title).font(.system(size: 13.5)) }.toggleStyle(.checkbox) }
}
extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var tidy: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
extension Array {
    mutating func swap(_ n: Int, by k: Int) { if indices.contains(n + k) { swapAt(n, n + k) } }
}
/// Up, down and away, for a line of a list in a form.
struct LineButtons: View {
    let name: String, n: Int, count: Int
    let move: (Int) -> Void, delete: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            IconButton("Move \(name) up", "chevron.up") { move(-1) }.disabled(n == 0).opacity(n == 0 ? 0.35 : 1)
            IconButton("Move \(name) down", "chevron.down") { move(1) }.disabled(n == count - 1).opacity(n == count - 1 ? 0.35 : 1)
            IconButton("Remove \(name)", "trash", action: delete)
        }
    }
}
extension DeskModel {
    /// Nobody, and everybody by name.
    func teachers(_ nobody: String = "Nobody") -> [(id: ID, text: String)] { [(0, nobody)] + document.teachers.sorted { Names.isBefore($0.name, $1.name) }.map { ($0.id, $0.name) } }
    func rooms(_ none: String = "No room") -> [(id: ID, text: String)] { [(0, none)] + document.rooms.sorted { Names.isBefore($0.name, $1.name) }.map { ($0.id, $0.name) } }
}
/// One out of a list that can be long: a search opens below.
struct FindOne: View {
    let title: String, all: [(id: ID, text: String)]
    @Binding var id: ID
    @Environment(DeskModel.self) private var model
    var body: some View { Labelled(title) { Finder(title: title, now: all.first { $0.id == id }?.text ?? "?", find: { model.find($0, in: all) }) { id = $0 } } }
}

// MARK: Questions

private struct AskForm: View {
    let model: DeskModel, a: DeskModel.Ask
    var body: some View { Form(model: model, title: a.title, button: a.button, width: 440, go: { try a.go() }) { Text(verbatim: a.text).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true) } }
}
private struct CorrectForm: View {
    let model: DeskModel, c: DeskModel.Correct
    @State private var reason = ""
    var body: some View {
        Form(model: model, title: "Correct \(c.term.name)?", button: "Correct", isReady: { !reason.isBlank }, go: {
            try model.edit { try $0.correct(c.term.id, reason: reason, at: model.moment, c.body) }
            return "Corrected"
        }) {
            Text(verbatim: c.what).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Note("\(c.term.name) is closed. The correction is noted with its day, and with what was there before.")
            Labelled("Reason") { TextLine("Reason", $reason, example: "Such as: two points were added up wrongly") }
            Hint(text: "The reason is printed on this pupil’s report card. Name no other child in it.", isBad: false)
        }
    }
}
private struct RestoreForm: View {
    let model: DeskModel, r: DeskModel.Restore
    var body: some View {
        let d = r.document, now = model.document
        Form(model: model, title: "Bring back \(r.name)?", button: "Bring Back", go: { try model.restore(r) }) {
            Fact("In the copy", words(d)); Fact("Here now", words(now))
            Note("Everything here is replaced by the copy. What is here now stays as an older version, and Undo takes the step back." + (model.isProtected ? " Your password stays the same." : ""))
        }
    }
    private func words(_ d: Document) -> String { [d.school.name, Numbers.count(d.years.count, "year"), Numbers.count(d.classes.count, "class", "classes"), Numbers.count(d.pupils.count, "pupil")].filter { !$0.isEmpty }.joined(separator: ", ") }
}
/// A copy with another password.
private struct OpenForm: View {
    let model: DeskModel, u: URL
    @State private var password = ""
    @State private var problem: String?
    @State private var isBusy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This copy has a password").font(.system(size: 18, weight: .semibold))
            Note("“\(u.lastPathComponent)” was saved with another password than the one in use now.")
            SecureField("Password of the copy", text: $password).modifier(FieldBox()).onSubmit(go)
            if let problem { Hint(text: problem) }
            HStack {
                if isBusy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { model.sheet = nil }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction)
                Button("Open", action: go).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(password.isEmpty || isBusy)
            }
        }
        .frame(width: 420)
    }
    private func go() {
        guard !password.isEmpty, !isBusy else { return }
        isBusy = true
        let p = password
        Task {
            do { try await model.ask(toRestore: u, name: "“\(u.lastPathComponent)”", password: p) } catch Trouble.password { problem = "This is not the password of the copy." } catch { problem = error.localizedDescription }
            isBusy = false
        }
    }
}
private struct PasswordForm: View {
    let model: DeskModel, word: DeskModel.Word
    @State private var old = ""
    @State private var new = ""
    @State private var again = ""
    @State private var isShown = false
    @State private var problem: String?
    @State private var isBusy = false
    private var isReady: Bool { (word == .set || !old.isEmpty) && (word == .end || !new.isEmpty && !again.isEmpty) && !isBusy }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(word == .set ? "Set a password" : word == .change ? "Change the password" : "Take the password away").font(.system(size: 18, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if word != .set { Labelled("Present password") { field("Present password", $old) } }
            if word != .end {
                Labelled("New password") { field("New password", $new) }
                Labelled("Once more") { field("Once more", $again) }
                Switch("Show what is typed", $isShown)
                Note("At least \(Lock.leastLetters) letters. Several words that belong only to you are better than one with signs. The file, its older versions and safe copies are encrypted with it.")
                Hint(text: "Nobody can open the file without the password, and nobody can find it out for you. Write it down and keep it in a safe place.")
                Note("Safe copies and tables that you saved before stay as they are. Everything until now can no longer be undone.")
            } else { Hint(text: "Afterwards everybody who can use your account on this Mac can read the data.") }
            if let problem { Hint(text: problem) }
            HStack {
                if isBusy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { model.sheet = nil }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction).disabled(isBusy)
                Button(word == .set ? "Set Password" : word == .change ? "Change Password" : "Take Away", action: go).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!isReady)
            }
        }
        .frame(width: 460)
    }
    @ViewBuilder private func field(_ t: String, _ b: Binding<String>) -> some View {
        if isShown { TextField(t, text: b).modifier(FieldBox()).accessibilityLabel(t).autocorrectionDisabled() } else { SecureField(t, text: b).modifier(FieldBox()).accessibilityLabel(t) }
    }
    private func go() {
        guard isReady else { return }
        problem = nil
        if word != .end {
            guard new == again else { problem = "The two new passwords are not the same."; return }
            if let why = Lock.problem(new) { problem = why; return }
        }
        isBusy = true
        let (o, n) = (old, word == .end ? nil : new)
        Task {
            do {
                try await model.protect(old: o, new: n)
                model.sheet = nil
                model.say(n == nil ? "The password is gone. The file is not encrypted any more." : "The file is encrypted now")
            } catch { problem = error.localizedDescription }
            isBusy = false
        }
    }
}
