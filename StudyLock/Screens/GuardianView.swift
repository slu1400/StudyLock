import SwiftUI

/// لوحة الشخص الثاني: الرقم السري (لوحة مخلوطة) أو كود الطوارئ، ثم الإجراءات.
struct GuardianView: View {
    @Environment(AppModel.self) private var model
    @State private var screen: Screen = .pin
    enum Screen { case pin, code, actions, pauseCustom, changePin, endConfirm1, endConfirm2, reports }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button { back() } label: { Image(systemName: "chevron.right") }.buttonStyle(.mojGhost)
                    .opacity(screen == .pin || screen == .actions ? 0 : 1)
                    .accessibilityLabel("رجوع")
                Spacer()
                Button { model.closeGuardian(); model.editingProgress = false } label: { Image(systemName: "xmark") }
                    .buttonStyle(.mojGhost).accessibilityLabel("إغلاق")
            }
            Group {
                switch screen {
                case .pin: PinPad(mode: .pin) { onAuthorized() } switchToCode: { screen = .code }
                case .code: PinPad(mode: .code) { onAuthorized() } switchToCode: { screen = .pin }
                case .actions: actions
                case .pauseCustom: CustomPause { minutes in pause(minutes) }
                case .changePin: ChangePin { screen = .actions }
                case .endConfirm1: endConfirm1
                case .endConfirm2: EndConfirm2 { endPeriod() }
                case .reports: ReportsList()
                }
            }
            .transition(.opacity)
            Spacer(minLength: 0)
        }
        .padding(30)
        .frame(maxWidth: 520)
        .animation(Motion.out(0.4), value: screen)
        .onAppear { if model.guardianSessionValid { onAuthorized() } }
        .onChange(of: model.guardianSessionValid) { _, valid in if !valid && screen != .pin && screen != .code { screen = .pin } }
    }

    private func back() {
        switch screen {
        case .code: screen = .pin
        case .pauseCustom, .changePin, .endConfirm1, .reports: screen = .actions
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

    private var actions: some View {
        let phase = model.state.phase
        let tz = model.state.period?.timeZone ?? .current
        let untilFour = DayMath.nextDayStart(after: model.now, timeZone: tz, dayStart: model.settings.dayStartOffsetSeconds)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("لوحة الشخص الثاني").mojDisplay(32, .bold)
                if phase == .paused, let end = model.state.awayEndsAt {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("متوقف مؤقتاً، يرجع القفل \(AR.time(end, tz: tz))").mojText(16, .medium)
                        Button("رجّع القفل الحين") { _ = model.guardianDo { try $0.resume(token: $1) }; model.closeGuardian() }
                            .buttonStyle(.moj(.primary, expand: true))
                    }
                    .padding(18).mojCard(radius: 22)
                } else if phase != .finished {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("إيقاف مؤقت").mojText(17, .semibold)
                        Text("الجهاز ينفتح طول المدة، وبعدها يرجع القفل. ما تنحسب مذاكرة ولا بريك.").mojText(14, .regular, Moj.muted)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            Button("١٥ دقيقة") { pause(15) }.buttonStyle(.moj(.soft, size: 15, expand: true))
                            Button("ساعة") { pause(60) }.buttonStyle(.moj(.soft, size: 15, expand: true))
                            Button("٣ ساعات") { pause(180) }.buttonStyle(.moj(.soft, size: 15, expand: true))
                            Button("لين ٤ الفجر") { pause(max(1, untilFour.timeIntervalSince(model.now) / 60)) }.buttonStyle(.moj(.soft, size: 15, expand: true))
                        }
                        Button("مدة ثانية") { screen = .pauseCustom }.buttonStyle(.moj(.outline, size: 15, expand: true))
                    }
                    .padding(18).mojCard(radius: 22)
                }
                VStack(spacing: 10) {
                    row("تعديل التقدم", "حدد دروس مُعفاة", "checklist") {
                        model.editingProgress = true
                        model.tab = .progress
                        model.showGuardian = false
                        model.onWindowModeChange?()
                    }
                    if !viaCode {
                        row("تغيير الرقم السري", "يحتاج الرقم الحالي", "key") { screen = .changePin }
                    }
                    if !model.state.reports.isEmpty {
                        row("الأسئلة المبلّغ عنها", "\(AR.n(model.state.reports.count)) بلاغ", "flag") { screen = .reports }
                    }
                }
                Button("إلغاء الفترة") { screen = .endConfirm1 }.buttonStyle(.moj(.danger, expand: true))
                if let token = model.guardianToken, model.core?.isSessionValid(token) == true {
                    Text("الجلسة تنتهي بعد دقيقتين من فتحها").mojText(13, .regular, Moj.muted)
                }
            }
        }
    }

    private var viaCode: Bool { model.guardianViaCode }

    private func row(_ title: String, _ note: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).frame(width: 28).foregroundStyle(Moj.tealText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).mojText(16, .semibold)
                    Text(note).mojText(13, .regular, Moj.muted)
                }
                Spacer()
                Image(systemName: "chevron.left").foregroundStyle(Moj.muted)
            }
            .padding(16)
            .mojCard(radius: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var endConfirm1: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("إلغاء الفترة").mojDisplay(32, .bold, Moj.danger)
            Text("القفل ينتهي نهائياً والجهاز ينفتح. الإحصائيات تبقى، بس ما تقدر ترجع الفترة. لو تبي فك مؤقت، استخدم «إيقاف مؤقت».")
                .mojText(16, .regular, Moj.inkSecondary)
            Button("كمّل الإلغاء") { screen = .endConfirm2 }.buttonStyle(.moj(.danger, expand: true))
            Button("رجوع") { screen = .actions }.buttonStyle(.moj(.outline, expand: true))
        }
    }

    private func pause(_ minutes: Double) {
        if model.guardianDo({ try $0.pause(token: $1, minutes: minutes) }) { model.closeGuardian() }
    }

    private func endPeriod() {
        if model.guardianDo({ try $0.endPeriod(token: $1) }) { model.closeGuardian() }
    }
}

/// لوحة أرقام مخلوطة، تتغير أماكن الأرقام كل مرة تنفتح. تقبل لوحة المفاتيح بعد.
struct PinPad: View {
    enum Mode { case pin, code, setup }
    @Environment(AppModel.self) private var model
    let mode: Mode
    var onSuccess: () -> Void
    var switchToCode: () -> Void
    var minDigits: Int? = nil
    var onEntered: ((String) -> Void)? = nil

    @State private var digits = ""
    @State private var order: [Int] = Array(0...9).shuffled()
    @State private var shake: CGFloat = 0
    @State private var message: String?
    @FocusState private var focused: Bool

    private var expected: Int {
        switch mode {
        case .code: return 6
        case .pin: return max(model.state.security.pinLength, model.settings.pinMinDigits)
        case .setup: return 0
        }
    }

    var body: some View {
        let locked = mode == .pin ? model.core?.pinLockedUntil : nil
        VStack(spacing: 20) {
            if mode != .setup {
                Image(systemName: "lock.fill").font(.system(size: 34)).foregroundStyle(Moj.tealText)
                Text(mode == .pin ? "الرقم السري" : "كود الطوارئ").mojDisplay(32, .bold)
                Text(mode == .pin ? "للشخص الثاني بس" : "الكود من تطبيق المصادقة في جوال الشخص الثاني").mojText(15, .regular, Moj.muted)
            }
            Dots(count: mode == .setup ? max(digits.count, minDigits ?? 6) : expected, filled: digits.count, size: 14)
                .modifier(Shake(animatableData: shake))
            if let locked {
                Text("مقفلة لمدة \(AR.clock(locked.timeIntervalSince(model.now)))").mojText(16, .semibold, Moj.mistakeText)
            } else if let message {
                Text(message).mojText(15, .medium, Moj.mistakeText)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 12), count: 3), spacing: 12) {
                ForEach(0..<9, id: \.self) { i in key(order[i]) }
                Button { digits = "" } label: { Text("مسح").font(MojFont.text(15, .medium)) }
                    .buttonStyle(PadKeyStyle(subtle: true))
                key(order[9])
                Button { if !digits.isEmpty { digits.removeLast() } } label: { Image(systemName: "delete.left") }
                    .buttonStyle(PadKeyStyle(subtle: true)).accessibilityLabel("حذف")
            }
            .environment(\.layoutDirection, .leftToRight)
            .disabled(locked != nil)
            if mode == .setup, let onEntered {
                Button("التالي") { onEntered(digits) }.buttonStyle(.moj(.primary, expand: true))
                    .disabled(digits.count < (minDigits ?? 6))
            } else if mode == .pin {
                Button("استخدم كود الطوارئ") { switchToCode() }.buttonStyle(.moj(.ghost, size: 15))
            } else {
                Button("استخدم الرقم السري") { switchToCode() }.buttonStyle(.moj(.ghost, size: 15))
            }
            // إدخال من لوحة المفاتيح
            TextField("", text: Binding(get: { "" }, set: { typed in
                for ch in AR.latinDigits(typed) where ch.isASCII && ch.isNumber { press(Int(String(ch))!) }
            }))
            .focused($focused)
            .frame(width: 1, height: 1).opacity(0.01)
            .onSubmit { if mode == .setup { onEntered?(digits) } else { submit() } }
        }
        .onAppear { order = Array(0...9).shuffled(); focused = true }
    }

    private func key(_ n: Int) -> some View {
        Button { press(n) } label: { Text(AR.n(n)).font(MojFont.display(26, .semibold)) }
            .buttonStyle(PadKeyStyle())
            .accessibilityLabel(AR.n(n))
    }

    private func press(_ n: Int) {
        message = nil
        guard digits.count < 12 else { return }
        digits.append(String(n))
        if mode != .setup && digits.count >= expected { submit() }
    }

    private func submit() {
        guard mode != .setup, !digits.isEmpty else { return }
        let r = mode == .pin ? model.authorize(pin: digits) : model.authorize(code: digits)
        switch r {
        case .ok: onSuccess()
        case .wrong(let remaining): fail(remaining == 1 ? "باقي محاولة وحدة" : (remaining == 2 ? "باقي محاولتين" : "باقي \(AR.n(remaining)) محاولات"))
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

struct PadKeyStyle: ButtonStyle {
    var subtle = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Moj.ink)
            .frame(width: 84, height: 58)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(subtle ? Color.clear : Moj.surface))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(subtle ? Color.clear : Moj.line, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct CustomPause: View {
    var onPause: (Double) -> Void
    @State private var hours = 1
    @State private var minutes = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("مدة ثانية").mojDisplay(30, .bold)
            HStack(spacing: 24) {
                Stepper(value: $hours, in: 0...48) { Text("\(AR.n(hours)) ساعة").mojText(18, .medium) }
                Stepper(value: $minutes, in: 0...55, step: 5) { Text("\(AR.n(minutes)) دقيقة").mojText(18, .medium) }
            }
            Button("أوقف القفل") { onPause(Double(hours * 60 + minutes)) }.buttonStyle(.moj(.primary, expand: true))
                .disabled(hours == 0 && minutes == 0)
        }
    }
}

struct ChangePin: View {
    @Environment(AppModel.self) private var model
    var done: () -> Void
    @State private var first: String?
    @State private var error: String?
    var body: some View {
        VStack(spacing: 12) {
            Text(first == nil ? "الرقم الجديد" : "أكّد الرقم الجديد").mojDisplay(30, .bold)
            Text("\(AR.n(model.settings.pinMinDigits)) أرقام على الأقل").mojText(14, .regular, Moj.muted)
            if let error { Text(error).mojText(14, .medium, Moj.mistakeText) }
            PinPad(mode: .setup, onSuccess: {}, switchToCode: {}, minDigits: model.settings.pinMinDigits) { entered in
                if let f = first {
                    if f == entered, model.guardianDo({ try $0.changePin(token: $1, newPin: entered) }) { done() }
                    else { error = "الرقمين مو نفس بعض"; first = nil }
                } else { first = entered; error = nil }
            }
            .id(first ?? "first")
        }
    }
}

struct EndConfirm2: View {
    var onConfirm: () -> Void
    @State private var typed = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("متأكد؟").mojDisplay(32, .bold, Moj.danger)
            Text("اكتب كلمة «إلغاء» عشان تنهي الفترة.").mojText(16, .regular, Moj.inkSecondary)
            TextField("إلغاء", text: $typed).textFieldStyle(.plain).font(MojFont.text(18))
                .padding(14).background(RoundedRectangle(cornerRadius: 16).fill(Moj.surfaceSoft))
                .modifier(NoWritingTools())
            Button("إلغاء الفترة نهائياً") { onConfirm() }.buttonStyle(.moj(.danger, expand: true))
                .disabled(typed.trimmingCharacters(in: .whitespaces) != "إلغاء")
        }
    }
}

struct ReportsList: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("الأسئلة المبلّغ عنها").mojDisplay(28, .bold)
                ForEach(model.state.reports) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.core?.question(forKey: r.questionKey)?.text ?? r.questionKey).mojText(15, .medium)
                        if !r.note.isEmpty { Text(r.note).mojText(13, .regular, Moj.muted) }
                        Toggle("استثنيه من الاختبارات", isOn: Binding(get: { r.excluded }, set: { v in
                            _ = model.guardianDo { try $0.setQuestionExcluded(token: $1, reportId: r.id, excluded: v) }
                        }))
                        .font(MojFont.text(14))
                    }
                    .padding(16).mojCard(radius: 20)
                }
            }
        }
    }
}
