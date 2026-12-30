import NovrinUI
import SchoolCore
import SwiftUI

struct RootView: View {
    @Bindable var model: DeskModel
    let files: Files
    @State private var width = 1240.0
    private static let sections = Section.allCases.map { AppSection($0.rawValue, $0.title, emblem: $0.emblem, palette: $0.palette, atBottom: $0 == .settings) }
    var body: some View {
        Shell(Self.sections, current: Binding { model.section.rawValue } set: { model.section = Section(rawValue: $0) ?? .pupils }, compact: width < 1240) { id in
            VStack(spacing: 10) {
                if let p = model.saveProblem { Banner(text: p) }
                ForEach(Array(model.messages.enumerated()), id: \.offset) { n, text in Banner(text: text) { if model.messages.indices.contains(n) { model.messages.remove(at: n) } } }
                Group {
                    if model.isLocked { Color.clear } else if let f = model.fault { FaultPage(model: model, fault: f, files: files) } else {
                        switch Section(rawValue: id) ?? .pupils {
                        case .school: SchoolPage(model: model, files: files)
                        case .settings: SettingsPage(model: model, files: files)
                        case _ where model.document.years.isEmpty: BeginPage(model: model)
                        case .pupils: PupilsPage(model: model, files: files)
                        case .classes: ClassesPage(model: model)
                        case .timetable: TimetablePage(model: model)
                        case .attendance: AttendancePage(model: model)
                        case .marks: MarksPage(model: model)
                        case .homework: HomeworkPage(model: model)
                        case .reports: ReportsPage(model: model, files: files)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .disabled(model.isLocked || model.isCovered)
        .overlay(alignment: .bottom) { ToastView(model: model) }
        .overlay { if model.isLocked || model.isCovered { CoverView(model: model, files: files) } }
        .environment(model).environment(\.skin, model.isLight ? .light : .dark)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .onChange(of: model.sheet?.id) { model.endTyping() }
        .dropDestination(for: URL.self) { urls, _ in
            guard model.isOpen, model.sheet == nil, let u = urls.first(where: \.isFileURL) else { return false }
            return files.take(u)
        }
        .sheet(item: $model.sheet) { SheetView(model: model, sheet: $0, files: files) }
    }
}
private struct ToastView: View {
    let model: DeskModel
    var body: some View {
        if let t = model.toast {
            HStack(spacing: 14) {
                Text(verbatim: t.text).font(.system(size: 13, weight: .medium)).lineLimit(4)
                if let b = t.button { Button(b) { model.hideToast(); t.run?() }.buttonStyle(.plain).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0x9FDCFF)) }
            }
            .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 38).background(Color(hex: 0x1A1730), in: .rect(cornerRadius: 19)).overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.25)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 5).padding(.bottom, 18).padding(.horizontal, 40)
        }
    }
}
/// Lies over everything until the password is given.
struct CoverView: View {
    let model: DeskModel
    var files: Files?
    @State private var password = ""
    @State private var problem: String?
    @FocusState private var isFocused: Bool
    var body: some View {
        ZStack {
            Backdrop(.blue)
            VStack(spacing: 16) {
                EmblemView(.app).frame(width: 120, height: 120).accessibilityHidden(true)
                Text("Novrin School Desk").font(.system(size: 24, weight: .light)).accessibilityAddTraits(.isHeader)
                SecureField("Password", text: $password, prompt: Text("Password").foregroundStyle(.white.opacity(0.7))).focused($isFocused).onSubmit(go).accessibilityLabel("Password")
                    .modifier(FieldBox(isBad: problem != nil, isFocused: isFocused)).frame(width: 280).environment(\.skin, .dark)
                if model.isBusy { ProgressView().controlSize(.small).frame(height: 32) } else { Button("Open", action: go).buttonStyle(MainButton()).disabled(password.isEmpty) }
                if let problem { Text(verbatim: problem).font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.warning) }
                if model.isLocked, let files { Button("Show in Finder") { files.show(model.keeper.file) }.modifier(PaneButton()).environment(\.skin, .dark) }
                Text(model.isLocked ? "Without the password nobody can open the file, not even the makers of this app." : "Your work goes on where you left it.").font(.system(size: 12.5)).foregroundStyle(Tone.secondary)
            }
            .foregroundStyle(.white).padding(30)
        }
        .environment(\.palette, .blue).environment(\.colorScheme, .dark)
        .contentShape(.rect).accessibilityAddTraits(.isModal)
        .onAppear { isFocused = true }
    }
    private func go() {
        guard !password.isEmpty, !model.isBusy else { return }
        let p = password
        Task { problem = await model.unlock(p); if problem != nil { password = ""; isFocused = true } }
    }
}
/// Nothing is there yet.
private struct BeginPage: View {
    let model: DeskModel
    var body: some View {
        Scroll(title: "School Desk", note: "Timetable, attendance, marks, homework and report cards, on this Mac.") {
            Pane(title: "To begin") {
                SettingLine(title: "1. Make the school year", note: "With its terms and holidays. Everything else belongs to a year.") { Button("Make a Year…") { model.newYear() }.buttonStyle(MainButton()) }
                SettingLine(title: "2. Add classes and their subjects", note: "Say who teaches what, and how its marks count.") { EmptyView() }
                SettingLine(title: "3. Add the pupils", note: "One by one, or from a list (CSV) of another program.") { EmptyView() }
            }
            Pane(title: "Or look around first") {
                SettingLine(title: "An invented school", note: "Three classes with a timetable, marks and report cards. ⌘Z takes it away again.") { Button("Show the Example") { model.addExample() }.modifier(PaneButton()) }
            }
            Pane(title: "Whose data these are") {
                Note("Everything stays on this Mac. The app has no internet connection and sends nothing.")
                Note(model.isProtected ? "The file is encrypted with your password." : "The file is not encrypted: whoever can use your account on this Mac can read it. These are data about children, so set a password now, or turn on FileVault in System Settings, Privacy & Security.")
                if !model.isProtected { Button("Set a Password…") { model.sheet = .password(.set) }.modifier(PaneButton()) }
            }
        }
    }
}
/// The file cannot be used. It stays, and the user decides.
private struct FaultPage: View {
    let model: DeskModel, fault: DeskModel.Fault, files: Files
    @State private var isSure = false
    var body: some View {
        Scroll(title: fault.title) {
            Pane {
                Hint(text: fault.text)
                HStack(spacing: 8) { Button("Try Again") { model.load() }; Button("Show in Finder") { files.show(model.keeper.file) } }.modifier(PaneButton())
            }
            if fault.mayReplace {
                Pane(title: "Go on with an older copy") {
                    if model.copies.isEmpty { Note("There is no older copy.") }
                    CopyList(model: model, button: "Use") { model.goOn(with: $0) }
                    if !fault.isGone { Note("The damaged file is kept beside it, under another name.") }
                }
                Pane(title: "Or begin again") { Button("Start Empty…") { isSure = true }.modifier(PaneButton()) }
            }
        }
        .alert("Start with nothing?", isPresented: $isSure) {
            Button("Start Empty", role: .destructive) { model.goOn(with: nil) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(fault.isGone ? "Older copies stay." : "The damaged file is kept beside it, under another name.") }
    }
}

// MARK: What every page has at its top

/// The name of the page, and which year, term, class and subject are meant.
struct Bar<Extra: View>: View {
    let model: DeskModel, title: String
    var hasTerm = true, hasKlass = false, hasCourse = false
    @ViewBuilder let extra: Extra
    var body: some View {
        let d = model.document
        HStack(spacing: 10) {
            Text(title).font(.system(size: 24)).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader).padding(.trailing, 6)
            if let y = model.year {
                if d.years.count > 1 { Choice("Year", d.years.map { ($0.id, $0.name) }, y.id) { model.yearID = $0 }.frame(maxWidth: 130) }
                if hasTerm { if let t = model.term { Choice("Term", y.terms.map { ($0.id, $0.isClosed ? "\($0.name), closed" : $0.name) }, t.id) { model.termID = $0 }.frame(maxWidth: 190) } }
                if hasKlass, let k = model.klass { Choice("Class", model.classes.map { ($0.id, $0.name) }, k.id) { model.klassID = $0 }.frame(maxWidth: 150) }
                if hasCourse, let c = model.course { Choice("Subject", model.courses.map { ($0.id, d.subjects[id: $0.subject]?.name ?? "?") }, c.id) { model.courseID = $0 }.frame(maxWidth: 210) }
            }
            Spacer(minLength: 4)
            extra
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark).padding(.horizontal, 20).padding(.top, 2)
    }
}
extension Bar where Extra == EmptyView { init(model: DeskModel, title: String, hasTerm: Bool = true, hasKlass: Bool = false, hasCourse: Bool = false) { self.init(model: model, title: title, hasTerm: hasTerm, hasKlass: hasKlass, hasCourse: hasCourse) { EmptyView() } } }
/// In the place of a page that needs something first.
struct Nothing: View {
    let text: String
    var button: String?
    var go: () -> Void = {}
    var body: some View {
        VStack { Pane { Note(text); if let button { Button(button, action: go).buttonStyle(MainButton()) } }.frame(maxWidth: 560); Spacer() }.frame(maxWidth: .infinity).padding(20)
    }
}
