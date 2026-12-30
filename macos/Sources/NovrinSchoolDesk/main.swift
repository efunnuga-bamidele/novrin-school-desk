import AppKit
import NovrinKit
import NovrinUI
import SchoolCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let call = Notification.Name("org.novrin.schooldesk.show")
    let model: DeskModel, files: Files
    private var appearance: NSKeyValueObservation?, keys: Any?
    private(set) lazy var window: NSWindow = {
        let w = AppWindow.make(title: "Novrin School Desk", minimum: NSSize(width: 1080, height: 660), content: RootView(model: model, files: files))
        // What was entered is not kept by the Mac as a picture of the window
        w.isRestorable = false
        files.window = w
        w.delegate = self
        return w
    }()

    override init() {
        var folder = AppFolder(app: "Novrin School Desk"), world = World()
        #if DEBUG
        // A debug build without a folder of its own never opens the real data
        if let own = Demo.folder { (folder, world) = (own, Demo.world); Demo.fill(own) } else if ProcessInfo.processInfo.environment["NOVRIN_DATA"]?.isEmpty != false { print("A debug build needs NOVRIN_DATA, NOVRIN_DEMO, NOVRIN_SNAPSHOT or NOVRIN_SELFTEST."); exit(2) }
        #endif
        // First the claim, then the file: another running app may still be saving
        let keeper = Keeper(folder: folder.url, now: { Date() })
        var problem: String?
        do {
            if try !keeper.claim() {
                DistributedNotificationCenter.default().postNotificationName(Self.call, object: folder.url.path, userInfo: nil, deliverImmediately: true)
                exit(0)
            }
        } catch { problem = "The folder of the app cannot be used: \(error.localizedDescription)" }
        model = DeskModel(keeper: keeper, world: world)
        if let problem { model.messages.append(problem) }
        files = Files(model)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = menu()
        #if DEBUG
        if let look = ProcessInfo.processInfo.environment["NOVRIN_LOOK"] { NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }
        #endif
        appearance = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [model] app, _ in
            MainActor.assumeIsolated { model.isLight = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua }
        }
        // With a password: covered when nobody is there
        let m = model
        let cover: @Sendable (Notification) -> Void = { _ in MainActor.assumeIsolated { m.cover() } }
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] { NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main, using: cover) }
        for n in ["com.apple.screenIsLocked", "com.apple.screensaver.didstart"] { DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main, using: cover) }
        keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { e in
            let isScroll = e.type == .scrollWheel
            // The first key after midnight was meant for a table that shows something else now
            let isLost = MainActor.assumeIsolated {
                let isNew = m.newDay() && m.isOpen && m.sheet == nil && !isScroll && [.attendance, .marks, .homework].contains(m.section)
                m.used()
                return isNew
            }
            return isLost ? nil : e
        }
        // Also while a panel is open
        RunLoop.main.add(Timer(timeInterval: 5, repeats: true) { _ in MainActor.assumeIsolated { m.tick() } }, forMode: .common)
        #if DEBUG
        if Snapshot.runIfAsked(self) || SelfTest.runIfAsked(self) { return }
        #endif
        DistributedNotificationCenter.default().addObserver(forName: Self.call, object: model.keeper.folder.path, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.window.makeKeyAndOrderFront(nil); self?.window.orderFrontRegardless(); NSApp.activate() } }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    /// Quitting works while a question is open; nothing in it is done then.
    func windowWillBeginSheet(_ n: Notification) { Task { window.attachedSheet?.preventsApplicationTerminationWhenModal = false } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.mayLeave() else { window.makeKeyAndOrderFront(nil); return .terminateCancel }
        if model.sheet != nil, let loss = model.lossOnQuit {
            let a = NSAlert()
            (a.messageText, a.informativeText) = (loss, "If you quit now, it is lost.")
            for t in ["Do Not Quit", "Quit Without It"] { a.addButton(withTitle: t) }
            if a.runModal() == .alertFirstButtonReturn { window.makeKeyAndOrderFront(nil); return .terminateCancel }
        }
        while !model.saveNow() {
            let a = NSAlert()
            (a.messageText, a.informativeText) = ("Your last changes are not saved", (model.saveProblem ?? "") + " If you quit now, they are lost.")
            for t in ["Try Again", "Do Not Quit", "Quit Anyway"] { a.addButton(withTitle: t) }
            switch a.runModal() {
            case .alertFirstButtonReturn: continue
            case .alertSecondButtonReturn: window.makeKeyAndOrderFront(nil); return .terminateCancel
            default: return .terminateNow
            }
        }
        // A password that is just being set is set everywhere
        model.keeper.finishWriting()
        return .terminateNow
    }
    /// The last window ends the app, so it asks the same first.
    func windowShouldClose(_ sender: NSWindow) -> Bool { model.mayLeave() }
    func applicationWillTerminate(_ notification: Notification) {
        #if DEBUG
        Demo.cleanUp()
        #endif
    }

    private func menu() -> NSMenu {
        func holder(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let h = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            h.submenu = m
            return h
        }
        let m = model, f = files
        /// Not behind a question, not behind the cover, and not while nothing can be opened. What is being typed in a table is taken first.
        func when(_ go: @escaping @MainActor () -> Void) -> @MainActor () -> Void { { if m.isOpen, m.sheet == nil { m.newDay(now: true); m.endTyping(); if m.sheet == nil { go() } } } }
        let file = holder("File", [
            ActionItem("Read a List of Pupils…", key: "l", run: when { f.pickList() }), .separator(),
            ActionItem("Save a Safe Copy…", key: "s", run: when { f.saveCopy() }),
            ActionItem("Save Everything as CSV…", key: "e", run: when { f.saveTables() }), .separator(),
            ActionItem("Save as PDF…", key: "p", [.command, .shift], run: when { f.savePage() }),
            ActionItem("Print…", key: "p", run: when { f.printPage() }), .separator(),
            ActionItem("Cover the Window", key: "l", [.command, .shift]) { if m.isProtected { m.cover() } else if m.isOpen, m.sheet == nil { m.section = .settings; m.say("Set a password first. Then the window can be covered.") } },
        ])
        let new = holder("New", [
            ActionItem("Pupil…", key: "n", run: when { m.section = .pupils; m.newPupil() }),
            ActionItem("Class…", key: "n", [.command, .shift], run: when { m.section = .classes; m.newKlass() }),
            ActionItem("Work with Marks…", key: "t", run: when { m.section = .marks; m.newWork() }),
            ActionItem("Homework…", key: "k", run: when { m.section = .homework; m.newHomework() }),
        ])
        let desk = holder("Desk", [
            ActionItem("Find a Pupil", key: "f", run: when { m.startSearch() }),
            ActionItem("Today’s Attendance", key: "d", run: when { m.termID = 0; m.yearID = 0; m.dayChosen = nil; m.section = .attendance }),
        ])
        let view = holder("View", Section.allCases.enumerated().map { n, s in ActionItem(s.title, key: s == .settings ? "," : "\(n + 1)") { if m.isOpen, m.sheet == nil { m.section = s } } })
        let main = MainMenu.make(app: "Novrin School Desk", extra: [file, new, desk, view])
        if let edit = main.items.compactMap(\.submenu).first(where: { $0.title == "Edit" }) { for i in edit.items.prefix(2) { (i.target, i.action) = (self, i.title == "Undo" ? #selector(undo) : #selector(redo)) } }
        return main
    }
    /// While something is typed the field takes back its own typing first.
    private var typing: UndoManager? { (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager }
    @objc private func undo() { if let t = typing, t.canUndo { t.undo() } else if model.sheet == nil, model.isOpen { model.undo() } }
    @objc private func redo() { if let t = typing, t.canRedo { t.redo() } else if model.sheet == nil, model.isOpen { model.redo() } }
}

IconExport.runIfAsked(emblem: .app, palette: .blue)
let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApp.setActivationPolicy(.regular)
NSApp.run()
