import NovrinUI
import SwiftUI

extension Emblem {
    /// The app itself: an open register with a tick, clear at 16 pixels too.
    static let app = Emblem(light: 0xBFE6FF, middle: 0x2A7FDC, dark: 0x123C8F, body: square, marks: [
        .init("M120 84c-16-12-38-15-62-12v88c24-3 46 0 62 12 16-12 38-15 62-12V72c-24-3-46 0-62 12Z", stroke: 13), .init("M120 86v84", stroke: 11, opacity: 0.8), .init("M136 116l12 13 22-27", stroke: 13),
    ])
    static let pupils = Emblem(light: 0xBFE6FF, middle: 0x2A7FDC, dark: 0x123C8F, body: circle, marks: [.init("M98 74a19 19 0 1 0 .1 0ZM150 86a15 15 0 1 0 .1 0Z"), .init("M62 160c0-22 15-35 36-35s36 13 36 35M146 132c18-2 32 9 32 28", stroke: 12)])
    static let classes = Emblem(light: 0xB8FFF2, middle: 0x1F9C90, dark: 0x0A4650, body: square, marks: [.init("M62 74h116v70H62Z", stroke: 12), .init("M120 144v28M92 172h56", stroke: 12, opacity: 0.8), .init("M82 98h50M82 120h32", stroke: 10, opacity: 0.85)])
    static let timetable = Emblem(light: 0xDCCBFF, middle: 0x6A3FE6, dark: 0x25107A, body: folded, marks: [.init("M64 82h104v84H64ZM64 110h104M98 82v84M134 82v84M64 138h104", stroke: 10)])
    static let attendance = Emblem(light: 0xCFFFB8, middle: 0x3F9A4A, dark: 0x123F22, body: circle, marks: [.init("M66 92l12 13 22-26M66 142l12 13 22-26", stroke: 13), .init("M122 92h50M122 142h50", stroke: 13, opacity: 0.85)])
    static let marks = Emblem(light: 0xFFE3A5, middle: 0xD9711D, dark: 0x5C200B, body: square, marks: [.init("M68 166l34-94h8l34 94M81 134h50", stroke: 13), .init("M164 76v34M147 93h34", stroke: 12, opacity: 0.85)])
    static let homework = Emblem(light: 0xFFC4DC, middle: 0xC0286F, dark: 0x560E35, body: diamond, marks: [.init("M72 158l8-32 66-66 24 24-66 66Z", stroke: 12), .init("M130 76l24 24", stroke: 11, opacity: 0.85), .init("M126 166h50", stroke: 12, opacity: 0.85)])
    static let reports = Emblem(light: 0xF6C9FF, middle: 0xA527C9, dark: 0x3C1080, body: folded, marks: [.init("M72 84h50M72 108h88M72 130h88", stroke: 11, opacity: 0.9), .init("M126 164l12 12 26-28", stroke: 12)])
    static let school = Emblem(light: 0xB8FFF2, middle: 0x1F9C90, dark: 0x0A4650, body: dome, marks: [.init("M66 164V116l54-34 54 34v48Z", stroke: 12), .init("M108 164v-30h24v30", stroke: 11, opacity: 0.85), .init("M120 82V56h22", stroke: 11)])
}
extension Section {
    var emblem: Emblem { switch self { case .pupils: .pupils; case .classes: .classes; case .timetable: .timetable; case .attendance: .attendance; case .marks: .marks; case .homework: .homework; case .reports: .reports; case .school: .school; case .settings: .settings } }
    var palette: Palette { switch self { case .pupils: .blue; case .classes: .teal; case .timetable: .violet; case .attendance: .green; case .marks: .orange; case .homework: .pink; case .reports: .magenta; case .school: .teal; case .settings: .indigo } }
}
