# Novrin School Desk

Timetables, attendance, marks, homework and report cards. On your Mac, for a teacher, a tutor or a small school.

- **Pupils** with guardians to call, classes, subjects, teachers and rooms, in school years with terms and holidays. A pupil can change class during the year and keeps every mark.
- **Timetable** by class, teacher and room, with your own lesson times and up to four alternating weeks. If a teacher, a room or a class is needed twice at once, you see it immediately.
- **A helper that suggests a timetable** from the lessons you want. When there is none, it says so and why. When it only did not find one in time, it says that instead.
- **Attendance** for the day or each lesson, with a few keys: P, L, A, or a number for the reason.
- **Marks** in a table, by keyboard. *Missing*, *excused* and *zero* are three different things and always look different.
- **Your own ways of counting and scales of grades.** Ready ones are examples: percent, A to F, and assessment 40 with exam 60 and A1 to F9 as often in Nigeria.
- **Every average can be explained**: click it and see each mark, each weight and the rounding.
- **Homework** with its day and who has handed in.
- **Report cards** from simple blocks, with your logo, remarks and signature lines. As PDF or on paper, for one pupil or a whole class.
- **A closed term does not change by accident.** A later correction needs a reason, and the card shows it.

An invented school shows how it works. ⌘Z takes it away again.

## How marks are counted

Exactly, as fractions, and rounded **once**, at the end. Exactly in the middle goes up: 69.5 becomes 70. The grade is taken from the rounded number. The overall average is made from the exact results, so it can differ by one from what you get by adding up the rounded results on the card; the card says so.

A result that still lacks something has a star, and the app says what is missing. The position in class is off unless you want it.

**Schools have their own rules. Check the way of counting and the scale against those of your school before you give out cards.**

## These are data about children

- Everything stays in one file on this Mac. The app has no internet connection and sends nothing.
- At first the file is **not encrypted**: whoever can use your account on this Mac can read it. Set a password in the app, and the file, its older versions and new safe copies are encrypted.
- **If you forget the password, nobody can open the file.** Write it down and keep it in a safe place.
- Printed cards, PDFs and CSV files are not protected.
- A pupil can be removed for good. Older versions and safe copies still have the data until they are gone.

## Your data is safe

- Changes are saved by themselves, and can be undone until you quit.
- A damaged file, or one from a newer version, is never overwritten. The app says what is wrong.
- Older versions are kept by themselves, and a safe copy of everything is one file.

All rules, and the file format, are in [docs/design.md](docs/design.md).

## Keys

| Key | Does |
|---|---|
| ⌘N, ⇧⌘N | new pupil, new class |
| ⌘T, ⌘K | new work with marks, new homework |
| ⌘D | today's attendance |
| ⌘F | find a pupil |
| ⌘L | read a list of pupils from CSV |
| ⌘S, ⌘E | save a safe copy, save everything as CSV |
| ⌘P, ⇧⌘P | print, save as PDF |
| ⇧⌘L | cover the window (with a password) |
| ⌘1 to ⌘8, ⌘, | the pages, Settings |
| ⌘Z and ⇧⌘Z | undo, redo |

In the marks: type the points, then Return, Tab or an arrow. M is missing, E is excused, ⌫ is not entered yet.

## Limits

- One person at one Mac. No fees, no photographs, no messages to guardians.
- English only for now, with names in any letters.
- It has been tried with invented schools only, **not yet by a real school, and not on paper from a real printer**.
- It has been tried on one Mac with Apple silicon, and the app is for Apple silicon only.

## Privacy

Your data stays in `~/Library/Application Support/Novrin School Desk` on this Mac.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/SchoolCore`: averages, closing, timetable, report cards, CSV and the file, without the window.
- `macos/Sources/NovrinSchoolDesk`: the app. It uses `novrin-kit`, which must be in the folder next to this one.
- `cd macos && swift test` runs the tests, `NOVRIN_SELFTEST=<empty folder> .build/debug/NovrinSchoolDesk` drives the real window (`NOVRIN_PART` 1, 2 and 3 are its parts), and `./package.sh` makes the app and the disk image. `macos/Tests/averages.py` counts the averages a second time, in Python, for the tests.
- A debug build refuses to start without `NOVRIN_DEMO=1` or another folder of its own, so it never opens your real data.

MIT licence.
