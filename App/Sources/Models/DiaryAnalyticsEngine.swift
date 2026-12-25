import Foundation
import SwiftUI

// MARK: - Enriched Models

struct HomeworkItem: Identifiable, Hashable, Sendable {
    let homework: HomeworkDTO
    let dueDate: Date?
    let dueDayKey: String
    let serverCompleted: Bool
    let isCompleted: Bool
    let isOverdue: Bool

    var id: String { homework.stableId }

    var subjectTitle: String {
        let name = homework.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Предмет" : name
    }

    var cleanDescription: String {
        let text = homework.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "Без описания" : text
    }

    var materials: [HomeworkMaterialDTO] {
        homework.materials ?? []
    }
}

struct ScheduleLessonItem: Identifiable, Hashable, Sendable {
    let lesson: LessonDTO
    let lessonNumber: Int
    let startDate: Date?
    let endDate: Date?
    let resolvedRoom: String?
    let marks: [MarkDTO]
    let homeworks: [HomeworkItem]
    let hasLocalNote: Bool
    let localPhotoCount: Int

    var id: String { lesson.stableId }

    var subjectTitle: String {
        let name = lesson.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Урок" : name
    }

    var timeRangeText: String {
        guard let startDate, let endDate else {
            if let startDate {
                return MySchoolDateHelper.timeString(for: startDate)
            }
            return "—"
        }
        return "\(MySchoolDateHelper.timeString(for: startDate)) – \(MySchoolDateHelper.timeString(for: endDate))"
    }

    var startTimeText: String {
        startDate.map { MySchoolDateHelper.timeString(for: $0) } ?? "--:--"
    }

    var endTimeText: String {
        endDate.map { MySchoolDateHelper.timeString(for: $0) } ?? "--:--"
    }
}

// MARK: - Live Bell Timer State

enum LessonTimerState: Equatable, Sendable {
    case inLesson(lesson: ScheduleLessonItem, endsAt: Date, progress: Double, remainingSeconds: Int)
    case inBreak(nextLesson: ScheduleLessonItem, startsAt: Date, remainingSeconds: Int)
    case beforeSchool(firstLesson: ScheduleLessonItem, startsAt: Date, remainingSeconds: Int)
    case afterSchool(completedCount: Int)
    case noLessonsToday

    var remainingFormatted: String {
        let seconds: Int
        switch self {
        case .inLesson(_, _, _, let rem),
             .inBreak(_, _, let rem),
             .beforeSchool(_, _, let rem):
            seconds = max(0, rem)
        default:
            return ""
        }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return String(format: "%dч %02dм", h, m)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

// MARK: - Grades & Calculator Models

struct SimulatedMark: Identifiable, Hashable, Sendable {
    let id: UUID
    let value: Int
    let weight: Double

    init(id: UUID = UUID(), value: Int, weight: Double = 1.0) {
        self.id = id
        self.value = value
        self.weight = weight
    }
}

struct GradeGoalAdvice: Hashable, Sendable {
    let targetGrade: Int
    let targetThreshold: Double
    let neededFives: Int?
    let neededFours: Int?
}

struct SubjectGradeSummary: Identifiable, Hashable, Sendable {
    let id: String
    let subjectName: String
    let marks: [MarkDTO]
    let weightedAverage: Double?
    let periodFact: String?
    let periodPlan: String?
    let skipsCount: Int
    let lessonsPerWeek: Int?
    let missingMarksForAttestation: Int?

    var markCount: Int { marks.count }

    var latestMarkDate: Date? {
        marks.compactMap { MySchoolDateHelper.parseDate($0.markDate) }.max()
    }
}

// MARK: - Ask Radar Models

enum AskRiskLevel: Int, Comparable, Sendable {
    case low = 0
    case medium = 1
    case high = 2

    static func < (lhs: AskRiskLevel, rhs: AskRiskLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: String {
        switch self {
        case .high: return "Высокий"
        case .medium: return "Средний"
        case .low: return "Низкий"
        }
    }

    var color: Color {
        switch self {
        case .high: return .red
        case .medium: return .orange
        case .low: return .green
        }
    }
}

struct AskRadarItem: Identifiable, Hashable, Sendable {
    let id: String
    let lessonNumber: Int
    let timeText: String
    let room: String?
    let subjectName: String
    let score: Int
    let level: AskRiskLevel
    let markCount: Int
    let daysSinceLastMark: Int?
    let average: Double?
    let reasons: [String]
}

// MARK: - Analytics Engine

enum DiaryAnalyticsEngine {

    private static func isIgnoredSubject(_ raw: String?) -> Bool {
        let name = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return name == "математика"
    }

    // MARK: - Schedule Building

    @MainActor
    static func lessons(
        for date: Date,
        in snapshot: DiarySnapshot?,
        store: LocalUserStore
    ) -> [ScheduleLessonItem] {
        guard let snapshot else { return [] }

        let targetDayKey = MySchoolDateHelper.dayKey(for: date)
        let statusMap = homeworkStatusMap(from: snapshot.homeworkStatuses)
        let bellSlots = store.activeBellPreset.slots.sorted { $0.number < $1.number }

        var seenIds = Set<String>()
        let dayLessons = snapshot.lessons
            .filter { lesson in
                guard let parsed = MySchoolDateHelper.parseDate(lesson.startDatetime) else { return false }
                guard MySchoolDateHelper.dayKey(for: parsed) == targetDayKey else { return false }
                if isIgnoredSubject(lesson.subjectName) { return false }
                return seenIds.insert(lesson.stableId).inserted
            }
            .sorted { lhs, rhs in
                let lMin = sortMinutes(for: lhs.startDatetime)
                let rMin = sortMinutes(for: rhs.startDatetime)
                if lMin != rMin { return lMin < rMin }
                return (lhs.subjectName ?? "") < (rhs.subjectName ?? "")
            }

        let dayMarks = snapshot.marks.filter { mark in
            guard let parsed = MySchoolDateHelper.parseDate(mark.markDate) else { return false }
            return MySchoolDateHelper.dayKey(for: parsed) == targetDayKey
        }

        let dayHomeworks = snapshot.homeworks.filter { hw in
            guard !isIgnoredSubject(hw.subjectName) else { return false }
            guard let parsed = MySchoolDateHelper.parseDate(hw.planReadyDate) else { return false }
            return MySchoolDateHelper.dayKey(for: parsed) == targetDayKey
        }

        let dayLessonIds = Set(
            dayLessons.flatMap { [$0.lessonId, $0.id].compactMap { $0 }.filter { !$0.isEmpty } }
        )
        var attachedFallbackMarkIds = Set<String>()

        return dayLessons.enumerated().map { index, lesson in
            let apiStart = MySchoolDateHelper.parseDateTime(lesson.startDatetime)
            let apiEnd = MySchoolDateHelper.parseDateTime(lesson.endDatetime)

            let matchedSlot = matchBellSlot(for: apiStart, fallbackIndex: index, slots: bellSlots)
            let lessonNumber = matchedSlot?.number ?? (index + 1)

            let resolvedStart: Date?
            let resolvedEnd: Date?

            if store.useBellPresetForTimer, let slot = matchedSlot {
                resolvedStart = slot.startDate(on: date) ?? apiStart
                resolvedEnd = slot.endDate(on: date) ?? apiEnd
            } else {
                resolvedStart = apiStart ?? matchedSlot?.startDate(on: date)
                resolvedEnd = apiEnd ?? matchedSlot?.endDate(on: date)
            }

            let cloudRoom = NotificationManager.shared
                .lessonEvent(for: date, subject: lesson.subjectName ?? "")?
                .newRoom?
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let resolvedRoom: String?
            if let cloudRoom, !cloudRoom.isEmpty {
                resolvedRoom = cloudRoom
            } else {
                resolvedRoom = store.resolveRoom(
                    subject: lesson.subjectName,
                    date: date,
                    apiRoom: lesson.room
                )
            }

            let lessonMarks = dayMarks.filter { mark in
                if let mLessonId = mark.lessonId, !mLessonId.isEmpty {
                    if mLessonId == lesson.lessonId || mLessonId == lesson.id {
                        return true
                    }
                    if !dayLessonIds.contains(mLessonId),
                       isSameSubject(mark.subjectName, lesson.subjectName),
                       attachedFallbackMarkIds.insert(mark.stableId).inserted {
                        return true
                    }
                    return false
                }
                if isSameSubject(mark.subjectName, lesson.subjectName),
                   attachedFallbackMarkIds.insert(mark.stableId).inserted {
                    return true
                }
                return false
            }

            let matchedHomeworks = dayHomeworks
                .filter { hw in
                    if let readyId = hw.readyLessonId, !readyId.isEmpty,
                       (readyId == lesson.lessonId || readyId == lesson.id) {
                        return true
                    }
                    return isSameSubject(hw.subjectName, lesson.subjectName)
                }
                .map { hw in
                    makeHomeworkItem(hw, statusMap: statusMap, store: store)
                }

            let noteText = store.note(for: lesson.stableId)
            let photosCount = store.photoFilenames(for: lesson.stableId).count

            return ScheduleLessonItem(
                lesson: lesson,
                lessonNumber: lessonNumber,
                startDate: resolvedStart,
                endDate: resolvedEnd,
                resolvedRoom: resolvedRoom,
                marks: lessonMarks,
                homeworks: matchedHomeworks,
                hasLocalNote: !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                localPhotoCount: photosCount
            )
        }
    }

    // MARK: - Homework Feed (без «Математики»)

    @MainActor
    static func allHomeworks(
        in snapshot: DiarySnapshot?,
        store: LocalUserStore,
        now: Date = Date()
    ) -> [HomeworkItem] {
        guard let snapshot else { return [] }
        let statusMap = homeworkStatusMap(from: snapshot.homeworkStatuses)

        return snapshot.homeworks
            .filter { !isIgnoredSubject($0.subjectName) }
            .map { makeHomeworkItem($0, statusMap: statusMap, store: store, now: now) }
            .sorted { lhs, rhs in
                let lDate = lhs.dueDate ?? .distantFuture
                let rDate = rhs.dueDate ?? .distantFuture
                if lDate != rDate { return lDate < rDate }
                return lhs.subjectTitle < rhs.subjectTitle
            }
    }

    // MARK: - Live Timer

    static func timerState(
        for todayLessons: [ScheduleLessonItem],
        now: Date = Date()
    ) -> LessonTimerState {
        let activeLessons = todayLessons
            .filter { !$0.lesson.isCancelled && $0.startDate != nil && $0.endDate != nil }
            .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }

        guard !activeLessons.isEmpty else {
            return .noLessonsToday
        }

        if let first = activeLessons.first, let firstStart = first.startDate, now < firstStart {
            let rem = Int(firstStart.timeIntervalSince(now))
            return .beforeSchool(firstLesson: first, startsAt: firstStart, remainingSeconds: rem)
        }

        for lesson in activeLessons {
            guard let start = lesson.startDate, let end = lesson.endDate else { continue }
            if now >= start && now < end {
                let total = max(1, end.timeIntervalSince(start))
                let elapsed = now.timeIntervalSince(start)
                let progress = min(1.0, max(0.0, elapsed / total))
                let rem = Int(end.timeIntervalSince(now))
                return .inLesson(lesson: lesson, endsAt: end, progress: progress, remainingSeconds: rem)
            }
        }

        if let next = activeLessons.first(where: { ($0.startDate ?? .distantPast) > now }),
           let nextStart = next.startDate {
            let rem = Int(nextStart.timeIntervalSince(now))
            return .inBreak(nextLesson: next, startsAt: nextStart, remainingSeconds: rem)
        }

        return .afterSchool(completedCount: activeLessons.count)
    }

    // MARK: - Today's Bad Marks (for Welcome Greeting)

    static func hasRecentTwo(
        in snapshot: DiarySnapshot?,
        now: Date = Date()
    ) -> Bool {
        guard let snapshot else { return false }
        let cal = MySchoolDateHelper.calendar

        return snapshot.marks.contains { mark in
            guard mark.numericValue == 2,
                  let mDate = MySchoolDateHelper.parseDate(mark.markDate) else {
                return false
            }
            return cal.isDate(mDate, inSameDayAs: now)
        }
    }

    // MARK: - Grades & Calculator

    static func studyPeriods(in snapshot: DiarySnapshot?) -> [StudyPeriodDTO] {
        (snapshot?.classes.first?.periods ?? [])
            .filter { $0.periodIsStudy?.value != false }
            .sorted { lhs, rhs in
                let lStart = MySchoolDateHelper.parseDate(lhs.periodStartDate) ?? .distantFuture
                let rStart = MySchoolDateHelper.parseDate(rhs.periodStartDate) ?? .distantFuture
                return lStart < rStart
            }
    }

    static func activePeriod(in snapshot: DiarySnapshot?, at date: Date = Date()) -> StudyPeriodDTO? {
        let periods = studyPeriods(in: snapshot)
        let today = MySchoolDateHelper.startOfDay(date)

        for period in periods {
            if let start = MySchoolDateHelper.parseDate(period.periodStartDate),
               let end = MySchoolDateHelper.parseDate(period.periodEndDate),
               today >= start && today <= end {
                return period
            }
        }
        if let lastStarted = periods.last(where: {
            guard let start = MySchoolDateHelper.parseDate($0.periodStartDate) else { return false }
            return start <= today
        }) {
            return lastStarted
        }
        return periods.first
    }

    static func weightedAverage(
        marks: [MarkDTO],
        extra: [SimulatedMark] = []
    ) -> Double? {
        var totalWeighted = 0.0
        var totalWeight = 0.0

        for mark in marks {
            guard let value = mark.numericValue, (1...5).contains(value) else { continue }
            let w = mark.numericWeight
            totalWeighted += Double(value) * w
            totalWeight += w
        }

        for sim in extra {
            guard (1...5).contains(sim.value), sim.weight > 0 else { continue }
            totalWeighted += Double(sim.value) * sim.weight
            totalWeight += sim.weight
        }

        guard totalWeight > 0 else { return nil }
        return totalWeighted / totalWeight
    }

    static func neededMarksCount(
        currentMarks: [MarkDTO],
        extra: [SimulatedMark] = [],
        targetThreshold: Double,
        markValue: Int,
        weight: Double = 1.0,
        maxSearch: Int = 20
    ) -> Int? {
        guard Double(markValue) > targetThreshold else { return nil }

        if let current = weightedAverage(marks: currentMarks, extra: extra),
           current + 0.0001 >= targetThreshold {
            return 0
        }

        var sumVal = 0.0
        var sumW = 0.0
        for m in currentMarks {
            guard let v = m.numericValue, (1...5).contains(v) else { continue }
            sumVal += Double(v) * m.numericWeight
            sumW += m.numericWeight
        }
        for s in extra {
            guard (1...5).contains(s.value), s.weight > 0 else { continue }
            sumVal += Double(s.value) * s.weight
            sumW += s.weight
        }

        for count in 1...maxSearch {
            let newAvg = (sumVal + Double(count * markValue) * weight) / (sumW + Double(count) * weight)
            if newAvg + 0.0001 >= targetThreshold {
                return count
            }
        }
        return nil
    }

    static func goalAdvices(
        marks: [MarkDTO],
        extra: [SimulatedMark] = [],
        thresholds: GradeThresholds
    ) -> [GradeGoalAdvice] {
        let targets: [(Int, Double)] = [
            (5, thresholds.five),
            (4, thresholds.four),
            (3, thresholds.three)
        ]

        return targets.compactMap { grade, threshold in
            if let current = weightedAverage(marks: marks, extra: extra), current + 0.0001 >= threshold {
                return nil
            }
            let fives = neededMarksCount(
                currentMarks: marks,
                extra: extra,
                targetThreshold: threshold,
                markValue: 5
            )
            let fours = grade < 5 ? neededMarksCount(
                currentMarks: marks,
                extra: extra,
                targetThreshold: threshold,
                markValue: 4
            ) : nil

            guard fives != nil || fours != nil else { return nil }
            return GradeGoalAdvice(
                targetGrade: grade,
                targetThreshold: threshold,
                neededFives: fives,
                neededFours: fours
            )
        }
    }

    static func subjectSummaries(
        in snapshot: DiarySnapshot?,
        period: StudyPeriodDTO? = nil,
        now: Date = Date()
    ) -> [SubjectGradeSummary] {
        guard let snapshot else { return [] }

        let pStart = period.flatMap { MySchoolDateHelper.parseDate($0.periodStartDate) }
        let pEnd = period.flatMap { MySchoolDateHelper.parseDate($0.periodEndDate) }
        let targetPeriodId = period?.periodId
        let todayStart = MySchoolDateHelper.startOfDay(now)
        let isPeriodStarted = pStart.map { $0 <= todayStart } ?? true

        let filteredMarks = snapshot.marks.filter { mark in
            guard period != nil else { return true }

            if let start = pStart, let end = pEnd,
               let markDate = MySchoolDateHelper.parseDate(mark.markDate) {
                return markDate >= start && markDate <= end
            }

            if let pid = targetPeriodId, !pid.isEmpty,
               let mPid = mark.periodId, !mPid.isEmpty {
                return mPid == pid
            }

            return false
        }

        var marksBySubject: [String: [MarkDTO]] = [:]
        for mark in filteredMarks {
            let subject = cleanSubjectName(mark.subjectName)
            marksBySubject[subject, default: []].append(mark)
        }

        var skipsBySubject: [String: Int] = [:]
        for lesson in snapshot.lessons where lesson.isSkipped {
            if let start = pStart, let end = pEnd,
               let lDate = MySchoolDateHelper.parseDate(lesson.startDatetime) {
                guard lDate >= start && lDate <= end else { continue }
            }
            let subject = cleanSubjectName(lesson.subjectName)
            skipsBySubject[subject, default: 0] += 1
        }

        var periodMarksMap: [String: PeriodMarkDTO] = [:]
        for wrapper in snapshot.periodMarks {
            for pm in (wrapper.periods ?? []) {
                if let pid = targetPeriodId, !pid.isEmpty, pm.periodId != pid { continue }
                let subject = cleanSubjectName(pm.subjectName)
                periodMarksMap[subject] = pm
            }
        }

        let weeklyFreqs = weeklyLessonFrequencies(in: snapshot)

        var allSubjects = Set(marksBySubject.keys).union(periodMarksMap.keys)
        if isPeriodStarted {
            allSubjects.formUnion(weeklyFreqs.keys)
        }

        return allSubjects.map { subject in
            let list = (marksBySubject[subject] ?? []).sorted {
                ($0.markDate ?? "") > ($1.markDate ?? "")
            }
            let avg = weightedAverage(marks: list)
            let pm = periodMarksMap[subject]
            let fact = pm?.fivepointFact?.value ?? pm?.fact?.value
            let hasFinalMark = !(fact?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            let freq = weeklyFreqs[subject]
            let gradedCount = list.filter { $0.numericValue != nil }.count

            var missingMarks: Int? = nil
            if period != nil, isPeriodStarted, !hasFinalMark,
               let freq, (1...2).contains(freq) {
                let required = freq * 3
                if gradedCount < required {
                    missingMarks = required - gradedCount
                }
            }

            return SubjectGradeSummary(
                id: subject,
                subjectName: subject,
                marks: list,
                weightedAverage: avg,
                periodFact: fact,
                periodPlan: pm?.fivepointRecentPlan?.value ?? pm?.recentPlan?.value,
                skipsCount: skipsBySubject[subject] ?? 0,
                lessonsPerWeek: freq,
                missingMarksForAttestation: missingMarks
            )
        }
        .sorted { $0.subjectName.localizedCaseInsensitiveCompare($1.subjectName) == .orderedAscending }
    }

    static func overallGPA(from summaries: [SubjectGradeSummary]) -> Double? {
        let avgs = summaries.compactMap(\.weightedAverage)
        guard !avgs.isEmpty else { return nil }
        return avgs.reduce(0, +) / Double(avgs.count)
    }

    // MARK: - Schedule-based Ask Radar

    @MainActor
    static func askRadar(
        for date: Date,
        in snapshot: DiarySnapshot?,
        store: LocalUserStore,
        now: Date = Date()
    ) -> [AskRadarItem] {
        guard let snapshot else { return [] }

        let thresholds = store.gradeThresholds
        let currentPeriod = activePeriod(in: snapshot, at: date) ?? activePeriod(in: snapshot, at: now)
        let summaries = subjectSummaries(in: snapshot, period: currentPeriod, now: now)
        let summaryMap = Dictionary(uniqueKeysWithValues: summaries.map { ($0.subjectName.lowercased(), $0) })

        let scheduledLessons = lessons(for: date, in: snapshot, store: store)
        let cal = MySchoolDateHelper.calendar
        let refDay = cal.startOfDay(for: date)

        return scheduledLessons.compactMap { item -> AskRadarItem? in
            guard !item.lesson.isCancelled else { return nil }

            let subject = cleanSubjectName(item.lesson.subjectName)
            let lower = subject.lowercased()
            if isNonGradedActivity(subject) || lower.contains("физкульт") || lower.contains("физическ") {
                return nil
            }

            let summary = summaryMap[lower]
            let count = summary?.markCount ?? 0
            let avg = summary?.weightedAverage
            let lastDate = summary?.latestMarkDate
            let daysSince: Int? = lastDate.flatMap {
                max(0, cal.dateComponents([.day], from: cal.startOfDay(for: $0), to: refDay).day ?? 0)
            }

            var score = 20
            var reasons: [String] = []

            if let missing = summary?.missingMarksForAttestation {
                score += 24
                reasons.append("Неаттестация (не хватает \(missing))")
            }

            if count == 0 {
                score += 40
                reasons.append("Нет оценок в четверти")
            } else if count <= 2 {
                score += 28
                reasons.append("Мало оценок (\(count))")
            } else if count == 3 {
                score += 12
                reasons.append("Всего 3 оценки")
            }

            if let days = daysSince {
                if days >= 14 {
                    score += 28
                    reasons.append("Давно без оценок (\(days) дн.)")
                } else if days >= 7 {
                    score += 16
                    reasons.append("Без оценок \(days) дн.")
                } else if days <= 2 {
                    score -= 18
                    reasons.append("Недавно спрашивали")
                }
            }

            if let avg {
                let borders = [thresholds.five, thresholds.four, thresholds.three]
                if borders.contains(where: { abs(avg - $0) <= 0.12 }) {
                    score += 15
                    reasons.append(String(format: "Спорный балл (%.2f)", avg))
                }
            }

            if !item.homeworks.isEmpty {
                score += 8
                reasons.append("Есть ДЗ на урок")
            }

            let clamped = min(99, max(5, score))
            let level: AskRiskLevel
            if clamped >= 65 {
                level = .high
            } else if clamped >= 40 {
                level = .medium
            } else {
                level = .low
            }

            if reasons.isEmpty {
                reasons.append("Оценок хватает, шанс низкий")
            }

            return AskRadarItem(
                id: item.id,
                lessonNumber: item.lessonNumber,
                timeText: item.timeRangeText,
                room: item.resolvedRoom,
                subjectName: subject,
                score: clamped,
                level: level,
                markCount: count,
                daysSinceLastMark: daysSince,
                average: avg,
                reasons: reasons
            )
        }
    }

    static func nextDayWithLessons(after date: Date, in snapshot: DiarySnapshot?) -> Date? {
        guard let snapshot else { return nil }
        let cal = MySchoolDateHelper.calendar
        let start = cal.startOfDay(for: date)

        let futureDates = snapshot.lessons
            .filter { !$0.isCancelled && !isIgnoredSubject($0.subjectName) }
            .compactMap { MySchoolDateHelper.parseDate($0.startDatetime) }
            .map { cal.startOfDay(for: $0) }
            .filter { $0 > start }

        return futureDates.min()
    }

    // MARK: - Helpers

    private static func weeklyLessonFrequencies(in snapshot: DiarySnapshot) -> [String: Int] {
        let cal = MySchoolDateHelper.calendar
        var countsBySubjectAndWeek: [String: [String: Int]] = [:]

        for lesson in snapshot.lessons where !lesson.isCancelled && !isIgnoredSubject(lesson.subjectName) {
            let name = cleanSubjectName(lesson.subjectName)
            guard !isNonGradedActivity(name) else { continue }
            guard let date = MySchoolDateHelper.parseDate(lesson.startDatetime) else { continue }
            let y = cal.component(.yearForWeekOfYear, from: date)
            let w = cal.component(.weekOfYear, from: date)
            countsBySubjectAndWeek[name, default: [:]]["\(y)-\(w)", default: 0] += 1
        }

        var result: [String: Int] = [:]
        for (subject, weekMap) in countsBySubjectAndWeek {
            let counts = weekMap.values.sorted()
            guard !counts.isEmpty else { continue }
            result[subject] = counts[counts.count / 2]
        }
        return result
    }

    private static func isNonGradedActivity(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("разг") ||
            lower.contains("важн") ||
            lower.contains("горизонт") ||
            lower.contains("профориент") ||
            lower.contains("классн")
    }

    @MainActor
    private static func makeHomeworkItem(
        _ hw: HomeworkDTO,
        statusMap: [String: Bool],
        store: LocalUserStore,
        now: Date = Date()
    ) -> HomeworkItem {
        let dueDate = MySchoolDateHelper.parseDate(hw.planReadyDate)
        let dueKey = dueDate.map { MySchoolDateHelper.dayKey(for: $0) } ?? (hw.planReadyDate ?? "")
        let serverCompleted = statusMap[hw.stableId] ?? (hw.homeworksId.flatMap { statusMap[$0] } ?? false)
        let completed = store.isHomeworkCompleted(id: hw.stableId, serverCompleted: serverCompleted)

        let todayStart = MySchoolDateHelper.startOfDay(now)
        let overdue = !completed && (dueDate.map { $0 < todayStart } ?? false)

        return HomeworkItem(
            homework: hw,
            dueDate: dueDate,
            dueDayKey: dueKey,
            serverCompleted: serverCompleted,
            isCompleted: completed,
            isOverdue: overdue
        )
    }

    private static func homeworkStatusMap(from statuses: [HomeworkStatusDTO]) -> [String: Bool] {
        var map: [String: Bool] = [:]
        for status in statuses {
            if let id = status.homeworkId, !id.isEmpty {
                map[id] = status.completed?.value ?? false
            }
        }
        return map
    }

    private static func sortMinutes(for raw: String?) -> Int {
        guard let dt = MySchoolDateHelper.parseDateTime(raw) else { return Int.max }
        let c = MySchoolDateHelper.calendar.dateComponents([.hour, .minute], from: dt)
        let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return mins == 0 ? 24 * 60 : mins
    }

    private static func matchBellSlot(
        for startDate: Date?,
        fallbackIndex: Int,
        slots: [BellSlot]
    ) -> BellSlot? {
        guard !slots.isEmpty else { return nil }
        if let startDate {
            let comps = MySchoolDateHelper.calendar.dateComponents([.hour, .minute], from: startDate)
            let mins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            if let best = slots.min(by: {
                abs($0.startMinutesFromMidnight - mins) < abs($1.startMinutesFromMidnight - mins)
            }), abs(best.startMinutesFromMidnight - mins) <= 25 {
                return best
            }
            return nil
        }
        return fallbackIndex < slots.count ? slots[fallbackIndex] : nil
    }

    private static func cleanSubjectName(_ raw: String?) -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Без названия" : trimmed
    }

    private static func isSameSubject(_ a: String?, _ b: String?) -> Bool {
        cleanSubjectName(a).lowercased() == cleanSubjectName(b).lowercased()
    }
}