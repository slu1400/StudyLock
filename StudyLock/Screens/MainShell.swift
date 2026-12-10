import SwiftUI
import UniformTypeIdentifiers

/// الهيكل الرئيسي (DESIGN-SPEC ١٤): شريط جانبي يمين للمواد، شريط أدوات فوق المحتوى، والمحتوى.
struct MainShell: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let focusing = model.reading && isSubject
            let compact = w < 900
            let narrow = w < 700
            HStack(spacing: 0) {
                if !focusing {
                    AppSidebar(compact: compact)
                        .frame(width: compact ? 72 : 220)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    Rectangle().fill(Moj.line).frame(width: 1)
                }
                VStack(spacing: 0) {
                    if focusing {
                        FocusExitBar().padding(.top, 10).padding(.bottom, 6)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    } else {
                        Toolbar(narrow: narrow)
                    }
                    if model.state.studyPaused == true && model.state.phase.isLocked {
                        StudyPausedBanner().padding(.horizontal, 24).padding(.bottom, 10)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Group {
                        switch model.tab {
                        case .today:
                            TodayView().padding(.horizontal, 24).padding(.bottom, 24)
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        case .favorites:
                            FavoritesView().padding(.horizontal, 24).padding(.bottom, 24)
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        case .subject(let id):
                            if let s = model.catalog?.subject(id: id) {
                                SubjectView(subject: s, narrow: narrow || focusing)
                                    .id(id)
                                    .transition(.opacity.combined(with: .offset(y: 10)))
                            }
                        case .progress:
                            ProgressScreen().padding(.horizontal, 24).padding(.bottom, 24)
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        case .mistakes:
                            MistakesView().padding(.horizontal, 24).padding(.bottom, 24)
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity)
            }
            .animation(Motion.out(0.5), value: compact)
            .animation(Motion.out(0.5), value: focusing)
            .animation(Motion.out(0.4), value: model.state.studyPaused)
        }
        .environment(\.mojTint, currentTint)
        .onChange(of: model.tab) { _, _ in if model.reading { model.focus = false } }
    }

    private var isSubject: Bool { if case .subject = model.tab { return true }; return false }

    private var currentTint: MojTint {
        if case .subject(let id) = model.tab { return SubjectStyle.tint(id) }
        return .brand
    }
}

// MARK: - الشريط الجانبي

private let inkTint = MojTint(solid: 0x0B2E33, soft: (0xE3ECEB, 0x1C3A3D), text: (0x0B2E33, 0xE6F2F0))

struct AppSidebar: View {
    @Environment(AppModel.self) private var model
    var compact: Bool
    @Namespace private var ns

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // الشعار
            HStack(spacing: 10) {
                MojLogo(size: 32)
                if !compact {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("موج").mojDisplay(20, .bold)
                        Text("باقي \(AR.daysWord(model.daysLeft))").mojText(13, .regular, Moj.muted).lineLimit(1)
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .padding(.horizontal, compact ? 0 : 6)
            .padding(.top, 18).padding(.bottom, 18)
            .help("باقي \(AR.daysWord(model.daysLeft))")

            navRow(icon: "sun.max", title: "اليوم", tab: .today, badge: nil)
                .padding(.bottom, 8)
            if !compact {
                Text("المواد").mojText(13, .medium, Moj.muted).padding(.horizontal, 10).padding(.bottom, 2)
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(model.selectedSubjects.enumerated()), id: \.element.id) { i, s in
                        subjectRow(s).reveal(Motion.stagger(i, base: 0.05))
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxHeight: CGFloat(model.selectedSubjects.count) * 56 + 4)

            Rectangle().fill(Moj.line).frame(height: 1).padding(.vertical, 10).padding(.horizontal, 8)

            navRow(icon: "chart.bar.xaxis", title: "تقدمي", tab: .progress, badge: nil)
            navRow(icon: "arrow.triangle.2.circlepath", title: "أخطائي", tab: .mistakes,
                   badge: model.state.mistakes.isEmpty ? nil : (model.state.mistakes.count, model.dueCount > 0))
            navRow(icon: "star", title: "المفضلة", tab: .favorites, badge: nil)

            Spacer(minLength: 12)

            StatusCluster(vertical: compact)
                .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            let gear = compact ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
            gear {
                IconButton(icon: "gearshape", label: "الإعدادات", on: model.settingsOpen, size: 36) {
                    withAnimation(Motion.out(0.4)) { model.settingsOpen = true }
                    model.markTransition()
                }
                IconButton(icon: "lock", label: "لوحة الشخص الثاني", size: 36) {
                    model.showGuardian = true; model.onWindowModeChange?()
                }
                if !compact { Spacer() }
            }
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, compact ? 8 : 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Moj.surface.opacity(0.7))
    }

    private func isOn(_ tab: AppModel.Tab) -> Bool { model.tab == tab }

    private func rowBackground(_ on: Bool, tint: MojTint) -> some View {
        ZStack {
            if on {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.soft)
                    .matchedGeometryEffect(id: "sel", in: ns)
            }
        }
    }

    private func subjectRow(_ s: Subject) -> some View {
        let on = isOn(.subject(s.id))
        let t = SubjectStyle.tint(s.id)
        let f = model.subjectFraction(s)
        return Button { model.select(tab: .subject(s.id)) } label: {
            HStack(spacing: 10) {
                SubjectIcon(subjectId: s.id, size: compact ? 36 : 32, filled: on)
                if !compact {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(s.name).font(MojFont.text(15, on ? .semibold : .regular))
                            .foregroundStyle(on ? t.text : Moj.ink).lineLimit(1)
                        if !s.hasTests { Text("بدون اختبارات").mojText(13, .regular, Moj.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 4)
                    ProgressRing(fraction: f, tint: t)
                }
            }
            .padding(.horizontal, compact ? 0 : 8).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .background(rowBackground(on, tint: t))
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowStyle())
        .help(s.name)
        .accessibilityLabel("\(s.name)، \(AR.percent(f * 100))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func navRow(icon: String, title: String, tab: AppModel.Tab, badge: (Int, Bool)?) -> some View {
        let on = isOn(tab)
        return Button { model.select(tab: tab) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Moj.onPrimary : Moj.inkSecondary)
                    .frame(width: compact ? 36 : 32, height: compact ? 36 : 32)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? Moj.primary : Moj.surfaceSoft))
                    .overlay(alignment: .topTrailing) {
                        if compact, let badge, badge.1 {
                            Circle().fill(Moj.error.solid).frame(width: 9, height: 9).offset(x: 2, y: -2)
                        }
                    }
                if !compact {
                    Text(title).font(MojFont.text(15, on ? .semibold : .regular)).foregroundStyle(Moj.ink)
                    Spacer(minLength: 4)
                    if let badge {
                        Text(AR.n(badge.0)).font(MojFont.text(13, .medium))
                            .foregroundStyle(badge.1 ? Color.white : Moj.error.text)
                            .padding(.horizontal, 8).frame(minWidth: 24, minHeight: 22)
                            .background(Capsule().fill(badge.1 ? Moj.error.solid : Moj.error.soft))
                            .contentTransition(.numericText())
                    }
                }
            }
            .padding(.horizontal, compact ? 0 : 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .background(rowBackground(on, tint: inkTint))
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowStyle())
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// صف الشريط الجانبي: تظليل خفيف عند المرور وضغط بنابض.
struct SidebarRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { RowBody(configuration: configuration) }
    private struct RowBody: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hover ? Moj.surfaceSoft : Color.clear))
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.spring, value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hover)
                .onHover { hover = $0 }
        }
    }
}

/// إعداد المظهر (فاتح / داكن / حسب النظام) وتجربة الخطوط.
struct AppearanceSettings: View {
    @State private var prefs = MojPrefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("المظهر", systemImage: "circle.lefthalf.filled").mojText(13, .medium, Moj.muted)
            Segmented(options: [(MojPrefs.Appearance.light, "فاتح"), (.dark, "داكن"), (.system, "حسب النظام")],
                      selection: Binding(get: { prefs.appearance }, set: { prefs.setAppearance($0) }))
            Label("خط العناوين", systemImage: "textformat").mojText(13, .medium, Moj.muted).padding(.top, 6)
            Segmented(options: [(MojPrefs.FontSet.a, "مستدير"), (.b, "مستدير أكثر"), (.c, "بسيط")],
                      selection: Binding(get: { prefs.fontSet }, set: { prefs.setFontSet($0) }))
            Text("السرعة والتسارع ١٢٣").font(MojFont.display(22, .semibold)).foregroundStyle(Moj.ink)
                .padding(.top, 2)
            Label("حجم الخط", systemImage: "textformat.size").mojText(13, .medium, Moj.muted).padding(.top, 6)
            Segmented(options: [(MojPrefs.TextSize.normal, "عادي"), (.large, "كبير"), (.larger, "أكبر")],
                      selection: Binding(get: { prefs.textSize }, set: { prefs.setTextSize($0) }))
            Label("الأصوات الهادئة", systemImage: "speaker.wave.1").mojText(13, .medium, Moj.muted).padding(.top, 6)
            Segmented(options: [(true, "شغالة"), (false, "مكتومة")],
                      selection: Binding(get: { prefs.soundsOn }, set: { prefs.setSoundsOn($0) }))
            Text("نهاية الجلسة، وقبل نهاية البريك بدقيقة، والرجوع للمذاكرة، والهدف اليومي").mojText(13, .regular, Moj.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - شريط الأدوات

struct Toolbar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    var narrow = false
    @State private var showLessons = false

    var body: some View {
        HStack(spacing: 12) {
            title.frame(maxWidth: .infinity, alignment: .leading)
            if isSubject {
                Segmented(options: [(AppModel.StudyMode.pdf, "المنهج"), (.web, "الشروحات")],
                          selection: Binding(get: { model.mode }, set: { model.mode = $0 }), useTint: true)
                    .fixedSize()
                    .id(tint.solidHex)
            }
            HStack(spacing: 8) {
                IconButton(icon: "magnifyingglass", label: "بحث في الدروس والأسئلة", on: model.searchOpen) {
                    withAnimation(Motion.out(0.4)) { model.searchOpen.toggle() }
                    model.markTransition()
                }
                .keyboardShortcut("f", modifiers: .command)
                if !narrow { TodayPlanChip() }
                ToolsMenuButton()
                if model.state.phase == .studying && model.state.studyPaused != true {
                    IconButton(icon: "pause.circle", label: "وقفت مذاكرة") { model.stopStudying() }
                }
                MealButton()
                BreakBankButton()
                if model.state.phase == .studying && model.core?.canPostponeBreak == true {
                    Button { model.postponeBreak() } label: {
                        Label("أجّل", systemImage: "clock.arrow.circlepath").font(MojFont.text(13.5, .medium))
                            .foregroundStyle(Moj.tealText)
                            .padding(.horizontal, 12).frame(height: 40)
                            .background(Capsule().fill(Moj.mint)).contentShape(Capsule())
                    }
                    .buttonStyle(PressScale(scale: 0.96))
                    .help("أجّل البريك ودقايقه تنضاف لرصيدك")
                    .transition(.scale.combined(with: .opacity))
                }
                BreakCapsule()
            }
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 24)
        .frame(height: 72)
    }

    private var isSubject: Bool { if case .subject = model.tab { return true }; return false }

    @ViewBuilder private var title: some View {
        switch model.tab {
        case .subject(let id):
            if let s = model.catalog?.subject(id: id) {
                let ref = model.currentLessonKey(subject: s).flatMap { model.catalog?.lesson(key: $0) }
                Button { if narrow { showLessons.toggle() } } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(s.name).foregroundStyle(tint.text)
                            if let ref { Text("/").foregroundStyle(Moj.faint); Text(ref.unit.title).foregroundStyle(Moj.muted) }
                            if narrow { Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Moj.muted) }
                        }
                        .font(MojFont.text(13))
                        .lineLimit(1)
                        Text(ref?.lesson.title ?? s.name).font(MojFont.display(21, .semibold)).foregroundStyle(Moj.ink)
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .contentTransition(.opacity)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(narrow)
                .popover(isPresented: $showLessons, arrowEdge: .bottom) {
                    LessonSidebar(subject: s, currentKey: model.currentLessonKey(subject: s))
                        .frame(width: 300, height: 520)
                        .environment(\.layoutDirection, .rightToLeft)
                        .environment(\.mojTint, SubjectStyle.tint(s.id))
                }
                .id("title-" + (ref?.key ?? id))
                .transition(.opacity.combined(with: .offset(y: 6)))
            }
        case .today:
            Text("اليوم").font(MojFont.display(24, .semibold))
        case .favorites:
            Text("المفضلة").font(MojFont.display(24, .semibold))
        case .progress:
            Text("تقدمي").font(MojFont.display(24, .semibold))
        case .mistakes:
            Text("أخطائي").font(MojFont.display(24, .semibold))
        }
    }
}

/// «البريك بعد ٢٤:١٠» مع المد (يمتلئ من اليمين في RTL).
struct BreakCapsule: View {
    @Environment(AppModel.self) private var model
    @State private var beat = false

    var body: some View {
        let core = model.core
        let remaining = core?.breakRemaining ?? 0
        let total = core?.breakThreshold ?? 3000
        let idle = core?.isIdleForBreak ?? false
        let testing = model.state.phase == .testing && (model.state.breakDue || remaining <= 0)
        let fraction = idle ? 0 : max(0, min(1, 1 - remaining / max(1, total)))
        let lastMinute = !idle && !testing && remaining > 0 && remaining <= 60
        let (title, value): (String, String) = {
            if testing { return ("البريك", "بعد التسليم") }
            if model.state.studyPaused == true { return ("العداد متوقف", "وقفت مذاكرة") }
            if idle { return ("العداد متوقف", "ما فيه نشاط") }
            return (model.core?.nextBreakIsLong == true ? "البريك الطويل بعد" : "البريك بعد", AR.clock(remaining))
        }()
        HStack(spacing: 10) {
            Image(systemName: "cup.and.saucer").font(.system(size: 15, weight: .regular)).foregroundStyle(Moj.tealText)
            VStack(alignment: .leading, spacing: -2) {
                Text(title).mojText(13, .regular, Moj.muted).lineLimit(1)
                Text(value).font(MojFont.display(20, .semibold)).monospacedDigit().foregroundStyle(Moj.ink).lineLimit(1)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.3), value: value)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(minWidth: 132, minHeight: 48, alignment: .leading)
        .background {
            GeometryReader { g in
                Rectangle().fill(Moj.tide)
                    .frame(width: g.size.width * fraction)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.linear(duration: 1), value: fraction)
            }
        }
        .clipShape(Capsule())
        .mojCard(radius: 999)
        .scaleEffect(lastMinute ? (beat ? 1.06 : 1.03) : 1)
        .animation(Motion.out(0.6), value: lastMinute)
        .animation(.easeInOut(duration: 0.5), value: beat)
        .onChange(of: model.tickCount) { _, n in
            if lastMinute && n % 5 == 0 { beat = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { beat = false } }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// زر «وقت الأكل» مع نقاط المرات الباقية.
struct MealButton: View {
    @Environment(AppModel.self) private var model
    @State private var hover = false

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
                Image(systemName: "fork.knife").font(.system(size: 15, weight: .regular))
                Text("الأكل").font(MojFont.text(14, .medium))
                HStack(spacing: 4) {
                    ForEach(0..<model.settings.mealsPerDay, id: \.self) { i in
                        Circle().fill(i < remaining ? Moj.warning.solid : Color.clear)
                            .overlay(Circle().strokeBorder(Moj.warning.solid, lineWidth: 1.5))
                            .frame(width: 7, height: 7)
                    }
                    if let note { Text(note).font(MojFont.text(13)) }
                }
            }
            .foregroundStyle(Moj.warning.text)
            .padding(.horizontal, 14).frame(height: 44)
            .background(Capsule().fill(Moj.warning.soft))
            .overlay(Capsule().strokeBorder(Moj.warning.solid.opacity(hover && enabled ? 0.5 : 0), lineWidth: 1))
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.6)
            .fixedSize()
        }
        .buttonStyle(PressScale(scale: 0.96))
        .disabled(!enabled)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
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

// MARK: - الأدوات تحت زر واحد

/// زر «الأدوات»: الحاسبة والملاحظات والقوانين والموسيقى ووضع التركيز، بدل خمس أزرار في الشريط.
struct ToolsMenuButton: View {
    @Environment(AppModel.self) private var model
    @State private var open = false

    var body: some View {
        let anyOpen = model.floats.values.contains { $0.open }
        IconButton(icon: "square.grid.2x2", label: "الأدوات", on: open || anyOpen) { open.toggle() }
            .popover(isPresented: $open, arrowEdge: .bottom) {
                ToolsGrid { open = false }
                    .environment(\.layoutDirection, .rightToLeft)
            }
    }
}

struct ToolsGrid: View {
    @Environment(AppModel.self) private var model
    var dismiss: () -> Void

    private var subjectId: String? { if case .subject(let id) = model.tab { return id }; return nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("الأدوات").mojText(13, .medium, Moj.muted)
            LazyVGrid(columns: [GridItem(.fixed(118), spacing: 8), GridItem(.fixed(118), spacing: 8)], spacing: 8) {
                tile(.calculator)
                tile(.notes)
                tile(.formulas)
                tile(.music)
                if subjectId != nil {
                    toolTile(icon: "arrow.up.left.and.arrow.down.right", title: "وضع التركيز", on: model.reading) {
                        model.focus = true; dismiss()
                    }
                }
                if model.state.phase == .studying {
                    toolTile(icon: "pause.circle", title: model.state.studyPaused == true ? "رجعت أذاكر" : "وقفت مذاكرة",
                             on: model.state.studyPaused == true) {
                        if model.state.studyPaused == true { model.resumeStudying() } else { model.stopStudying() }
                        dismiss()
                    }
                }
            }
            Text("الأدوات تتحرك بالسحب من عنوانها، وتصغر لأيقونة، وتبقى فوق كل شي").mojText(12.5, .regular, Moj.faint)
                .frame(width: 244, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
    }

    private func tile(_ t: FloatTool) -> some View {
        toolTile(icon: t.icon, title: t.title, on: model.floats[t]?.open ?? false) {
            model.toggleTool(t)
            dismiss()
        }
    }

    private func toolTile(icon: String, title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 18, weight: .regular))
                    .foregroundStyle(on ? Moj.onPrimary : Moj.tealText)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(on ? Moj.primary : Moj.mint))
                Text(title).mojText(13.5, on ? .medium : .regular).lineLimit(1)
            }
            .frame(width: 118, height: 92)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressScale(scale: 0.96))
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// وضع التركيز: شريط صغير فوق الملف أو الموقع، فيه البريك وزر الخروج.
struct FocusExitBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "scope").font(.system(size: 14)).foregroundStyle(Moj.tealText)
            Text("وضع التركيز").mojText(14, .medium)
            ToolsMenuButton()
            BreakCapsule()
            Button { model.focus = false } label: {
                Label("اطلع من التركيز", systemImage: "arrow.down.right.and.arrow.up.left")
            }
            .buttonStyle(.moj(.primary, size: 14, height: 40))
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
        .mojCard(radius: 999)
        .fixedSize()
        .frame(maxWidth: .infinity)
    }
}

// MARK: - الإعدادات

/// كل اللي يتعدل بدون ما يكسر القفل، في مكان واحد.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var section = 0
    @State private var draft = StudyPrefs()
    @State private var reviewOn = false
    @State private var reviewDate = Date()
    @State private var saved = false
    @State private var failed = false
    @State private var music = MusicPlayer.shared
    @State private var update: UpdateStatus?

    private var guardian: Bool { model.guardianToken.map { model.core?.isSessionValid($0) == true } ?? false }
    private var limits: StudyPrefs.Limits { StudyPrefs.guardianLimits }
    /// الطالب: الموسيقى والمظهر والتحديث. إعدادات المذاكرة تنفتح من لوحة الشخص الثاني بس.
    private let sections = ["البريك", "الموسيقى", "المظهر", "التحديثات"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(model.settingsGuardian ? "إعدادات المذاكرة" : "الإعدادات").mojDisplay(26, .bold)
                if model.settingsGuardian {
                    Label("الشخص الثاني", systemImage: "lock.open").mojText(13, .medium, Moj.sandText)
                        .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(Moj.sand))
                }
                Spacer()
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Moj.muted)
                        .frame(width: 36, height: 36).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("إغلاق")
            }
            if !model.settingsGuardian {
                Segmented(options: sections.indices.map { ($0, sections[$0]) },
                          selection: Binding(get: { section }, set: { section = $0 }))
                    .fixedSize()
            }
            ScrollView {
                Group {
                    if model.settingsGuardian {
                        if guardian { studySection(guardian: true) } else {
                            Text("انتهت جلسة الشخص الثاني. افتح لوحته من جديد عشان تعدّل.").mojText(15, .regular, Moj.muted)
                        }
                    } else {
                        switch section {
                        case 0: studySection(guardian: false)
                        case 1: musicSection
                        case 2: AppearanceSettings()
                        default: updatesSection
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.never)
        }
        .padding(24)
        .frame(width: 560, height: 620)
        .mojCard()
        .onAppear(perform: load)
    }

    // MARK: المذاكرة

    private func studySection(guardian: Bool) -> some View {
        let s = model.settings
        let st = draft.studyMinutes ?? s.studyMinutes
        let within = StudyPrefs.withinStudentRatio(study: st, shortBreak: draft.shortBreakMinutes ?? s.shortBreakMinutes,
                                                   longBreak: draft.longBreakMinutes ?? s.longBreakMinutes,
                                                   longEvery: draft.longBreakEvery ?? s.longBreakEvery)
        return VStack(alignment: .leading, spacing: 18) {
            group("البريك", icon: "cup.and.saucer") {
                let current = draft.mode
                HStack(spacing: 8) {
                    modeTile(.normal, "عادي", "\(AR.n(Int(model.core?.catalogSettings.studyMinutes ?? 50))) د ثم بريك", on: current == .normal)
                    modeTile(.deep, "تركيز عميق", "٣ ساعات ثم نص ساعة", on: current == .deep)
                    modeTile(.quick, "سريع", "٢٥ د ثم ٥ د", on: current == .quick)
                }
                if current == nil { Text("مخصص").mojText(13, .medium, Moj.muted) }
                stepper("مدة المذاكرة قبل البريك", value: draft.studyMinutes ?? s.studyMinutes, range: limits.study, step: 5) { draft.studyMinutes = $0 }
                stepper("البريك القصير", value: draft.shortBreakMinutes ?? s.shortBreakMinutes, range: limits.shortBreak, step: 1) { draft.shortBreakMinutes = $0 }
                stepper("البريك الطويل", value: draft.longBreakMinutes ?? s.longBreakMinutes, range: limits.longBreak, step: 5) { draft.longBreakMinutes = $0 }
                HStack {
                    Text("البريك الطويل كل").mojText(14.5)
                    Spacer()
                    Stepper(value: Binding(get: { draft.longBreakEvery ?? s.longBreakEvery },
                                           set: { draft.longBreakEvery = min(limits.longEvery.upperBound, max(limits.longEvery.lowerBound, $0)) }),
                            in: limits.longEvery) {
                        let every = draft.longBreakEvery ?? s.longBreakEvery
                        Text(every == 1 ? "كل بريك" : every == 2 ? "بريكين" : "\(AR.n(every)) بريكات").mojText(14.5, .medium).monospacedDigit()
                    }
                    .fixedSize()
                }
                if !guardian {
                    Label(within ? "الحد: ٥ دقايق بريك لكل ٢٥ دقيقة مذاكرة" : "فوق الحد: ٥ دقايق بريك لكل ٢٥ دقيقة مذاكرة",
                          systemImage: within ? "checkmark.circle" : "exclamationmark.circle")
                        .mojText(13, .regular, within ? Moj.muted : Moj.danger)
                }
            }
            if guardian {
            group("أيام المذاكرة", icon: "calendar") {
                Text("اختر يوم الراحة: ما تنحط عليه دروس في الخطة، وتنقسم على باقي الأيام.").mojText(13.5, .regular, Moj.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach([7, 1, 2, 3, 4, 5, 6], id: \.self) { d in
                        let off = (draft.offWeekdays ?? []).contains(d)
                        Button {
                            var set = Set(draft.offWeekdays ?? [])
                            if off { set.remove(d) } else {
                                if set.count >= limits.maxOffDays { set.removeAll() }
                                set.insert(d)
                            }
                            draft.offWeekdays = set.sorted()
                        } label: {
                            VStack(spacing: 2) {
                                Text(Self.dayName(d)).mojText(13, off ? .medium : .regular, off ? Moj.sandText : Moj.ink)
                                Text(off ? "راحة" : "مذاكرة").mojText(11.5, .regular, off ? Moj.sandText : Moj.muted)
                            }
                            .frame(width: 62, height: 52)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(off ? Moj.sand : Moj.surfaceSoft))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScale(scale: 0.96))
                    }
                }
            }
            group("المراجعة قبل الاختبار", icon: "arrow.triangle.2.circlepath") {
                Toggle(isOn: $reviewOn) { Text("وقّف الدروس الجديدة من تاريخ معيّن وراجع لين الاختبار").mojText(14.5) }
                    .toggleStyle(.switch)
                if reviewOn, let p = model.state.period {
                    let lo = Calendar.current.startOfDay(for: max(p.start, model.now)).addingTimeInterval(86400)
                    let hi = p.deadline
                    if lo < hi {
                        DatePicker("من يوم", selection: $reviewDate, in: lo...hi, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "ar"))
                            .font(MojFont.text(14.5))
                        let days = max(0, Int(ceil(hi.timeIntervalSince(reviewDate) / 86400)))
                        Text("الدروس الباقية تنقسم لين \(AR.date(reviewDate, style: "EEEE d MMMM"))، وبعدها \(AR.daysWord(days)) مراجعة لين موعد النهاية.")
                            .mojText(13.5, .regular, Moj.tealText).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("موعد النهاية قريب، ما فيه وقت لفترة مراجعة منفصلة.").mojText(13.5, .regular, Moj.muted)
                    }
                }
            }
            } else {
                Label("أيام الراحة وتاريخ المراجعة يعدلها الشخص الثاني من لوحته", systemImage: "lock").mojText(13, .regular, Moj.muted)
            }
            HStack(spacing: 10) {
                Button("احفظ") { save() }.buttonStyle(.moj(.primary, size: 15, height: 44))
                    .disabled(!guardian && !within)
                if saved { Label("انحفظت، والخطة اتحدثت", systemImage: "checkmark.circle").mojText(13.5, .regular, Moj.tealText).transition(.opacity) }
                if failed { Text(model.settingsGuardian ? "ما انحفظت. جرّب تفتح لوحة الشخص الثاني من جديد." : "ما انحفظت. تأكد إن البريك داخل الحد.").mojText(13.5, .regular, Moj.danger) }
            }
        }
    }

    // MARK: الموسيقى

    private var musicSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            group("قائمة التشغيل", icon: "music.note.list") {
                Text(music.tracks.isEmpty ? "ما فيه موسيقى للحين." : "\(AR.n(music.tracks.count)) مقطع. تشغّلها من زر «الأدوات» ← الموسيقى.")
                    .mojText(14, .regular, Moj.muted)
                ForEach(music.tracks.prefix(8), id: \.self) { t in
                    Label(t.deletingPathExtension().lastPathComponent, systemImage: "music.note").mojText(13.5).lineLimit(1)
                }
                if music.tracks.count > 8 { Text("و\(AR.n(music.tracks.count - 8)) غيرها").mojText(13, .regular, Moj.faint) }
                HStack(spacing: 8) {
                    Button("أضف ملفات صوت (mp3 وغيرها)") { addMusic() }.buttonStyle(.moj(.soft, size: 14, height: 40))
                    if !music.tracks.isEmpty {
                        Button("افتح المشغّل") { model.setTool(.music, open: true); close() }.buttonStyle(.moj(.ghost, size: 14, height: 40))
                    }
                }
            }
        }
    }

    private func addMusic() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.allowedContentTypes = [.audio, .folder]
        p.prompt = "أضف"
        p.message = "اختر ملفات صوت أو مجلد فيه موسيقى"
        if let w = NSApp.keyWindow ?? NSApp.mainWindow {
            p.beginSheetModal(for: w) { r in if r == .OK { music.importItems(p.urls) } }
        } else if p.runModal() == .OK {
            music.importItems(p.urls)
        }
    }

    // MARK: التحديثات

    private var updatesSection: some View {
        group("التحديثات", icon: "arrow.down.circle") {
            if let s = update {
                Text("نسختك: \(s.installedVersion) (\(AR.n(s.installedBuild)))").mojText(14.5)
                if let latest = s.latestBuild, latest > s.installedBuild {
                    Text("فيه نسخة أحدث (\(AR.n(latest)))\(s.waiting ? "، تنتظر نهاية الاختبار" : "")").mojText(14, .medium, Moj.tealText)
                }
                Text(s.checking ? "جاري التحقق…" : s.message).mojText(13.5, .regular, s.enabled ? Moj.muted : Moj.danger)
                    .fixedSize(horizontal: false, vertical: true)
                if let last = s.lastCheck { Text("آخر تحقق \(AR.time(last))").mojText(13, .regular, Moj.faint) }
            }
            Button { update = model.core?.checkForUpdates() } label: {
                Label("تحقق من التحديث", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.moj(.primary, size: 15, height: 44))
            .disabled(update?.checking == true || update?.enabled == false)
            Text("التطبيق يتحقق لحاله كل ساعة، ويتحدث في وقت مناسب (مو وسط اختبار) ويرجعك لنفس الدرس.")
                .mojText(12.5, .regular, Moj.faint).fixedSize(horizontal: false, vertical: true)
        }
        .task {
            while !Task.isCancelled {
                update = model.core?.updateStatus()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: أدوات

    private func group<C: View>(_ title: String, icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).mojText(15, .semibold)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Moj.surfaceSoft))
    }

    private func stepper(_ title: String, value: Double, range: ClosedRange<Double>, step: Double, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title).mojText(14.5)
            Spacer()
            Stepper(value: Binding(get: { value }, set: { set(min(range.upperBound, max(range.lowerBound, $0))) }), in: range, step: step) {
                Text(AR.minutesWord(Int(value))).mojText(14.5, .medium).monospacedDigit()
            }
            .fixedSize()
        }
    }

    private func modeTile(_ m: StudyPrefs.Mode, _ title: String, _ sub: String, on: Bool) -> some View {
        Button {
            let p = StudyPrefs.preset(m)
            draft.studyMinutes = p.studyMinutes; draft.shortBreakMinutes = p.shortBreakMinutes
            draft.longBreakMinutes = p.longBreakMinutes; draft.longBreakEvery = p.longBreakEvery
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).mojText(14, on ? .semibold : .medium, on ? Moj.onPrimary : Moj.ink)
                Text(sub).mojText(12, .regular, on ? Moj.onPrimary.opacity(0.85) : Moj.muted).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Moj.primary : Moj.surface))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.97))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    static func dayName(_ d: Int) -> String {
        ["", "الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"][max(1, min(7, d))]
    }

    private func load() {
        draft = model.state.prefs ?? StudyPrefs()
        reviewOn = draft.reviewFrom != nil
        if let r = draft.reviewFrom { reviewDate = r }
        else if let p = model.state.period { reviewDate = p.deadline.addingTimeInterval(-7 * 86400) }
    }

    private func save() {
        var p = draft
        if reviewOn, let period = model.state.period {
            var cal = Calendar.current
            cal.timeZone = period.timeZone
            p.reviewFrom = cal.startOfDay(for: reviewDate)
        } else { p.reviewFrom = nil }
        if !model.settingsGuardian {
            // الطالب: البريك بس.
            p.reviewFrom = model.state.prefs?.reviewFrom
            p.offWeekdays = model.state.prefs?.offWeekdays
        }
        let ok = model.setPrefs(p)
        withAnimation(Motion.out(0.3)) { saved = ok; failed = !ok }
        if ok { draft = model.state.prefs ?? p }
    }

    private func close() {
        withAnimation(Motion.out(0.4)) { model.settingsOpen = false }
        if model.settingsGuardian { model.settingsGuardian = false; model.guardianToken = nil }
        model.markTransition()
    }
}

/// «باقي لك اليوم ٣ دروس»: دروس اليوم حسب الخطة، وضغطة تفتح القائمة.
struct TodayPlanChip: View {
    @Environment(AppModel.self) private var model
    @State private var open = false

    var body: some View {
        if let plan = model.core?.dailyPlan(), plan.remaining > 0 {
            let left = plan.today.count
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: left == 0 ? "checkmark.seal" : "list.bullet").font(.system(size: 13))
                    Text(left == 0 ? "خلّصت اليوم" : "باقي اليوم \(AR.n(left))").font(MojFont.text(13.5, .medium)).lineLimit(1)
                }
                .foregroundStyle(left == 0 ? Moj.tealText : Moj.ink)
                .padding(.horizontal, 12).frame(height: 40)
                .background(Capsule().fill(left == 0 ? Moj.mint : Moj.surface))
                .overlay(Capsule().strokeBorder(Moj.line, lineWidth: left == 0 ? 0 : 1))
                .contentShape(Capsule())
            }
            .buttonStyle(PressScale(scale: 0.96))
            .help("دروس اليوم حسب الخطة")
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("دروس اليوم حسب الخطة").mojText(15, .semibold)
                    if left == 0 {
                        Text(plan.isOffDay ? "اليوم يوم راحة في خطتك" : "خلّصت نصيب اليوم، أي درس زيادة يخفف بكرة").mojText(13.5, .regular, Moj.tealText)
                    }
                    ForEach(plan.today, id: \.self) { k in
                        if let ref = model.catalog?.lesson(key: k) {
                            Button { open = false; model.mode = .pdf; model.open(lessonKey: k) } label: {
                                HStack(spacing: 10) {
                                    SubjectIcon(subjectId: ref.subject.id, size: 24)
                                    Text(ref.lesson.title).mojText(14).lineLimit(1)
                                    Spacer()
                                    Text(ref.subject.name).mojText(12.5, .regular, SubjectStyle.tint(ref.subject.id).text)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Moj.surfaceSoft))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScale(scale: 0.98))
                        }
                    }
                }
                .padding(16)
                .frame(width: 320)
                .environment(\.layoutDirection, .rightToLeft)
            }
        }
    }
}
