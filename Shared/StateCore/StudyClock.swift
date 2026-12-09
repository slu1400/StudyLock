import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// نموذج الوقت الهجين: ساعة الجهاز للتواريخ، والساعة المستمرة (تشمل السكون) للعدادات.
public protocol StudyClock: AnyObject {
    /// ساعة الجهاز الحقيقية.
    var wallNow: Date { get }
    /// ثواني متزايدة دايماً، تشمل وقت السكون، وتبدأ من تشغيل الجهاز.
    var continuousSeconds: TimeInterval { get }
}

public final class SystemClock: StudyClock {
    public init() {}
    public var wallNow: Date { Date() }
    public var continuousSeconds: TimeInterval {
        #if canImport(Darwin)
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        let t = mach_continuous_time()
        return TimeInterval(t) * TimeInterval(info.numer) / TimeInterval(info.denom) / 1_000_000_000
        #else
        var ts = timespec()
        clock_gettime(CLOCK_BOOTTIME, &ts)
        return TimeInterval(ts.tv_sec) + TimeInterval(ts.tv_nsec) / 1_000_000_000
        #endif
    }
}

/// ساعة مزيفة لنسخة التطوير: تقدّم الوقت دقائق أو أيام، وتقدر تمشي أسرع.
public final class FakeClock: StudyClock {
    private let base: StudyClock
    private var lastReal: TimeInterval
    /// الثواني الزايدة على الوقت الحقيقي.
    public private(set) var extra: TimeInterval = 0
    public var speed: Double = 1 { willSet { sync() } }

    public init(base: StudyClock = SystemClock()) {
        self.base = base
        self.lastReal = base.continuousSeconds
    }

    private func sync() {
        let r = base.continuousSeconds
        extra += (r - lastReal) * (speed - 1)
        lastReal = r
    }

    public var continuousSeconds: TimeInterval { sync(); return base.continuousSeconds + extra }
    public var wallNow: Date { sync(); return base.wallNow.addingTimeInterval(extra) }

    /// يقدّم الساعتين مع بعض (مثل لو مر الوقت فعلاً والجهاز شغال).
    public func advance(_ seconds: TimeInterval) { sync(); extra += seconds }
}

/// ساعة يدوية بالكامل، للاختبارات.
public final class ManualClock: StudyClock {
    public var wallNow: Date
    public var continuousSeconds: TimeInterval
    public init(start: Date = Date(timeIntervalSince1970: 1_800_000_000), continuous: TimeInterval = 1000) {
        wallNow = start; continuousSeconds = continuous
    }
    /// يمشي الوقت والجهاز شغال.
    public func advance(_ s: TimeInterval) { wallNow += s; continuousSeconds += s }
    /// الجهاز مطفي: ساعة الجهاز تمشي، والساعة المستمرة تبدأ من جديد.
    public func powerOff(for s: TimeInterval) { wallNow += s; continuousSeconds = 5 }
}

public enum DayMath {
    /// مفتاح اليوم الدراسي (يبدأ ٤ الفجر) بالمنطقة الزمنية المحفوظة.
    public static func dayKey(_ date: Date, timeZone: TimeZone, dayStart: TimeInterval) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let shifted = date.addingTimeInterval(-dayStart)
        let c = cal.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// بداية اليوم الدراسي التالي (لين الساعة ٤ الفجر).
    public static func nextDayStart(after date: Date, timeZone: TimeZone, dayStart: TimeInterval) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let shifted = date.addingTimeInterval(-dayStart)
        let startOfShifted = cal.startOfDay(for: shifted)
        let next = cal.date(byAdding: .day, value: 1, to: startOfShifted) ?? shifted.addingTimeInterval(86400)
        return next.addingTimeInterval(dayStart)
    }

    public static func hour(_ date: Date, timeZone: TimeZone) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.component(.hour, from: date)
    }
}
