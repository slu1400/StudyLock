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

// MARK: - الهدف اليومي، السلسلة، الجاهزية، الملخص الأسبوعي، الخطة اليومية، تقييم الدرس

public struct DailyGoalProgress: Hashable, Sendable {
    public var goal: DailyGoal
    /// دروس أو دقائق اليوم حسب نوع الهدف.
    public var done: Int
    public var fraction: Double
    public var achieved: Bool
}

public struct SubjectReadiness: Hashable, Identifiable, Sendable {
    public var id: String { subjectId }
    public var subjectId: String
    /// من ٠ إلى ١٠٠.
    public var percent: Int
    public var completion: Double
    public var averageScore: Double?
    public var studySeconds: Double
    public var openMistakes: Int
}

public struct WeeklySummary: Hashable, Sendable {
    public var studySeconds: Double
    public var previousStudySeconds: Double
    public var lessonsDone: Int
    public var previousLessonsDone: Int
    public var tests: Int
    public var averageScore: Double?
    public var activeDays: Int
    /// مواد نسبة إنجازها أقل من باقي المواد بوضوح.
    public var behindSubjects: [String]
    /// دروس رسب فيها مرتين أو أكثر وما نجح فيها للحين.
    public var weakLessons: [String]
}

public struct DailyPlan: Hashable, Sendable {
    public var lessonsPerDay: Int
    public var daysLeft: Int
    public var remaining: Int
    public var doneToday: Int
    /// الدروس المقترحة لباقي اليوم، بالترتيب.
    public var today: [String]
    /// اليوم يوم راحة (ما عليه دروس جديدة).
    public var isOffDay: Bool = false
    /// بدأت فترة المراجعة.
    public var reviewing: Bool = false
    /// آخر يوم للدروس الجديدة (قبل المراجعة أو موعد النهاية).
    public var lessonsEnd: Date? = nil
}

public enum LessonRating: String, Hashable, Sendable { case thorough, good, quick, notStarted }

public struct LessonReport: Hashable, Sendable {
    public var seconds: Double
    public var pagesRead: Int
    public var pageCount: Int
    public var rating: LessonRating
}

extension StateEngine {
    /// يوم يدخل في السلسلة لو ذاكرت فيه نص ساعة على الأقل.
    public static let streakMinSeconds: Double = 30 * 60

    private func dayKey(daysAgo i: Int) -> String {
        DayMath.dayKey(now.addingTimeInterval(-Double(i) * 86400), timeZone: state.period?.timeZone ?? .current,
                       dayStart: settings.dayStartOffsetSeconds)
    }

    public func dailyGoalProgress() -> DailyGoalProgress? {
        guard let g = state.dailyGoal, g.target > 0 else { return nil }
        let done: Int
        switch g.kind {
        case .lessons: done = state.completionsByDay[state.dayKey] ?? 0
        case .minutes: done = Int(((state.studyByDay[state.dayKey] ?? 0) + state.pendingStatsSeconds) / 60)
        }
        let f = min(1, Double(done) / Double(g.target))
        return DailyGoalProgress(goal: g, done: done, fraction: f, achieved: done >= g.target)
    }

    /// عدد أيام المذاكرة المتتالية. اليوم يدخل لو وصل الحد، وإذا ما وصل للحين السلسلة تحسب من أمس.
    public func studyStreak() -> Int {
        var count = 0
        var i = (state.studyByDay[state.dayKey] ?? 0) >= Self.streakMinSeconds ? 0 : 1
        var seen = Set<String>()
        while i < 400 {
            let key = dayKey(daysAgo: i)
            if seen.contains(key) { i += 1; continue }
            seen.insert(key)
            guard (state.studyByDay[key] ?? 0) >= Self.streakMinSeconds else { break }
            count += 1
            i += 1
        }
        return count
    }

    /// الجاهزية لكل مادة: الإنجاز، وأفضل الدرجات (للمواد اللي فيها اختبارات)، والوقت، ناقص الأخطاء المفتوحة.
    public func readiness() -> [SubjectReadiness] {
        let lessons = selectedLessons
        return catalog.subjects.compactMap { sub in
            let mine = lessons.filter { LessonKey.subjectId($0) == sub.id }
            guard !mine.isEmpty else { return nil }
            let completion = Double(mine.filter(isComplete).count) / Double(mine.count)
            let seconds = state.studyBySubject[sub.id] ?? 0
            let perLesson: Double = sub.hasTests ? 40 * 60 : max(10, sub.minLessonMinutes ?? 15) * 60 * 1.5
            let timeFactor = min(1, seconds / max(1, perLesson * Double(mine.count)))
            let mistakes = state.mistakes.values.filter { LessonKey.subjectId($0.lessonKey) == sub.id }.count
            var avg: Double?
            let value: Double
            if sub.hasTests {
                let graded = mine.filter { state.progress[$0]?.status != .exempt }
                let scores = graded.compactMap { state.progress[$0]?.bestScore }
                avg = scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count)
                // الدروس اللي ما اختبرها تنحسب صفر في عامل الدرجات.
                let scoreFactor = graded.isEmpty ? completion : graded.reduce(0.0) { $0 + (state.progress[$1]?.bestScore ?? 0) } / Double(graded.count) / 100
                let penalty = min(0.15, Double(mistakes) * 0.01)
                value = 0.5 * completion + 0.35 * scoreFactor + 0.15 * timeFactor - penalty
            } else {
                value = 0.8 * completion + 0.2 * timeFactor
            }
            let pct = Int((max(0, min(1, value)) * 100).rounded())
            return SubjectReadiness(subjectId: sub.id, percent: pct, completion: completion, averageScore: avg,
                                    studySeconds: seconds, openMistakes: mistakes)
        }
    }

    /// آخر ٧ أيام (مع اليوم) مقارنة بالأسبوع اللي قبلها.
    public func weeklySummary() -> WeeklySummary {
        var thisKeys: [String] = [], prevKeys: [String] = []
        for i in 0..<14 {
            let k = dayKey(daysAgo: i)
            if i < 7 { if !thisKeys.contains(k) { thisKeys.append(k) } } else if !thisKeys.contains(k), !prevKeys.contains(k) { prevKeys.append(k) }
        }
        func sum(_ keys: [String], _ d: [String: Double]) -> Double { keys.reduce(0) { $0 + (d[$1] ?? 0) } }
        func sumI(_ keys: [String], _ d: [String: Int]) -> Int { keys.reduce(0) { $0 + (d[$1] ?? 0) } }
        let weekStart = now.addingTimeInterval(-7 * 86400)
        let tests = state.attempts.filter { $0.submitted && !$0.isReview && $0.startedAt >= weekStart }
        let scores = tests.compactMap(\.score)
        let lessons = selectedLessons
        let overall = lessons.isEmpty ? 0 : Double(lessons.filter(isComplete).count) / Double(lessons.count)
        let behind: [String] = catalog.subjects.compactMap { sub in
            let mine = lessons.filter { LessonKey.subjectId($0) == sub.id }
            guard !mine.isEmpty else { return nil }
            let done = mine.filter(isComplete).count
            guard done < mine.count else { return nil }
            return Double(done) / Double(mine.count) < overall - 0.1 ? sub.id : nil
        }
        let weak = lessons.filter { (state.progress[$0]?.failedAttempts ?? 0) >= 2 && !isComplete($0) }
        return WeeklySummary(studySeconds: sum(thisKeys, state.studyByDay), previousStudySeconds: sum(prevKeys, state.studyByDay),
                             lessonsDone: sumI(thisKeys, state.completionsByDay), previousLessonsDone: sumI(prevKeys, state.completionsByDay),
                             tests: tests.count, averageScore: scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count),
                             activeDays: thisKeys.filter { (state.studyByDay[$0] ?? 0) >= 15 * 60 }.count,
                             behindSubjects: behind, weakLessons: weak)
    }

    /// خطة مقترحة (مو إلزامية): الدروس الباقية موزعة على الأيام الباقية، ودروس اليوم موزعة على المواد.
    public func dailyPlan() -> DailyPlan? {
        guard let p = state.period else { return nil }
        let remainingKeys = selectedLessons.filter { !isComplete($0) }
        let doneToday = state.completionsByDay[state.dayKey] ?? 0
        let tz = p.timeZone
        let todayStart = DayMath.nextDayStart(after: now, timeZone: tz, dayStart: settings.dayStartOffsetSeconds).addingTimeInterval(-86400)
        let prefs = state.prefs ?? StudyPrefs()
        let end = min(p.deadline, prefs.reviewFrom ?? p.deadline)
        let reviewing = prefs.reviewFrom.map { now >= $0 } ?? false
        let off = Set(prefs.offWeekdays ?? [])
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        func isOff(_ dayStart: Date) -> Bool { off.contains(cal.component(.weekday, from: dayStart.addingTimeInterval(12 * 3600))) }
        let todayOff = !reviewing && isOff(todayStart)
        // أيام المذاكرة الباقية (بدون أيام الراحة)، واليوم منها لو مو راحة.
        var studyDays = 0
        var d = todayStart
        while d < end && studyDays < 400 {
            if !isOff(d) { studyDays += 1 }
            d = d.addingTimeInterval(86400)
        }
        let daysLeft = reviewing ? 1 : max(1, studyDays)
        let perDay = todayOff ? 0 : Int(ceil(Double(remainingKeys.count + doneToday) / Double(daysLeft)))
        let leftToday = max(0, min(remainingKeys.count, perDay - doneToday))
        var picks: [String] = []
        if leftToday > 0 {
            let order = catalog.allLessons.map(\.key).filter { remainingKeys.contains($0) }
            var pools = Dictionary(grouping: order, by: LessonKey.subjectId)
            let subjectOrder = catalog.subjects.map(\.id)
            var taken: [String: Int] = [:]
            if let first = suggestedLesson(), order.contains(first) {
                picks.append(first)
                pools[LessonKey.subjectId(first)]?.removeAll { $0 == first }
                taken[LessonKey.subjectId(first), default: 0] += 1
            }
            func score(_ id: String) -> Double { Double(pools[id]?.count ?? 0) / Double(1 + (taken[id] ?? 0)) }
            while picks.count < leftToday {
                // المادة اللي باقي فيها أكثر نسبةً للي أخذناه منها اليوم، وعند التعادل اللي أخذنا منها أقل.
                let candidates = subjectOrder.filter { !(pools[$0] ?? []).isEmpty }
                let best = candidates.min { a, b in
                    let sa = score(a), sb = score(b)
                    if sa != sb { return sa > sb }
                    let ta = taken[a] ?? 0, tb = taken[b] ?? 0
                    if ta != tb { return ta < tb }
                    return (subjectOrder.firstIndex(of: a) ?? 0) < (subjectOrder.firstIndex(of: b) ?? 0)
                }
                guard let sid = best, let k = pools[sid]?.first else { break }
                pools[sid]?.removeFirst()
                taken[sid, default: 0] += 1
                picks.append(k)
            }
        }
        return DailyPlan(lessonsPerDay: perDay, daysLeft: daysLeft, remaining: remainingKeys.count, doneToday: doneToday, today: picks,
                         isOffDay: todayOff, reviewing: reviewing, lessonsEnd: end)
    }

    /// تقييم الدرس: الوقت فيه والصفحات المقروءة.
    public func lessonReport(lessonKey: String) -> LessonReport? {
        guard let ref = catalog.lesson(key: lessonKey) else { return nil }
        let seconds = lessonSecondsSpent(lessonKey: lessonKey)
        let count = ref.lesson.pageCount
        let read = (state.pageSeconds[lessonKey] ?? [:]).values.filter { $0 >= settings.secondsPerPage }.count
        let rating: LessonRating
        if seconds < 60 && read == 0 { rating = .notStarted }
        else {
            let readFraction = count == 0 ? 1 : Double(min(read, count)) / Double(count)
            let perPage = seconds / Double(max(1, count))
            if readFraction >= 0.8 && perPage >= 60 { rating = .thorough }
            else if readFraction < 0.5 || perPage < 25 { rating = .quick }
            else { rating = .good }
        }
        return LessonReport(seconds: seconds, pagesRead: min(read, count), pageCount: count, rating: rating)
    }
}

// MARK: - البحث بالعربي

public enum ArabicSearch {
    /// يشيل التشكيل والتطويل، ويوحّد الهمزات والتاء المربوطة والألف المقصورة، والأرقام الهندية.
    public static func normalize(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        var lastSpace = true
        for u in s.unicodeScalars {
            switch u.value {
            case 0x064B...0x065F, 0x0670, 0x0640, 0x06D6...0x06ED, 0x0621: continue
            case 0x0622, 0x0623, 0x0625, 0x0671: out.append("ا"); lastSpace = false
            case 0x0624: out.append("و"); lastSpace = false
            case 0x0626, 0x0649: out.append("ي"); lastSpace = false
            case 0x0629: out.append("ه"); lastSpace = false
            case 0x0660...0x0669: out.append(Unicode.Scalar(u.value - 0x0660 + 0x30)!); lastSpace = false
            default:
                if CharacterSet.whitespacesAndNewlines.contains(u) || CharacterSet.punctuationCharacters.contains(u) {
                    if !lastSpace { out.append(" "); lastSpace = true }
                } else {
                    out.append(u); lastSpace = false
                }
            }
        }
        return String(out).lowercased().trimmingCharacters(in: .whitespaces)
    }

    public static func tokens(_ query: String) -> [String] {
        normalize(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }
}

public struct SearchHit: Hashable, Identifiable, Sendable {
    public enum Kind: String, Hashable, Sendable { case lesson, question }
    public var id: String { key }
    public var kind: Kind
    /// مفتاح الدرس أو مفتاح السؤال.
    public var key: String
    public var lessonKey: String
    public var title: String
    public var page: Int?
}

/// فهرس بحث في عناوين الدروس ونصوص الأسئلة (بدون الإجابات). ينبني مرة وحدة.
public final class SearchIndex: @unchecked Sendable {
    private let entries: [(hit: SearchHit, norm: String)]

    public init(catalog: ContentCatalog, lessons: [String], questions: (String) -> [Question]) {
        var list: [(SearchHit, String)] = []
        let wanted = Set(lessons)
        for ref in catalog.allLessons where wanted.contains(ref.key) {
            let text = "\(ref.lesson.title) \(ref.unit.title) \(ref.subject.name)"
            list.append((SearchHit(kind: .lesson, key: ref.key, lessonKey: ref.key, title: ref.lesson.title, page: nil), ArabicSearch.normalize(text)))
        }
        for ref in catalog.allLessons where wanted.contains(ref.key) && ref.subject.hasTests {
            for q in questions(ref.key) {
                let text = ([q.text] + (q.choices ?? []).map(\.text)).joined(separator: " ")
                list.append((SearchHit(kind: .question, key: LessonKey.question(ref.key, q.id), lessonKey: ref.key, title: q.text, page: q.page),
                             ArabicSearch.normalize(text)))
            }
        }
        entries = list
    }

    public var count: Int { entries.count }

    public func search(_ query: String, limit: Int = 60) -> [SearchHit] {
        let t = ArabicSearch.tokens(query)
        guard !t.isEmpty else { return [] }
        var out: [SearchHit] = []
        for e in entries where t.allSatisfy({ e.norm.contains($0) }) {
            out.append(e.hit)
            if out.count >= limit { break }
        }
        return out
    }
}

// MARK: - خريطة القوة والضعف

public enum StrengthLevel: String, Hashable, Sendable { case strong, medium, weak, untested }

public struct LessonStrength: Hashable, Identifiable, Sendable {
    public var id: String { lessonKey }
    public var lessonKey: String
    public var level: StrengthLevel
    public var bestScore: Double?
    public var failedAttempts: Int
    public var openMistakes: Int
}

extension StateEngine {
    /// لكل درس مختار في مادة فيها اختبارات: قوي (٩٠٪ فأكثر وأخطاء قليلة)، متوسط، ضعيف (رسب مرتين أو أفضل درجة أقل من النجاح أو أخطاء كثيرة)، أو ما اختبره.
    public func lessonStrengths() -> [LessonStrength] {
        var mistakesByLesson: [String: Int] = [:]
        for m in state.mistakes.values { mistakesByLesson[m.lessonKey, default: 0] += 1 }
        return selectedLessons.compactMap { key in
            guard let ref = catalog.lesson(key: key), ref.subject.hasTests else { return nil }
            let p = state.progress[key] ?? LessonProgress()
            let open = mistakesByLesson[key] ?? 0
            let level: StrengthLevel
            if let best = p.bestScore {
                if best <= settings.passAbovePercent || (p.failedAttempts >= 2 && p.status != .passed) || open >= 5 { level = .weak }
                else if best >= 90 && open <= 1 { level = .strong }
                else { level = .medium }
            } else {
                level = .untested
            }
            return LessonStrength(lessonKey: key, level: level, bestScore: p.bestScore, failedAttempts: p.failedAttempts, openMistakes: open)
        }
    }
}


// MARK: - أوقات الصلاة (الرياض، تقويم أم القرى)

public enum Prayer: String, CaseIterable, Sendable {
    case fajr, dhuhr, asr, maghrib, isha
    public var arabic: String {
        switch self { case .fajr: return "الفجر"; case .dhuhr: return "الظهر"; case .asr: return "العصر"; case .maghrib: return "المغرب"; case .isha: return "العشاء" }
    }
}

/// حساب فلكي بدون إنترنت. أم القرى: الفجر ١٨٫٥ درجة، والعشاء بعد المغرب بساعة ونص (ساعتين في رمضان).
public enum PrayerTimes {
    public static let riyadh = (lat: 24.7136, lon: 46.6753)
    public static let riyadhZone = TimeZone(identifier: "Asia/Riyadh") ?? TimeZone(secondsFromGMT: 3 * 3600)!

    /// أوقات صلوات اليوم اللي فيه `date` (بتوقيت الرياض).
    public static func times(on date: Date, lat: Double = riyadh.lat, lon: Double = riyadh.lon,
                             zone: TimeZone = riyadhZone) -> [Prayer: Date] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day,
              let midnight = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return [:] }
        let tz = Double(zone.secondsFromGMT(for: midnight)) / 3600
        let jd = julian(y, m, d) - lon / (15 * 24)
        func rad(_ x: Double) -> Double { x * .pi / 180 }
        func deg(_ x: Double) -> Double { x * 180 / .pi }
        func fix(_ a: Double, _ b: Double) -> Double { let r = a - b * floor(a / b); return r < 0 ? r + b : r }
        func sun(_ t: Double) -> (decl: Double, eqt: Double) {
            let D = jd + t - 2451545.0
            let g = fix(357.529 + 0.98560028 * D, 360)
            let q = fix(280.459 + 0.98564736 * D, 360)
            let L = fix(q + 1.915 * sin(rad(g)) + 0.020 * sin(rad(2 * g)), 360)
            let e = 23.439 - 0.00000036 * D
            let RA = fix(deg(atan2(cos(rad(e)) * sin(rad(L)), cos(rad(L)))) / 15, 24)
            let decl = deg(asin(sin(rad(e)) * sin(rad(L))))
            let eqt = q / 15 - RA
            return (decl, eqt - 24 * (eqt / 24).rounded())
        }
        func noon(_ t: Double) -> Double { fix(12 - sun(t).eqt, 24) }
        /// الوقت (بالساعات) لما تكون الشمس بزاوية `angle` تحت الأفق.
        func sunAngle(_ angle: Double, _ t: Double, ccw: Bool) -> Double {
            let decl = sun(t).decl
            let v = (-sin(rad(angle)) - sin(rad(decl)) * sin(rad(lat))) / (cos(rad(decl)) * cos(rad(lat)))
            let T = deg(acos(max(-1, min(1, v)))) / 15
            return noon(t) + (ccw ? -T : T)
        }
        func asr(_ t: Double) -> Double {
            let decl = sun(t).decl
            let angle = -deg(atan(1 / (1 + tan(rad(abs(lat - decl))))))
            return sunAngle(angle, t, ccw: false)
        }
        let fajr = sunAngle(18.5, 5.0 / 24, ccw: true)
        let dhuhr = noon(12.0 / 24) + 1.0 / 60
        let asrT = asr(13.0 / 24)
        let maghrib = sunAngle(0.833, 18.0 / 24, ccw: false)
        let hijri = Calendar(identifier: .islamicUmmAlQura).component(.month, from: date)
        let isha = maghrib + (hijri == 9 ? 2.0 : 1.5)
        func at(_ h: Double) -> Date {
            let local = h + tz - lon / 15
            return midnight.addingTimeInterval((local * 3600).rounded())
        }
        return [.fajr: at(fajr), .dhuhr: at(dhuhr), .asr: at(asrT), .maghrib: at(maghrib), .isha: at(isha)]
    }

    private static func julian(_ y: Int, _ m: Int, _ d: Int) -> Double {
        var Y = Double(y), M = Double(m)
        if M <= 2 { Y -= 1; M += 12 }
        let A = floor(Y / 100), B = 2 - A + floor(A / 4)
        return floor(365.25 * (Y + 4716)) + floor(30.6001 * (M + 1)) + Double(d) + B - 1524.5
    }

    /// الصلاة الجاية من `now` (تدور لبكرة لو خلصت صلوات اليوم).
    public static func next(after now: Date) -> (prayer: Prayer, at: Date)? {
        for offset in 0...1 {
            let day = now.addingTimeInterval(Double(offset) * 86400)
            let t = times(on: day)
            for p in Prayer.allCases { if let d = t[p], d > now { return (p, d) } }
        }
        return nil
    }
}
