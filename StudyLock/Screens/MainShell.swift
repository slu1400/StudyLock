import SwiftUI

/// الهيكل الرئيسي: الشريط العلوي، وتحته المحتوى.
struct MainShell: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            Group {
                switch model.tab {
                case .subject(let id):
                    if let s = model.catalog?.subject(id: id) { SubjectView(subject: s).id(id) }
                case .progress: ProgressScreen()
                case .mistakes: MistakesView()
                }
            }
            .frame(maxWidth: 1440, maxHeight: .infinity)
            .padding(.horizontal, 26)
            .padding(.bottom, 20)
        }
    }
}

struct TopBar: View {
    @Environment(AppModel.self) private var model
    @Namespace private var tabNS
    @State private var showMore = false

    private let maxVisibleSubjects = 5

    var body: some View {
        HStack(spacing: 16) {
            // يمين: الشعار
            HStack(spacing: 12) {
                MojLogo(size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text("موج").mojDisplay(24, .bold)
                    Text("فترة الاختبارات، باقي \(AR.daysWord(model.daysLeft))").mojText(13, .regular, Moj.muted)
                }
            }
            Spacer(minLength: 8)
            tabs
            Spacer(minLength: 8)
            // يسار: البريك والأكل والقفل والحالة
            HStack(spacing: 8) {
                BreakCapsule()
                MealButton()
                Button { model.showGuardian = true; model.onWindowModeChange?() } label: {
                    Image(systemName: "lock.fill").font(.system(size: 15, weight: .semibold))
                }
                .buttonStyle(.moj(.outline, height: 44))
                .accessibilityLabel("لوحة الشخص الثاني")
                StatusCluster()
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 16)
        .reveal()
    }

    private var tabs: some View {
        let subjects = model.selectedSubjects
        let visible = Array(subjects.prefix(maxVisibleSubjects))
        let extra = Array(subjects.dropFirst(maxVisibleSubjects))
        return HStack(spacing: 2) {
            ForEach(visible) { s in tabButton(s.name, .subject(s.id)) }
            if !extra.isEmpty {
                Menu {
                    ForEach(extra) { s in Button(s.name) { model.select(tab: .subject(s.id)) } }
                } label: {
                    Text("المزيد").font(MojFont.text(15, .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
            }
            tabButton("تقدمي", .progress)
            tabButton("أخطائي", .mistakes, badge: model.state.mistakes.count)
        }
        .padding(5)
        .mojCard(radius: 999)
    }

    private func tabButton(_ title: String, _ tab: AppModel.Tab, badge: Int = 0) -> some View {
        let selected = model.tab == tab
        return Button { model.select(tab: tab) } label: {
            HStack(spacing: 6) {
                Text(title)
                if badge > 0 {
                    Text(AR.n(badge)).font(MojFont.text(13, .semibold))
                        .foregroundStyle(Moj.mistakeText)
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .background(Capsule().fill(Moj.mistakeBg))
                }
            }
            .font(MojFont.text(15, .medium))
            .foregroundStyle(selected ? Moj.onPrimary : Moj.inkSecondary)
            .padding(.horizontal, 16)
            .frame(minWidth: 88, minHeight: 40)
            .background {
                if selected { Capsule().fill(Moj.primary).matchedGeometryEffect(id: "tab", in: tabNS) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// «البريك بعد ٢٤:١٠» مع المد.
struct BreakCapsule: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let core = model.core
        let remaining = core?.breakRemaining ?? 0
        let total = core?.breakThreshold ?? 3000
        let idle = core?.isIdleForBreak ?? false
        let testing = model.state.phase == .testing && (model.state.breakDue || remaining <= 0)
        let fraction = 1 - remaining / max(1, total)
        let (title, value): (String, String) = {
            if testing { return ("البريك", "بعد التسليم") }
            if idle { return ("العداد متوقف", "ما فيه نشاط") }
            return (model.core?.nextBreakIsLong == true ? "البريك الطويل بعد" : "البريك بعد", AR.clock(remaining))
        }()
        ZStack(alignment: .leading) {
            GeometryReader { g in
                Rectangle().fill(Moj.mint)
                    .frame(width: g.size.width * fraction)
                    .animation(.linear(duration: 1), value: fraction)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).mojText(13, .regular, Moj.muted)
                Text(value).font(MojFont.display(17, .semibold)).monospacedDigit().foregroundStyle(Moj.ink)
            }
            .padding(.horizontal, 16).padding(.vertical, 5)
        }
        .frame(minWidth: 118, minHeight: 44)
        .fixedSize(horizontal: true, vertical: false)
        .clipShape(Capsule())
        .mojCard(radius: 999)
        .accessibilityElement(children: .combine)
    }
}

/// زر «وقت الأكل» مع نقاط المرات الباقية.
struct MealButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let a = model.mealAvailability
        let remaining = max(0, model.settings.mealsPerDay - model.state.mealsToday.count)
        let (enabled, note): (Bool, String?) = {
            switch a {
            case .available: return (true, nil)
            case .waitUntil(let d): return (false, "بعد " + AR.clock(d.timeIntervalSince(model.now)).replacingOccurrences(of: ":٠٠", with: ""))
            case .noneLeftToday: return (false, "بكرة")
            case .notNow: return (false, nil)
            }
        }()
        Button { model.mealConfirm = true } label: {
            HStack(spacing: 8) {
                Text("وقت الأكل")
                if let note { Text(note).font(MojFont.text(13)) }
                HStack(spacing: 4) {
                    ForEach(0..<model.settings.mealsPerDay, id: \.self) { i in
                        Circle().fill(i < remaining ? Moj.amber : Color.clear)
                            .overlay(Circle().strokeBorder(Moj.amber, lineWidth: 1.2))
                            .frame(width: 7, height: 7)
                    }
                }
            }
        }
        .buttonStyle(.moj(.sand, size: 14, height: 44))
        .disabled(!enabled)
        .accessibilityLabel("وقت الأكل، باقي \(AR.n(remaining))")
    }
}

struct MealConfirmView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let remaining = max(0, model.settings.mealsPerDay - model.state.mealsToday.count)
        VStack(spacing: 18) {
            Text("وقت الأكل").mojDisplay(32, .bold)
            Text(remaining == 1 ? "باقي لك مرة وحدة اليوم. تبدأ \(AR.minutesWord(Int(model.settings.mealMinutes)))؟"
                                : "باقي لك \(remaining == 2 ? "مرتين" : AR.n(remaining) + " مرات") اليوم. تبدأ \(AR.minutesWord(Int(model.settings.mealMinutes)))؟")
                .mojText(17, .regular, Moj.inkSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("ابدأ") { model.startMeal() }.buttonStyle(.moj(.primary, expand: true)).keyboardShortcut(.defaultAction)
                Button("لا") { model.mealConfirm = false }.buttonStyle(.moj(.outline, expand: true)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(32)
        .frame(width: 420)
        .mojCard()
    }
}
