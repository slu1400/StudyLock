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

    private let maxVisibleSubjects = 4

    var body: some View {
        HStack(spacing: 16) {
            // يمين: الشعار
            HStack(spacing: 12) {
                MojLogo(size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text("موج").mojDisplay(24, .bold)
                    Text("فترة الاختبارات، باقي \(AR.daysWord(model.daysLeft))").mojText(13, .regular, Moj.muted)
                }
                .fixedSize()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            tabs.layoutPriority(1)
            // يسار: العداد والأكل والقفل والحالة
            HStack(spacing: 8) {
                BreakCapsule()
                MealButton()
                Button { model.showGuardian = true; model.onWindowModeChange?() } label: {
                    Image(systemName: "lock").font(.system(size: 17, weight: .regular)).foregroundStyle(Moj.muted)
                        .frame(width: 44, height: 44)
                        .mojCard(radius: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("لوحة الشخص الثاني")
                StatusCluster()
            }
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 16)
        .fixedSize(horizontal: false, vertical: true)
        .reveal()
    }

    private var tabs: some View {
        let subjects = model.selectedSubjects
        let visible = Array(subjects.prefix(subjects.count > maxVisibleSubjects + 1 ? maxVisibleSubjects : subjects.count))
        let extra = Array(subjects.dropFirst(visible.count))
        let extraSelected = extra.first { model.tab == .subject($0.id) }
        return HStack(spacing: 2) {
            ForEach(visible) { s in tabButton(s.name, .subject(s.id)) }
            if !extra.isEmpty {
                Button { showMore.toggle() } label: {
                    tabLabel((extraSelected?.name ?? "المزيد") + " ▾", selected: extraSelected != nil)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showMore, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(extra) { s in
                            Button {
                                showMore = false
                                model.select(tab: .subject(s.id))
                            } label: {
                                Text(s.name + (s.hasTests ? "" : "، بدون اختبارات")).mojText(14)
                                    .padding(.horizontal, 14).padding(.vertical, 11)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                    .frame(width: 220)
                    .environment(\.layoutDirection, .rightToLeft)
                }
            }
            tabButton("تقدمي", .progress)
            tabButton("أخطائي", .mistakes)
        }
        .padding(5)
        .mojCard(radius: 999)
        .fixedSize()
    }

    private func tabLabel(_ title: String, selected: Bool) -> some View {
        Text(title)
            .font(MojFont.text(14, selected ? .medium : .regular))
            .foregroundStyle(selected ? Moj.onPrimary : Moj.muted)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minWidth: 88, minHeight: 40)
            .background {
                if selected { Capsule().fill(Moj.primary).matchedGeometryEffect(id: "tab", in: tabNS) }
            }
            .contentShape(Capsule())
    }

    private func tabButton(_ title: String, _ tab: AppModel.Tab) -> some View {
        let selected = model.tab == tab
        return Button { model.select(tab: tab) } label: { tabLabel(title, selected: selected) }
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
        let fraction = idle ? 0 : max(0, min(1, 1 - remaining / max(1, total)))
        let (title, value): (String, String) = {
            if testing { return ("البريك", "بعد التسليم") }
            if idle { return ("العداد متوقف", "ما فيه نشاط") }
            return (model.core?.nextBreakIsLong == true ? "البريك الطويل بعد" : "البريك بعد", AR.clock(remaining))
        }()
        VStack(alignment: .leading, spacing: 0) {
            Text(title).mojText(13, .regular, Moj.muted).lineLimit(1)
            Text(value).font(MojFont.display(18, .bold)).monospacedDigit().foregroundStyle(Moj.ink).lineLimit(1)
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .frame(minWidth: 104, alignment: .leading)
        .background(alignment: .leading) {
            GeometryReader { g in
                Rectangle().fill(Moj.tide)
                    .frame(width: g.size.width * fraction)
                    .animation(.linear(duration: 1), value: fraction)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .clipShape(Capsule())
        .mojCard(radius: 999)
        .fixedSize()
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
                Text("وقت الأكل").font(MojFont.text(14))
                HStack(spacing: 4) {
                    ForEach(0..<model.settings.mealsPerDay, id: \.self) { i in
                        Circle().fill(i < remaining ? Moj.amber : Color.clear)
                            .overlay(Circle().strokeBorder(Moj.amber, lineWidth: 1.5))
                            .frame(width: 7, height: 7)
                    }
                    if let note { Text(note).font(MojFont.text(13)) }
                }
            }
            .foregroundStyle(Moj.sandText)
            .padding(.horizontal, 16).frame(height: 44)
            .background(Capsule().fill(Moj.sand))
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.6)
            .fixedSize()
        }
        .buttonStyle(.plain)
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
