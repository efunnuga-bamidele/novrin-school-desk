# Novrin School Desk: design

Timetables, attendance, marks, homework and report cards for a teacher, a tutor or a small school, on one Mac.

These are data about children. Nothing leaves the Mac: the app has no network code. It says where the file lies, and it can protect it with a password (section 8).

## 1. What there is

```
School      name, address lines, contact line, logo
Year        name, first and last day, terms, holidays
 Term       name, first and last day; may be closed (section 6)
Subject, Teacher, Room, Reason (for an absence, excused or not)
Counting    parts with weights, such as Tests 40 and Exam 60 (section 3)
Scale       grades from a lowest percent on, places after the point
Class       belongs to one year; a class teacher, a home room, a scale
 Register   one day, or one lesson of a day: who was present, late, absent
Course      one subject in one class: teacher, room, counting, weight in the overall average,
            and the pupils of the class who do not take it
 Work       a test, homework or exam: day, term, part, highest points, weight, marks
 Homework   set on, due on, title, who has handed in
Pupil       names, number, birthday, guardians to call, note, and stays: class, from, to
Plan        a timetable from a day on: school days, lesson times, 1 to 4 alternating weeks, lessons, wanted lessons
Remark      per term and pupil: up to four texts for the report card
Card        a report card made of blocks
```

Everything has a number that is never used again. A class has one course for each subject.

**Changing class.** A pupil has stays, which never overlap. Moving ends one stay and begins the next. Marks and registers hang on the pupil, not on the place in a class, so nothing is lost and nothing is copied. The *home class* of a pupil in a term is the class of the latest stay in this year that touches the term.

**Names** may hold any letters. For the search, letters are compared without marks, so `Sola` finds `Ṣọlá`.

## 2. A mark is one of four things

| | Shown | Counted |
|---|---|---|
| points, also zero | `17.5`, `0` | yes |
| missing: should have, did not | `M` | as 0 points, or not at all; the counting says which |
| excused | `E` | never |
| nothing entered yet | `–` | never, and the result is marked as incomplete |

They are never turned into each other. Points are whole hundredths, from 0 to the highest points of the work. More is refused.

## 3. How an average comes about

All sums are exact fractions of whole numbers. No binary fraction is used anywhere. **There is one rounding, at the very end.**

For pupil *P*, subject *S* and term *T*:

1. *Home course*: the course of *S* in the home class of *P* in *T*. Its counting and its weight are used, and always the scale of the home class. A subject that only an earlier class had uses the course there.
2. *Works*: all works of *T* in courses of *S* in the same year for which *P* has an entry, in whatever class; and those without an entry whose day lies in a stay of *P* in that class, if *P* takes the course. The latter are "not entered yet".
3. A work of another class goes into the part of the home counting with the same number, or else the same name. If there is none, there is **no average**, and the app says which marks do not fit.
4. Each part:
   - *each work by its weight*: Σ weight × points ÷ highest points, divided by Σ weight;
   - *by points*: Σ points ÷ Σ highest points.

   Only counted works are in both sums. Excused, not entered and works with weight 0 are in neither. Missing is in with 0 points if the counting says so, otherwise in neither.
5. The average in percent: 100 × Σ part weight × part ÷ Σ part weight, over the parts that have a value.
6. Rounded half up to the 0, 1 or 2 places of the scale: 69.5 becomes 70, 69.49 becomes 69.
7. The **grade is taken from the rounded number**, so that number and grade on a paper never contradict each other. A grade holds from its lowest percent on, inclusive.

A result is **incomplete** when a work is not entered yet or a part has no value. It is still shown, always with a star and the words what is left out. A part whose marks are all excused is also such a part.

**Subjects of a pupil**: the courses of the home class that the pupil takes, and every other subject with an entry of the pupil in this term, for example one that the new class does not have.

**Overall average**: Σ course weight × exact average ÷ Σ course weight, over all subjects with an average, rounded once by the scale of the home class. It is made from the exact averages, not from the printed ones, so it can differ by one in the last place from a sum by hand of the printed ones. Incomplete if any subject is incomplete or has no average.

**Position** (off at first): among the pupils of the home class whose overall average is complete, by the *rounded* overall average. Equal numbers share a position, and the next one is skipped: 1, 2, 2, 4. Whoever is incomplete has no position, and the app says why.

**Year so far**: the plain mean of the exact averages of the terms up to this one, rounded once. Incomplete if a term has no complete average.

**Average of the class** in a subject: the mean of the exact averages of its pupils, rounded once. It has a star when one of them is incomplete.

A click on an average shows every step: each mark, its weight, each part, the exact fraction and the rounding.

Ready countings and scales have "(example)" in their names. Schools differ; they are there to be changed.

## 4. Attendance

A register belongs to a class and a day, or to one lesson (period, course). It is there only once somebody has taken it. It names every pupil it is about, so a child that joins later is not counted as present on earlier days. States: present, late, absent with or without a reason. Only an absence has a reason. A reason is excused or not; absent without a reason is not excused.

Totals count registers with an entry of the pupil in the days of the term, in all classes of the year. Days and lessons are counted apart. Late counts as present too. A register must lie in a term. When midnight passes, the page goes to the new day with the first pause of a minute, says so, and an entry always goes to the day that is shown.

## 5. Timetable

A plan has periods with times (some are breaks), school days, and 1 to 4 weeks (A, B, …) that alternate. The calendar week of the plan's first day is week A; holidays do not stop the counting. On each day the plan with the latest first day is used.

A lesson has a course, a teacher, a room, a day, a first period, a length in periods without a break between, and its weeks.

**Clash**: two lessons that share a week, a day and a period, and have the same teacher, the same room, or the same class. Two courses of a class are no clash when no present pupil of the class takes both (French beside German). A lesson in a period that the teacher cannot teach is shown too. Clashes can be entered; they are shown at once and never hidden.

**The helper** gets wanted lessons (course, how many a week, length, which weeks) and what must stay. First it looks for plain contradictions: more lessons than free periods for a teacher, class or room, by matching lessons to periods. Then two searches run beside each other, one thread each, never more:

- *repair*: takes a lesson that has no place, puts it where it disturbs least, takes out what it clashes with, remembers what was often in the way;
- *complete*: tries all possibilities in order, most difficult lesson first. When it comes to the end without a result, there is none.

It can be stopped at any time, ends by itself after the chosen time, and answers one of three things: *here is one*; *there is none, because …* (proved); *none found in this time*, with the lessons left over and who is most in the way. The last is never called a proof. A found plan is checked by the same clash code as a plan made by hand before it is offered, and nothing changes until the user takes it. Fewer than two lessons of a course on one day is a wish, not a rule.

## 6. Closing a term

Closing keeps, beside the term, a *frame*: everything the results depend on except marks, registers and remarks, that is countings, scales, reasons, subjects, teachers, classes, courses and pupils with names and stays. Results of a closed term are always counted with its frame. So a new counting, a renamed class or a pupil who moves next term changes nothing on an old card. How the card looks (school name, logo, blocks) is not kept.

Marks, works, registers, remarks and dates of a closed term are locked. This is not left to the buttons: **every change of the data is compared with what was before, and one that touches a closed term is refused** as a whole, whatever it was meant to be. Two ways lead in:

- *Correct*, with a reason: one change. For every pupil whose card changes by it, also through a position, the app writes down day, reason, what was and what is. This is printed on that card.
- *Open again*, with a reason. The results from before are kept, and on closing again every difference is written down in the same way.

Terms of a year are closed in their order and opened again from the last. A correction that also changes the "year so far" of a later closed term is written down there too. A pupil whose own entries were not touched, but whose position or class average moved, gets the fixed words "Another entry in the class was corrected." instead of the reason, so that no card tells of another child. The same holds when a term is closed again. A card leaves out corrections of what it does not show. That a remark was changed is noted, not what it said.

Moving a pupil in the days of a closed term changes the present lists, not the closed cards: those are counted with the frame.

A card printed before the term is closed says so at the bottom.

A card that is a little too long for one page is made up to 18 % smaller; a longer one goes on over more pages, each with the pupil's name.

## 7. Removing a child

A pupil without marks or registers in closed terms is removed with everything. Otherwise names, birthday, number, guardians, notes and remarks are removed, everywhere, and the marks stay without a name, since the positions of others depend on them. Until the app quits, undo can bring the child back, so the data are in memory until then. Older copies, safe copies and backups still have the data; the app says so.

## 8. The file

`~/Library/Application Support/Novrin School Desk/school.novrinschool`, readable by this user only. One JSON text:

```
{ "format": "novrin-school-desk", "version": 1, … }
```

Days are `YYYY-MM-DD`. Marks of a work are one text, sorted by pupil: `12 1750, 13 m, 14 e` (hundredths of points; missing; excused). Entries of a register: `12 p, 13 l, 14 a, 15 a 7` (7 is the reason). Homework: `12 i` handed in, `l` late, `n` not, `e` excused.

**With a password** (offered at the start, and in Settings; off until chosen) the file is, numbers big-endian:

| Bytes | |
|---|---|
| 8 | `NOVRINSD` |
| 4 | version, 1 |
| 4 | rounds of PBKDF2, 10,000 to 50,000,000 |
| 32 | salt |
| 12, 32, 16 | nonce, encrypted file key, tag |
| 12 | nonce of the content |
| 8 | length *n* |
| *n*, 16 | encrypted JSON, tag |
| 32 | SHA-256 of everything before |

The building blocks and their use are those of Novrin Vault: password key = PBKDF2-HMAC-SHA512 (NFC, UTF-8), 2,000,000 rounds; a random file key; AES-256-GCM; all bytes of the file before an encrypted piece are its authenticated data (0 to 59 for the file key, 0 to 127 for the content). Older copies and safe copies are protected in the same way. Setting, changing or ending the password writes the older copies anew; one that cannot be written anew is named. The same goes for files that were kept beside the data (`school damaged …`, `school changed elsewhere …`), byte for byte, so that ending the password gives them back as they were. While there is a password, nothing open is written into the folder.

What it does not do: whoever knows the Mac account *and* the password, or finds the app open, can read everything. Printed cards, PDFs and CSV files are not protected. **Without the password nobody can open the file.** After a chosen time without use, with ⇧⌘L, on sleep and when the screen locks, the window is covered until the password is typed; the data then still is in the memory of the running app, and open work stays as it is. At the start nothing is read before the password is right. After setting, changing or ending the password, earlier steps can no longer be undone.

Without a password the app says plainly that the file is not encrypted.

**Saving**: half a second after a change (later when the file is large), on a thread of its own. Beside the old file (`.half-…`, cleared away at the next start), flushed to the disk, read back, renamed. If another program changed the file, its version is kept beside it. A file that is damaged, newer or unreadable is never written over; only the user can set a damaged one aside, under another name. A second running app gives way to the first. The state before is kept at most once an hour in `Earlier versions`: the newest 6 and the last of each of the latest 8 days.

**Safe copy**: the same bytes as the file, wherever the user wants. Bringing one back can be undone.

Quitting stops when something typed was refused or still waits for a reason. Every change is checked as a whole before it counts, and can be undone (200 steps, until the app quits).

## 9. Files from others

CSV of pupils: UTF-8, UTF-16 or old Windows and Mac letters; comma, semicolon, tab or bar. The user chooses what each column is, sees every line as it will be, and what is wrong with it. Nothing is added before that. A pupil with the same number, or the same names and birthday, is pointed out and left out unless wanted. In CSV that the app writes, cells beginning with `=`, `+`, `-`, `@`, tab or return get a `'` in front, which the app takes away again when it reads them.

## 10. Limits

20 MB, 100,000 lines and 50 columns of CSV; 300 MB for the file; 10,000 pupils, 1,000 classes, 10,000 courses, 2,000,000 marks, 6,000,000 entries of registers; 300 works for a course; 12 parts, 30 grades; a logo up to 20 MB and 50 megapixels, made smaller on the way in. Names 200 characters, notes 4,000. A search takes at most two threads and at most ten minutes.

Measured on an M1 Max with 2,000 pupils, 60 classes, 503,748 marks and 390,000 entries of registers: one mark until the page is drawn again 0.1 s, results of a class 11 ms, a correction in a closed term 70 ms, closing a term 38 ms, saving 0.3 s beside the window, starting 1.5 s, 34 report cards as PDF 0.2 s, everything as CSV 2.5 s, a complete timetable of 2,040 lessons 0.9 s. Every page opens in under 0.5 s.

## 11. Later

Other languages, several users, fees, photographs of pupils, sending to guardians, half-day registers, bonus points, other roundings, remarks for each subject, choosing among several rooms in the helper, a recovery sheet for the password.
