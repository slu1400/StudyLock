import Foundation

public struct DayStudy: Hashable, Identifiable, Sendable {
    public var id: String { dayKey }
    public var dayKey: String
    public var date: Date
    public var seconds: Double
}

public struct SubjectStudy: Hashable, Identifiable, Sendable {
    public var id: String { subjectId }
    public var subjectId: String
    public var seconds: Double
    public var remainingLessons: Int
    public var totalLessons: Int
}

public enum Forecast: Hashable, Sendable {
    /// ما فيه بيانات كافية (أقل من يوم مذاكرة كامل).
    case notEnoughData
    /// متقدم: تخلص قبل الموعد بعدد أيام.
    case ahead(days: Int)
    case onTrack
    /// متأخر: تحتاج عدد دروس باليوم.
    case behind(lessonsPerDay: Double)
    case done
}

public struct StatsSnapshot: Hashable, Sendable {
    public var studySeconds: Double
    public var lessonsDone: Int
    public var lessonsTotal: Int
    public var shortBreaks: Int
    public var longBreaks: Int
    public var breakMinutes: Double
    public var meals: Int
    public var goalsAchieved: Int
    public var goalsTotal: Int
    public var attempts: Int
    public var averageBestScore: Double?
    public var firstAttemptPassRate: Double?
    public var daily: [DayStudy]
    public var subjects: [SubjectStudy]
    public var forecast: Forecast
    public var weakLessons: [String]
    public var frequentMistakes: [String]
    /// أفضل ساعتين (بداية الساعة) بعد ٣ أيام مذاكرة.
    public var bestHour: Int?
    public var hasAnyData: Bool
}

extension StateEngine {
    public func stats(todayOnly: Bool) -> StatsSnapshot {
        let s = state
        let tz = state.period?.timeZone ?? .current
        let dayStart = settings.dayStartOffsetSeconds
        let today = s.dayKey
        func inRange(_ d: Date) -> Bool {
            !todayOnly || DayMath.dayKey(d, timeZone: tz, dayStart: dayStart) == today
        }
        let lessons = selectedLessons
        let doneCount: Int
        if todayOnly { doneCount = s.completionsByDay[today] ?? 0 } else { doneCount = lessons.filter(isComplete).count }
        let events = s.events.filter { inRange($0.start) }
        let breakEvents = events.filter { $0.kind == .shortBreak || $0.kind == .longBreak }
        let breakMinutes = breakEvents.reduce(0.0) { $0 + (($1.end ?? now).timeIntervalSince($1.start)) / 60 }
        let attempts = s.attempts.filter { $0.submitted && !$0.isReview && inRange($0.startedAt) }

        // متوسط أفضل درجة، ونسبة النجاح من أول محاولة
        let best = lessons.compactMap { s.progress[$0]?.bestScore }
        var firstTry: [Bool] = []
        var seen = Set<String>()
        for a in s.attempts.sorted(by: { $0.startedAt < $1.startedAt }) where a.submitted && !a.isReview {
            guard let lk = a.lessonKey, !seen.contains(lk) else { continue }
            seen.insert(lk)
            firstTry.append((a.score ?? 0) > settings.passAbovePercent)
        }

        // الرسم اليومي
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.timeZone = tz
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        var daily: [DayStudy] = []
        if let p = s.period {
            var d = p.start
            let end = min(now, p.deadline)
            var guardCount = 0
            while d <= end.addingTimeInterval(86400), guardCount < 400 {
                let key = DayMath.dayKey(d, timeZone: tz, dayStart: dayStart)
                if daily.last?.dayKey != key, key <= today {
                    daily.append(DayStudy(dayKey: key, date: fmt.date(from: key) ?? d, seconds: s.studyByDay[key] ?? 0))
                }
                d = d.addingTimeInterval(86400)
                guardCount += 1
            }
        }

        let subjects: [SubjectStudy] = catalog.subjects.compactMap { sub in
            let mine = lessons.filter { LessonKey.subjectId($0) == sub.id }
            guard !mine.isEmpty else { return nil }
            return SubjectStudy(subjectId: sub.id, seconds: s.studyBySubject[sub.id] ?? 0,
                                remainingLessons: mine.filter { !isComplete($0) }.count, totalLessons: mine.count)
        }

        let weak = lessons.filter { (s.progress[$0]?.failedAttempts ?? 0) >= 2 }
        let frequent = s.mistakes.values.filter { $0.wrongCount >= 2 }.sorted { $0.wrongCount > $1.wrongCount }.map(\.questionKey)

        let studyDays = s.studyByDay.filter { $0.value > 0 }.count
        var bestHour: Int?
        if studyDays >= 3, !s.achievementsByHour.isEmpty {
            var bestScore = -1
            for h in 0..<24 {
                let sc = (s.achievementsByHour[String(h)] ?? 0) + (s.achievementsByHour[String((h + 1) % 24)] ?? 0)
                if sc > bestScore { bestScore = sc; bestHour = h }
            }
        }

        let total = todayOnly ? (s.studyByDay[today] ?? 0) : s.studyByDay.values.reduce(0, +)
        return StatsSnapshot(
            studySeconds: total,
            lessonsDone: doneCount, lessonsTotal: lessons.count,
            shortBreaks: breakEvents.filter { $0.kind == .shortBreak }.count,
            longBreaks: breakEvents.filter { $0.kind == .longBreak }.count,
            breakMinutes: breakMinutes,
            meals: events.filter { $0.kind == .meal }.count,
            goalsAchieved: s.goalsAchieved, goalsTotal: s.goalsTotal,
            attempts: attempts.count,
            averageBestScore: best.isEmpty ? nil : best.reduce(0, +) / Double(best.count),
            firstAttemptPassRate: firstTry.isEmpty ? nil : Double(firstTry.filter { $0 }.count) / Double(firstTry.count) * 100,
            daily: daily, subjects: subjects, forecast: forecast(), weakLessons: weak, frequentMistakes: Array(frequent.prefix(5)),
            bestHour: bestHour, hasAnyData: s.studyByDay.values.reduce(0, +) >= 3600)
    }

    /// توقع الانتهاء من سرعتك في آخر ٣ أيام، مقارنة بموعد النهاية.
    public func forecast() -> Forecast {
        guard let p = state.period else { return .notEnoughData }
        let remaining = p.lessons.filter { !isComplete($0) }.count
        if remaining == 0 { return .done }
        let elapsedDays = now.timeIntervalSince(p.start) / 86400
        guard elapsedDays >= 1 else { return .notEnoughData }
        let tz = p.timeZone
        let dayStart = settings.dayStartOffsetSeconds
        var keys: [String] = []
        for i in 1...3 {
            keys.append(DayMath.dayKey(now.addingTimeInterval(-Double(i) * 86400), timeZone: tz, dayStart: dayStart))
        }
        keys.append(state.dayKey)
        let span = min(3, elapsedDays)
        let completed = Double(keys.reduce(0) { $0 + (state.completionsByDay[$1] ?? 0) })
        let rate = completed / max(1, span)
        let daysLeft = p.deadline.timeIntervalSince(now) / 86400
        guard daysLeft > 0 else { return .behind(lessonsPerDay: Double(remaining)) }
        if rate <= 0 { return .behind(lessonsPerDay: Double(remaining) / daysLeft) }
        let needDays = Double(remaining) / rate
        let diff = daysLeft - needDays
        if diff >= 1 { return .ahead(days: Int(diff.rounded(.down))) }
        if diff > -0.5 { return .onTrack }
        return .behind(lessonsPerDay: Double(remaining) / daysLeft)
    }
}
