import Foundation

/// الإعدادات من ملف المحتوى. أي قيمة ناقصة تاخذ القيمة الافتراضية من الخطة.
public struct StudySettings: Codable, Hashable, Sendable {
    public var passAbovePercent: Double = 80
    public var minQuestionsPerLesson: Int = 10
    public var studyMinutes: Double = 50
    public var shortBreakMinutes: Double = 10
    public var longBreakMinutes: Double = 25
    public var longBreakEvery: Int = 3
    public var mealMinutes: Double = 30
    public var mealsPerDay: Int = 2
    public var mealMinGapHours: Double = 3
    public var dayStartsAt: String = "04:00"
    public var breakIdleMinutes: Double = 20
    public var statsIdleMinutes: Double = 5
    public var secondsPerPage: Double = 40
    public var pinMinDigits: Int = 6
    public var reviewIntervalsDays: [Double] = [1, 3, 7]
    /// عدد الإجابات الصح ورا بعض عشان السؤال يطلع من «أخطائي».
    public var reviewCorrectToClear: Int = 3
    public var reviewTestSize: Int = 10
    public var lockoutAttempts: Int = 5
    public var lockoutMinutes: [Double] = [15, 60, 240, 1440]
    public var guardianSessionSeconds: Double = 120
    public var nightIdleMinutes: Double = 5
    /// بعد كم دقيقة بدون أي استجابة يطلع سؤال «لسه تذاكر؟» ويوقف حسبان المذاكرة.
    public var presenceIdleMinutes: Double = 10
    /// أقصى وقت ينحسب والشاشة مطفية أو الجهاز مقفل، بعده يوقف العداد.
    public var screenOffMaxMinutes: Double = 0
    /// قفل الصلاة: بعد الأذان بكذا دقيقة يقفل كل شي ويقول «روح صلّ».
    public var prayerLockEnabled: Bool = true
    public var prayerDelayMinutes: Double = 10
    public var prayerLockMinutes: Double = 20
    /// زر «صليت» يطلع بعد كذا دقيقة.
    public var prayerDoneAfterMinutes: Double = 7
    /// لو فاتت (بريك أو اختبار)، القفل يصير لو باقي ضمن كذا دقيقة من الأذان.
    public var prayerWindowMinutes: Double = 45

    public init() {}

    public init(from decoder: Decoder) throws {
        let d = StudySettings()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? def }
        passAbovePercent = try v(.passAbovePercent, d.passAbovePercent)
        minQuestionsPerLesson = try v(.minQuestionsPerLesson, d.minQuestionsPerLesson)
        studyMinutes = try v(.studyMinutes, d.studyMinutes)
        shortBreakMinutes = try v(.shortBreakMinutes, d.shortBreakMinutes)
        longBreakMinutes = try v(.longBreakMinutes, d.longBreakMinutes)
        longBreakEvery = try v(.longBreakEvery, d.longBreakEvery)
        mealMinutes = try v(.mealMinutes, d.mealMinutes)
        mealsPerDay = try v(.mealsPerDay, d.mealsPerDay)
        mealMinGapHours = try v(.mealMinGapHours, d.mealMinGapHours)
        dayStartsAt = try v(.dayStartsAt, d.dayStartsAt)
        breakIdleMinutes = try v(.breakIdleMinutes, d.breakIdleMinutes)
        statsIdleMinutes = try v(.statsIdleMinutes, d.statsIdleMinutes)
        secondsPerPage = try v(.secondsPerPage, d.secondsPerPage)
        pinMinDigits = try v(.pinMinDigits, d.pinMinDigits)
        reviewIntervalsDays = try v(.reviewIntervalsDays, d.reviewIntervalsDays)
        reviewCorrectToClear = try v(.reviewCorrectToClear, d.reviewCorrectToClear)
        reviewTestSize = try v(.reviewTestSize, d.reviewTestSize)
        lockoutAttempts = try v(.lockoutAttempts, d.lockoutAttempts)
        lockoutMinutes = try v(.lockoutMinutes, d.lockoutMinutes)
        guardianSessionSeconds = try v(.guardianSessionSeconds, d.guardianSessionSeconds)
        nightIdleMinutes = try v(.nightIdleMinutes, d.nightIdleMinutes)
        presenceIdleMinutes = try v(.presenceIdleMinutes, d.presenceIdleMinutes)
        screenOffMaxMinutes = try v(.screenOffMaxMinutes, d.screenOffMaxMinutes)
        prayerLockEnabled = try v(.prayerLockEnabled, d.prayerLockEnabled)
        prayerDelayMinutes = try v(.prayerDelayMinutes, d.prayerDelayMinutes)
        prayerLockMinutes = try v(.prayerLockMinutes, d.prayerLockMinutes)
        prayerDoneAfterMinutes = try v(.prayerDoneAfterMinutes, d.prayerDoneAfterMinutes)
        prayerWindowMinutes = try v(.prayerWindowMinutes, d.prayerWindowMinutes)
    }

    /// بداية اليوم بالثواني من منتصف الليل (٤ الفجر = ١٤٤٠٠).
    public var dayStartOffsetSeconds: TimeInterval {
        let p = dayStartsAt.split(separator: ":").compactMap { Double($0) }
        guard p.count >= 1 else { return 4 * 3600 }
        return p[0] * 3600 + (p.count > 1 ? p[1] * 60 : 0)
    }
}
