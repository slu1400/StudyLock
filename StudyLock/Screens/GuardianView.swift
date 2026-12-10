import SwiftUI

/// لوحة الشخص الثاني (مثل النموذج): بطاقة صغيرة بعرض 380، الرقم السري بلوحة مخلوطة أو كود الطوارئ، ثم الإجراءات.
struct GuardianView: View {
    @Environment(AppModel.self) private var model
    var startWithCode = false
    var onClose: (() -> Void)? = nil
    @State private var screen: Screen = .pin
    enum Screen { case pin, code, actions, pauseCustom, changePin, changedPin, endConfirm1, endConfirm2, reports, updates }

    var body: some View {
        VStack(spacing: 16) {
            Group {
                switch screen {
                case .pin: GuardPinEntry(mode: .pin, title: pinTitle, onSuccess: onAuthorized, switchMode: { screen = .code })
                case .code: GuardPinEntry(mode: .code, title: "كود الطوارئ", onSuccess: onAuthorized, switchMode: { screen = .pin })
                case .actions: actions
                case .pauseCustom: CustomPause { minutes in pause(minutes) }
                case .changePin: ChangePin { screen = .changedPin }
                case .changedPin: changedPin
                case .endConfirm1: endConfirm1
                case .endConfirm2: EndConfirm2 { endPeriod() }
                case .reports: ReportsList()
                case .updates: UpdatesPanel()
                }
            }
            .transition(.opacity)
            HStack(spacing: 18) {
                if [.code, .pauseCustom, .changePin, .endConfirm1, .endConfirm2, .reports, .updates].contains(screen) {
                    Button { back() } label: { Text("رجوع").mojText(14, .regular, Moj.muted).padding(6).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                }
                Button {
                    model.closeGuardian()
                    if screen == .pin || screen == .code { model.guardianStartInEdit = false }
                    onClose?()
                } label: {
                    Text("إغلاق").mojText(14, .regular, Moj.muted).padding(6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(28)
        .frame(width: 380)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Moj.surface)
            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            .shadow(color: .black.opacity(0.14), radius: 16, y: 8))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Moj.line, lineWidth: 1))
        .animation(Motion.spring, value: screen)
        .onAppear {
            if startWithCode { screen = .code }
            if model.guardianSessionValid { onAuthorized() }
        }
        .onChange(of: model.guardianSessionValid) { _, valid in if !valid && screen != .pin && screen != .code { screen = .pin } }
    }

    private var pinTitle: String {
        if model.guardianStartInEdit { return "تعديل التقدم" }
        if model.state.phase == .paused { return "رجّع القفل" }
        return "لوحة الشخص الثاني"
    }

    private func back() {
        switch screen {
        case .code: screen = .pin
        case .pauseCustom, .changePin, .endConfirm1, .reports, .updates: screen = .actions
        case .endConfirm2: screen = .endConfirm1
        default: break
        }
    }

    private func onAuthorized() {
        if model.guardianStartInEdit {
            model.guardianStartInEdit = false
            if !model.pendingExempt.isEmpty, model.editingProgress {
                let changes = model.pendingExempt
                if model.guardianDo({ try $0.setExempt(token: $1, changes: changes) }) {
                    model.pendingExempt = [:]
                    model.editingProgress = false
                }
            } else {
                model.editingProgress = true
                model.tab = .progress
            }
            model.showGuardian = false
            model.onWindowModeChange?()
            return
        }
        screen = .actions
    }

    // MARK: الإجراءات

    private func tile(_ title: String, fill: Color = Moj.background, color: Color = Moj.ink, stroke: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(MojFont.text(14.5)).foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(fill))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(stroke ?? .clear, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var actions: some View {
        let phase = model.state.phase
        let tz = model.state.period?.timeZone ?? .current
        let untilFour = DayMath.nextDayStart(after: model.now, timeZone: tz, dayStart: model.settings.dayStartOffsetSeconds)
        return VStack(spacing: 8) {
            Text("وش تبي تسوي؟").mojDisplay(24, .bold).padding(.bottom, 8)
            if phase == .paused, let end = model.state.awayEndsAt {
                VStack(spacing: 8) {
                    Text("متوقف مؤقتاً، يرجع القفل \(AR.time(end, tz: tz))").mojText(14, .regular, Moj.inkSecondary)
                    tile("رجّع القفل الحين", fill: Moj.primary, color: Moj.onPrimary) {
                        _ = model.guardianDo { try $0.resume(token: $1) }
                        model.closeGuardian()
                    }
                }
            } else if phase != .finished {
                VStack(alignment: .leading, spacing: 8) {
                    Text("إيقاف مؤقت").mojText(13.5, .regular, Moj.muted)
                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            tile("15 دقيقة") { pause(15) }
                            tile("ساعة") { pause(60) }
                        }
                        GridRow {
                            tile("3 ساعات") { pause(180) }
                            tile("لين 4 الفجر") { pause(max(1, untilFour.timeIntervalSince(model.now) / 60)) }
                        }
                    }
                    tile("مدة ثانية…") { screen = .pauseCustom }
                }
            }
            Rectangle().fill(Moj.line).frame(height: 1).padding(.vertical, 8)
            tile("تعديل التقدم", fill: Moj.mint, color: Moj.tealDeep) {
                model.editingProgress = true
                model.tab = .progress
                model.showGuardian = false
                model.onWindowModeChange?()
            }
            if !model.state.mealsToday.isEmpty && phase != .finished {
                tile(model.state.phase == .meal ? "ألغِ الأكل ورجّع الوجبة" : "رجّع وجبة أكل (انحسبت بالغلط)") {
                    if model.guardianDo({ try $0.restoreMeal(token: $1) }) { model.closeGuardian() }
                }
            }
            if !model.guardianViaCode {
                tile("تغيير الرقم السري") { screen = .changePin }
            }
            if !model.state.reports.isEmpty {
                tile("الأسئلة المبلّغ عنها (\(AR.n(model.state.reports.count)))") { screen = .reports }
            }
            if phase != .finished {
                tile("إعدادات المذاكرة: البريك وأيام الراحة والمراجعة", fill: Moj.mint, color: Moj.tealDeep) {
                    model.settingsGuardian = true
                    model.settingsOpen = true
                    model.showGuardian = false
                    model.onWindowModeChange?()
                }
            }
            tile("التحديثات") { screen = .updates }
            AppearanceSettings().padding(.vertical, 6)
            tile("إلغاء الفترة نهائياً", fill: Moj.dangerBg, color: Moj.danger, stroke: Moj.dangerLine) { screen = .endConfirm1 }
        }
    }

    private var changedPin: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Moj.tealButton)
                DrawnCheck(color: .white, lineWidth: 4).frame(width: 30, height: 30)
            }
            .frame(width: 64, height: 64)
            Text("تغيّر الرقم السري").mojDisplay(24, .bold)
            tile("رجوع للوحة") { screen = .actions }
        }
    }

    private var endConfirm1: some View {
        VStack(spacing: 14) {
            Text("إلغاء الفترة نهائياً؟").mojDisplay(24, .bold, Moj.danger)
            Text("القفل بينتهي الحين وما يرجع، حتى لو باقي دروس أو وقت. الإحصائيات تبقى محفوظة. لو تبي توقفه شوي، استخدم «إيقاف مؤقت».")
                .mojText(15, .regular, Moj.inkSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
            tile("كمّل", fill: Moj.dangerBg, color: Moj.danger, stroke: Moj.dangerLine) { screen = .endConfirm2 }
        }
    }

    private func pause(_ minutes: Double) {
        if model.guardianDo({ try $0.pause(token: $1, minutes: minutes) }) { model.closeGuardian() }
    }

    private func endPeriod() {
        if model.guardianDo({ try $0.endPeriod(token: $1) }) { model.closeGuardian() }
    }
}

/// إدخال الرقم السري أو كود الطوارئ: لوحة مخلوطة تتغير كل مرة، وتقبل لوحة المفاتيح بعد.
struct GuardPinEntry: View {
    enum Mode { case pin, code }
    @Environment(AppModel.self) private var model
    let mode: Mode
    var title: String
    var onSuccess: () -> Void
    var switchMode: () -> Void

    @State private var digits = ""
    @State private var order: [Int] = Array(0...9).shuffled()
    @State private var shake: CGFloat = 0
    @State private var message: String?

    private var expected: Int {
        mode == .code ? 6 : max(model.state.security.pinLength, model.settings.pinMinDigits)
    }

    var body: some View {
        let locked = mode == .pin ? model.core?.pinLockedUntil : nil
        Group {
            if let locked { lockedView(locked) } else { entry }
        }
    }

    private var entry: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text(title).mojDisplay(24, .bold)
                Text(mode == .code ? "الكود اللي في تطبيق المصادقة بجوال الشخص الثاني" : "الرقم السري عند الشخص الثاني")
                    .mojText(13.5, .regular, Moj.muted).multilineTextAlignment(.center)
            }
            PinDots(count: max(expected, digits.count), filled: digits.count, size: 13)
                .frame(minHeight: 16)
                .padding(.vertical, 4)
                .modifier(Shake(animatableData: shake))
            Text(message ?? " ").mojText(13.5, .regular, Moj.mistakeText).frame(minHeight: 18)
            Keypad(order: order, onDigit: press, onDelete: { if !digits.isEmpty { digits.removeLast() } }, onOK: submit)
            Button(action: switchMode) {
                Text(mode == .pin ? "استخدم كود الطوارئ" : "استخدم الرقم السري")
                    .font(MojFont.text(14)).underline().foregroundStyle(Moj.tealText)
                    .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(DigitKeyCatcher(onDigit: press, onDelete: { if !digits.isEmpty { digits.removeLast() } }, onEnter: submit))
        .onAppear { order = Array(0...9).shuffled() }
    }

    private func lockedView(_ until: Date) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Moj.dangerBg)
                Image(systemName: "lock").font(.system(size: 24, weight: .semibold)).foregroundStyle(Moj.danger)
            }
            .frame(width: 64, height: 64)
            Text("الإدخال مقفل").mojDisplay(24, .bold)
            Text(AR.clock(until.timeIntervalSince(model.now))).font(MojFont.display(46, .bold)).monospacedDigit()
            Text("محاولات غلط كثير. كود الطوارئ يشتغل حتى الحين.")
                .mojText(14, .regular, Moj.muted).multilineTextAlignment(.center).lineSpacing(6)
            Button(action: switchMode) {
                Text("استخدم كود الطوارئ").font(MojFont.text(15)).foregroundStyle(Moj.onPrimary)
                    .padding(.horizontal, 22).frame(height: 46)
                    .background(Capsule().fill(Moj.primary)).contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func press(_ n: Int) {
        message = nil
        guard digits.count < 12 else { return }
        digits.append(String(n))
        if digits.count >= expected && mode == .code { submit() }
    }

    private func submit() {
        guard !digits.isEmpty else { return }
        let r = mode == .pin ? model.authorize(pin: digits) : model.authorize(code: digits)
        switch r {
        case .ok: onSuccess()
        case .wrong(let remaining):
            fail(remaining == 1 ? "رقم غلط، باقي محاولة وحدة" : remaining == 2 ? "رقم غلط، باقي محاولتين" : "رقم غلط، باقي \(AR.n(remaining)) محاولات")
        case .locked: fail(nil)
        case .invalidCode: fail("الكود غلط أو مستخدم")
        }
        digits = ""
        order = Array(0...9).shuffled()
    }

    private func fail(_ msg: String?) {
        message = msg
        withAnimation(.easeOut(duration: 0.4)) { shake += 1 }
        NSSound.beep()
    }
}

struct CustomPause: View {
    @Environment(AppModel.self) private var model
    var onPause: (Double) -> Void
    @State private var hours = 1
    @State private var minutes = 30

    var body: some View {
        let back = model.now.addingTimeInterval(Double(hours * 60 + minutes) * 60)
        VStack(spacing: 16) {
            Text("مدة الإيقاف").mojDisplay(24, .bold)
            HStack(spacing: 16) {
                stepper(value: $hours, range: 0...48, step: 1, unit: "ساعة")
                Text(":").mojDisplay(42)
                stepper(value: $minutes, range: 0...55, step: 5, unit: "دقيقة")
            }
            Text("يرجع القفل الساعة \(AR.time(back))").mojText(14, .regular, Moj.muted)
            Button { onPause(Double(hours * 60 + minutes)) } label: {
                Text("أوقف القفل").font(MojFont.text(15)).foregroundStyle(Moj.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.primary))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(hours == 0 && minutes == 0)
            .opacity(hours == 0 && minutes == 0 ? 0.45 : 1)
        }
    }

    private func stepper(value: Binding<Int>, range: ClosedRange<Int>, step: Int, unit: String) -> some View {
        VStack(spacing: 6) {
            round("+") { value.wrappedValue = min(range.upperBound, value.wrappedValue + step) }
            Text(AR.n(value.wrappedValue)).mojDisplay(42, .bold).monospacedDigit()
            Text(unit).mojText(13, .regular, Moj.muted)
            round("−") { value.wrappedValue = max(range.lowerBound, value.wrappedValue - step) }
        }
    }

    private func round(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 20)).foregroundStyle(Moj.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Moj.background))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

struct ChangePin: View {
    @Environment(AppModel.self) private var model
    var done: () -> Void
    @State private var first: String?
    @State private var digits = ""
    @State private var error: String?
    @State private var order: [Int] = Array(0...9).shuffled()

    var body: some View {
        let minDigits = model.settings.pinMinDigits
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text(first == nil ? "الرقم السري الجديد" : "أكّد الرقم الجديد").mojDisplay(24, .bold)
                Text("\(AR.n(minDigits)) أرقام على الأقل").mojText(13.5, .regular, Moj.muted)
            }
            PinDots(count: max(minDigits, digits.count), filled: digits.count, size: 13).frame(minHeight: 16)
            Text(error ?? " ").mojText(13.5, .regular, Moj.mistakeText)
            Keypad(order: order, onDigit: { d in error = nil; if digits.count < 12 { digits.append(String(d)) } },
                   onDelete: { if !digits.isEmpty { digits.removeLast() } }, onOK: submit)
        }
        .background(DigitKeyCatcher(onDigit: { d in if digits.count < 12 { digits.append(String(d)) } },
                                    onDelete: { if !digits.isEmpty { digits.removeLast() } }, onEnter: submit))
    }

    private func submit() {
        guard digits.count >= model.settings.pinMinDigits else { error = "لازم \(AR.n(model.settings.pinMinDigits)) أرقام على الأقل"; return }
        if let f = first {
            if f == digits, model.guardianDo({ try $0.changePin(token: $1, newPin: digits) }) { done() }
            else { error = "ما تطابق. ابدأ من جديد"; first = nil }
        } else {
            first = digits; error = nil
        }
        digits = ""
        order = Array(0...9).shuffled()
    }
}

struct EndConfirm2: View {
    var onConfirm: () -> Void
    @State private var typed = ""
    var body: some View {
        let ready = typed.trimmingCharacters(in: .whitespaces) == "إلغاء"
        VStack(spacing: 14) {
            Text("تأكيد أخير").mojDisplay(24, .bold, Moj.danger)
            Text("اكتب كلمة «إلغاء» عشان تأكد").mojText(15, .regular, Moj.inkSecondary)
            TextField("إلغاء", text: $typed)
                .textFieldStyle(.plain).font(MojFont.text(17)).multilineTextAlignment(.center)
                .padding(.horizontal, 16).frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Moj.outline, lineWidth: 1.5))
                .modifier(NoWritingTools())
            Button(action: onConfirm) {
                Text("ألغِ الفترة").font(MojFont.text(15, .semibold))
                    .foregroundStyle(ready ? Color.white : Moj.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ready ? Moj.danger : Moj.track))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!ready)
        }
    }
}

struct ReportsList: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("الأسئلة المبلّغ عنها").mojDisplay(24, .bold)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.state.reports) { r in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(model.core?.question(forKey: r.questionKey)?.text ?? r.questionKey).mojText(14.5)
                            if !r.note.isEmpty { Text(r.note).mojText(13, .regular, Moj.muted) }
                            Toggle("استثنيه من الاختبارات", isOn: Binding(get: { r.excluded }, set: { v in
                                _ = model.guardianDo { try $0.setQuestionExcluded(token: $1, reportId: r.id, excluded: v) }
                            }))
                            .font(MojFont.text(13.5))
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
                    }
                }
            }
            .frame(maxHeight: 420)
        }
    }
}

/// التحديث التلقائي: النسخة الحالية، وحالة التحقق، ورمز GitHub (يحفظه الحارس في مجلد root).
struct UpdatesPanel: View {
    @Environment(AppModel.self) private var model
    @State private var status: UpdateStatus?
    @State private var token = ""
    @State private var editingToken = false
    @State private var saveFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("التحديثات").mojDisplay(24, .bold).frame(maxWidth: .infinity)
            if let s = status {
                VStack(alignment: .leading, spacing: 6) {
                    Text("النسخة المثبتة: \(s.installedVersion) (\(s.installedBuild))").mojText(14.5, .regular, Moj.ink)
                    if let latest = s.latestBuild, latest > s.installedBuild {
                        Text("آخر نسخة على GitHub: \(latest)").mojText(14, .regular, Moj.inkSecondary)
                    }
                    Text(s.checking ? "جاري التحقق…" : s.message)
                        .mojText(14, .regular, s.enabled ? Moj.inkSecondary : Moj.danger)
                        .fixedSize(horizontal: false, vertical: true)
                    if let last = s.lastCheck {
                        Text("آخر تحقق: \(AR.time(last, tz: .current))").mojText(13, .regular, Moj.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.background))
            }
            if editingToken || status?.enabled == false {
                VStack(alignment: .leading, spacing: 8) {
                    Text("رمز GitHub (Fine-grained، على مستودع StudyLock، صلاحية Contents: Read بس). ينحفظ عند الحارس والطالب ما يقدر يقراه.")
                        .mojText(13, .regular, Moj.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    SecureField("github_pat_…", text: $token)
                        .textFieldStyle(.roundedBorder)
                        .environment(\.layoutDirection, .leftToRight)
                    button("حفظ الرمز", primary: true) { saveToken() }
                        .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                    if saveFailed {
                        Text("ما انحفظ. افتح اللوحة من جديد وجرّب.").mojText(13, .regular, Moj.danger)
                    }
                }
            } else {
                Text("زر «تحقق من التحديث» في الإعدادات (الترس تحت الشريط الجانبي).").mojText(13, .regular, Moj.muted)
                button("غيّر رمز GitHub", primary: false) { editingToken = true }
            }
        }
        .task {
            refresh()
            // يحدّث الحالة وقت التحقق والتنزيل.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                refresh()
            }
        }
    }

    private func refresh() { status = model.core?.updateStatus() }

    private func saveToken() {
        saveFailed = false
        var result: UpdateStatus?
        let value = token
        if model.guardianDo({ result = try $0.setUpdateToken(token: $1, githubToken: value) }) {
            token = ""
            editingToken = false
            if let result { status = result }
        } else {
            saveFailed = true
        }
    }

    private func button(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(MojFont.text(14.5)).foregroundStyle(primary ? Moj.onPrimary : Moj.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(primary ? Moj.primary : Moj.background))
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
