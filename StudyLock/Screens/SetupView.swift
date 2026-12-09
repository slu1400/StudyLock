import SwiftUI
import UniformTypeIdentifiers
import CoreImage.CIFilterBuiltins

/// الإعداد بخمس خطوات (مثل النموذج): ثلاث للطالب، واثنتين للشخص الثاني.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var deadlineDay = Calendar.current.startOfDay(for: Date().addingTimeInterval(14 * 86400))
    @State private var shownMonth = Calendar.current.startOfDay(for: Date().addingTimeInterval(14 * 86400))
    @State private var startNow = true
    @State private var startDate = Date().addingTimeInterval(3600)
    @State private var openSubjects: Set<String> = []
    @State private var confirmStart = false

    // الرقم السري
    @State private var pin = ""
    @State private var pinFirst: String?
    @State private var pinMessage: String?
    @State private var pinIsError = false
    @State private var pinOrder: [Int] = Array(0...9).shuffled()
    @State private var pinShake: CGFloat = 0

    // كود الطوارئ
    @State private var secret: (secret: String, url: String)?
    @State private var secretError: String?
    @State private var code = ""
    @State private var codeOK = false
    @State private var codeError = false

    private let titles = ["الدروس", "الموعد", "المراجعة", "الرقم السري", "كود الطوارئ"]

    private var step: Int {
        get { model.setupStep }
        nonmutating set { model.setupStep = newValue }
    }
    private var selected: Set<String> {
        get { model.setupSelected }
        nonmutating set { model.setupSelected = newValue }
    }
    private var forGuardian: Bool { step >= 3 }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 12) {
                stepper
                Text(forGuardian ? "هذي الخطوة للشخص الثاني" : "هذي الخطوة للطالب")
                    .mojText(13.5, .regular, forGuardian ? Moj.sandText : Moj.tealDeep)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(forGuardian ? Moj.sand : Moj.mint))
            }
            .reveal()

            VStack(alignment: .leading, spacing: 18) {
                Group {
                    switch step {
                    case 0: lessonsStep
                    case 1: dateStep
                    case 2: reviewStep
                    case 3: pinStep
                    default: codeStep
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(step)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
                footer
            }
            .padding(.horizontal, 32).padding(.vertical, 28)
            .frame(maxWidth: 820, maxHeight: .infinity)
            .mojCard()
            .reveal(0.1)
        }
        .padding(.horizontal, 30).padding(.vertical, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.out(0.4), value: step)
        .overlay {
            if confirmStart {
                ConfirmCard(title: "ابدأ الفترة؟", message: "من هنا القفل شغال لين تخلص الدروس أو يوصل موعد النهاية أو يلغيه الشخص الثاني.",
                            confirm: "ابدأ", cancel: "رجوع", confirmKind: .teal, onConfirm: start, onCancel: { confirmStart = false })
            }
        }
    }

    // MARK: الخطوات فوق

    private var stepper: some View {
        HStack(spacing: 10) {
            ForEach(titles.indices, id: \.self) { i in
                let done = i < step, on = i == step
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(done ? Moj.tealButton : on ? Moj.primary : Color.clear)
                        if !done && !on { Circle().strokeBorder(Moj.outline, lineWidth: 1.5) }
                        if done {
                            Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                .transition(.scale(scale: 0.2).combined(with: .opacity))
                        } else {
                            Text(AR.n(i + 1)).font(MojFont.text(13.5, .semibold)).foregroundStyle(on ? Moj.onPrimary : Moj.inkSecondary)
                        }
                    }
                    .frame(width: 30, height: 30)
                    Text(titles[i]).font(MojFont.text(14, on ? .medium : .regular)).foregroundStyle(on ? Moj.ink : Moj.muted)
                    if i < titles.count - 1 {
                        Capsule().fill(done ? Moj.tealButton : Moj.track).frame(width: 28, height: 2)
                    }
                }
            }
        }
        .animation(Motion.spring, value: step)
    }

    private func heading(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).mojDisplay(30, .semibold)
            Text(sub).mojText(14.5, .regular, Moj.muted)
        }
    }

    // MARK: ١. الدروس

    private var lessonsStep: some View {
        let all = model.catalog?.allLessons.map(\.key) ?? []
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom) {
                heading("وش بتذاكر في الفترة؟", "اختر المواد والدروس. اللي ما تختاره ما يدخل في شرط فك القفل")
                Spacer(minLength: 12)
                Text("\(AR.n(selected.count)) من \(AR.n(all.count)) درس مختار").mojText(14, .regular, Moj.tealText)
            }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array((model.catalog?.subjects ?? []).enumerated()), id: \.element.id) { i, s in subjectBox(s).reveal(Motion.stagger(i, base: 0.1)) }
                }
            }
            .scrollIndicators(.automatic)
        }
        .onAppear {
            if selected.isEmpty { selected = Set(model.catalog?.allLessons.filter { $0.lesson.completed != true }.map(\.key) ?? all) }
            if openSubjects.isEmpty, let first = model.catalog?.subjects.first { openSubjects = [first.id] }
        }
    }

    private func subjectBox(_ s: Subject) -> some View {
        let keys = s.units.flatMap { u in u.lessons.map { LessonKey.make(s.id, $0.id) } }
        let count = keys.filter(selected.contains).count
        let state: CheckState = count == 0 ? .off : count == keys.count ? .on : .mixed
        let open = openSubjects.contains(s.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    if state == .on { selected.subtract(keys) } else { selected.formUnion(keys) }
                } label: {
                    HStack(spacing: 12) {
                        CheckBox(state: state, size: 24, radius: 7)
                        SubjectIcon(subjectId: s.id, size: 34, filled: state != .off)
                            .animation(Motion.spring, value: state)
                        Text(s.name).mojDisplay(19, .semibold, SubjectStyle.tint(s.id).text)
                        if !s.hasTests { Chip(text: "بدون اختبارات", tint: SubjectStyle.tint(s.id)) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.name)
                .accessibilityValue(state == .on ? "مختارة" : state == .off ? "مو مختارة" : "بعضها")
                Spacer()
                Text("\(AR.n(count)) من \(AR.n(keys.count))").mojText(13, .regular, Moj.muted)
                Button(open ? "إخفاء الدروس" : "عرض الدروس") {
                    withAnimation(Motion.out(0.4)) {
                        if open { openSubjects.remove(s.id) } else { openSubjects.insert(s.id) }
                    }
                }
                .buttonStyle(.plain)
                .font(MojFont.text(13.5))
                .foregroundStyle(SubjectStyle.tint(s.id).text)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            if open {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
                    ForEach(s.units) { u in
                        ForEach(u.lessons) { l in
                            let k = LessonKey.make(s.id, l.id)
                            let on = selected.contains(k)
                            Button {
                                if on { selected.remove(k) } else { selected.insert(k) }
                            } label: {
                                HStack(spacing: 8) {
                                    CheckBox(state: on ? .on : .off, size: 20, radius: 6)
                                    Text(l.title).mojText(14, .regular, l.completed == true ? Moj.muted : Moj.ink).lineLimit(1)
                                    if l.completed == true { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Moj.muted) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.leading, 36)
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(state == .off ? Moj.surfaceSoft : SubjectStyle.tint(s.id).soft.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Moj.line, lineWidth: 1))
        .environment(\.mojTint, SubjectStyle.tint(s.id))
        .animation(Motion.spring, value: state)
    }

    // MARK: ٢. الموعد

    private var startMoment: Date { startNow ? (model.core?.now ?? Date()) : startDate }

    private var deadline: Date { deadlineDay }

    private var dateStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("متى تخلص الفترة؟", "حط موعد الاختبارات. ما تقدر تغيره بعد ما تبدأ")
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("موعد النهاية").mojText(14, .regular, Moj.muted)
                    MonthCalendar(month: $shownMonth, selection: $deadlineDay, rangeStart: Calendar.current.startOfDay(for: startMoment))
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    Text("البداية").mojText(14, .regular, Moj.muted)
                    HStack(spacing: 2) {
                        pill("الحين", on: startNow) { startNow = true }
                        pill("تاريخ ثاني", on: !startNow) { startNow = false }
                    }
                    .padding(4)
                    .mojCard(radius: 999)
                    if !startNow {
                        DatePicker("", selection: $startDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden()
                            .datePickerStyle(.field)
                            .environment(\.locale, Locale(identifier: "ar"))
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
                    }
                    (Text("القفل ينتهي لما تخلص كل الدروس ") + Text("أو").font(MojFont.text(15.5, .bold)) + Text(" يوصل ") + Text(AR.date(deadline)).font(MojFont.text(15.5, .bold)) + Text("، أيهم أول."))
                        .mojText(15.5, .regular, Moj.tealDeep)
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.mint))
                        .padding(.top, 8)
                    Text("الجهاز ينفتح في البريك (كل \(AR.n(Int(model.settings.studyMinutes))) دقيقة) ووقت الأكل (\(mealsWord) باليوم)، والشخص الثاني يقدر يوقف القفل مؤقتاً أو يلغيه.")
                        .mojText(14, .regular, Moj.inkSecondary)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.surfaceSoft))
                }
                .frame(maxWidth: .infinity)
            }
            if !deadlineValid {
                Text("موعد النهاية لازم يكون بعد البداية.").mojText(14, .medium, Moj.mistakeText)
            }
        }
    }

    private var deadlineValid: Bool { deadline.timeIntervalSince(startMoment) >= 3600 }

    private var mealsWord: String {
        switch model.settings.mealsPerDay {
        case 1: return "مرة"
        case 2: return "مرتين"
        default: return "\(AR.n(model.settings.mealsPerDay)) مرات"
        }
    }

    private func pill(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.tab) { action() } } label: {
            Text(title)
                .font(MojFont.text(14, on ? .medium : .regular))
                .foregroundStyle(on ? Moj.tealDeep : Moj.muted)
                .padding(.horizontal, 16).frame(minHeight: 36)
                .background(Capsule().fill(on ? Moj.mint : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: ٣. المراجعة

    private var reviewStep: some View {
        let subjects = Set(selected.map(LessonKey.subjectId)).count
        let days = max(1, Int(ceil(deadline.timeIntervalSince(startMoment) / 86400)))
        let perDay = Double(selected.count) / Double(days)
        let st = model.settings
        let from = startNow ? "الحين" : AR.date(startDate, style: "EEEE d MMMM، h:mm a")
        return VStack(alignment: .leading, spacing: 18) {
            heading("راجع قبل ما تسلّم", "بعد هذي الخطوة يكمل الشخص الثاني")
            HStack(spacing: 12) {
                reviewTile("المواد", AR.n(subjects))
                reviewTile("الدروس", AR.n(selected.count))
                reviewTile("الأيام", AR.n(days))
                reviewTile("المطلوب باليوم", AR.digits(String(format: "%.1f", perDay)).replacingOccurrences(of: ".", with: "٫") + " درس", highlight: true)
            }
            (Text("من ") + Text(from).font(MojFont.text(15, .bold)) + Text(" إلى ") + Text(AR.date(deadline, style: "EEEE d MMMM y")).font(MojFont.text(15, .bold))
             + Text("، بريك \(AR.minutesWord(Int(st.shortBreakMinutes))) كل \(AR.n(Int(st.studyMinutes))) دقيقة، وكل \(ordinal(st.longBreakEvery)) بريك \(AR.minutesWord(Int(st.longBreakMinutes)))، وقت الأكل \(mealsWord) باليوم، \(AR.minutesWord(Int(st.mealMinutes)))"))
                .mojText(15)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18).padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.surfaceSoft))
            SetupMusicRow()
            Spacer(minLength: 0)
            Text("سلّم الجهاز للشخص الثاني عشان يحط الرقم السري وكود الطوارئ")
                .mojText(15, .regular, Moj.sandText)
                .padding(.horizontal, 18).padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.sand))
        }
    }

    private func reviewTile(_ label: String, _ value: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).mojText(13, .regular, highlight ? Moj.tealDeep : Moj.muted)
            Text(value).mojDisplay(36, .bold, highlight ? Moj.tealDeep : Moj.ink).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(highlight ? Moj.mint : Moj.surfaceSoft))
    }

    private func ordinal(_ n: Int) -> String {
        ["", "أول", "ثاني", "ثالث", "رابع", "خامس", "سادس", "سابع", "ثامن", "تاسع", "عاشر"][max(1, min(10, n))]
    }

    // MARK: ٤. الرقم السري

    private var pinStep: some View {
        let minDigits = model.settings.pinMinDigits
        let saved = model.core?.hasPin == true && pinFirst == nil && pin.isEmpty
        return HStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 10) {
                Text(pinFirst == nil ? "حط الرقم السري" : "أكّد الرقم السري").mojDisplay(32, .bold)
                Text("أرقام تختارها أنت، \(AR.n(minDigits)) أرقام على الأقل. الطالب ما يشوفها، وبها توقف القفل مؤقتاً أو تلغيه.")
                    .mojText(15, .regular, Moj.muted)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                PinDots(count: max(minDigits, pin.count), filled: pin.count)
                    .padding(.vertical, 14)
                    .modifier(Shake(animatableData: pinShake))
                Text(pinMessage ?? (saved ? "الرقم محفوظ. تقدر تكمل." : pinFirst == nil ? "اكتب الرقم ثم «تم»" : "اكتبه مرة ثانية"))
                    .mojText(14, pinIsError ? .medium : .regular, pinIsError ? Moj.mistakeText : (saved ? Moj.tealText : Moj.muted))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Keypad(order: pinOrder, onDigit: { d in
                pinMessage = nil; pinIsError = false
                if pin.count < 12 { pin.append(String(d)) }
            }, onDelete: {
                if !pin.isEmpty { pin.removeLast() }
            }, onOK: submitPin)
            .frame(width: 300)
        }
        .frame(maxHeight: .infinity)
        .background(DigitKeyCatcher(onDigit: { d in if pin.count < 12 { pin.append(String(d)); pinMessage = nil; pinIsError = false } },
                                    onDelete: { if !pin.isEmpty { pin.removeLast() } },
                                    onEnter: submitPin))
    }

    private func submitPin() {
        let minDigits = model.settings.pinMinDigits
        guard pin.count >= minDigits else {
            pinError("لازم \(AR.n(minDigits)) أرقام على الأقل")
            return
        }
        guard let first = pinFirst else {
            pinFirst = pin; pin = ""; pinMessage = nil; pinIsError = false
            pinOrder = Array(0...9).shuffled()
            return
        }
        guard first == pin else {
            pinFirst = nil; pin = ""
            pinError("ما تطابق. ابدأ من جديد")
            return
        }
        do {
            try model.perform { try $0.setPin(pin) }
            pinFirst = nil; pin = ""; pinMessage = nil; pinIsError = false
            step = 4
        } catch EngineError.invalidPin {
            pinFirst = nil; pin = ""
            pinError("لازم \(AR.n(minDigits)) أرقام على الأقل")
        } catch {
            pinFirst = nil; pin = ""
            pinError("ما قدرت أحفظ الرقم: الحارس ما يرد. سكّر التطبيق وافتحه من جديد.")
        }
    }

    private func pinError(_ text: String) {
        pinMessage = text
        pinIsError = true
        withAnimation(.easeOut(duration: 0.4)) { pinShake += 1 }
        NSSound.beep()
    }

    // MARK: ٥. كود الطوارئ

    private var codeStep: some View {
        HStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 10) {
                Text("كود الطوارئ").mojDisplay(32, .bold)
                Text("امسح الرمز بتطبيق مصادقة في جوالك (مثل Google Authenticator). لو كنت بعيد، تعطي الطالب الكود اللي يطلع بالاتصال، وكل كود يشتغل مرة وحدة.")
                    .mojText(15, .regular, Moj.muted)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                Text("اكتب الكود اللي طلع عندك عشان نتأكد إنه يشتغل:").mojText(14, .regular, Moj.inkSecondary).padding(.top, 10)
                HStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { i in
                        let chars = Array(code)
                        Text(i < chars.count ? AR.digits(String(chars[i])) : "")
                            .mojDisplay(24, .bold)
                            .frame(width: 42, height: 52)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(i == chars.count ? Moj.ink : (codeOK ? Moj.tealButton : Moj.outline), lineWidth: 1.5))
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if let secretError {
                        Text(secretError).mojText(14, .medium, Moj.mistakeText)
                    } else if codeOK {
                        Text("الكود يشتغل ✓").mojText(14, .medium, Moj.tealText)
                    } else if codeError {
                        Text("الكود غلط. تأكد من وقت الجوال وجرّب الكود الجديد.").mojText(14, .medium, Moj.mistakeText)
                    } else {
                        Text("اكتب ٦ أرقام، ثم «تحقق»").mojText(14, .regular, Moj.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white)
                    RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color(nsColor: NSColor(hex: 0xE1ECEA)), lineWidth: 1)
                    if let s = secret, let img = QR.make(s.url) {
                        Image(nsImage: img).interpolation(.none).resizable().padding(14)
                    } else if secretError == nil {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 200, height: 200)
                .accessibilityLabel("رمز QR لكود الطوارئ")
                if let s = secret {
                    Text(groups(s.secret)).font(.system(size: 13, design: .monospaced)).foregroundStyle(Moj.muted)
                        .environment(\.layoutDirection, .leftToRight)
                        .textSelection(.enabled)
                }
                Keypad(order: [1, 2, 3, 4, 5, 6, 7, 8, 9, 0], okLabel: "تحقق", keyHeight: 46, spacing: 8,
                       onDigit: typeCode, onDelete: deleteCode, onOK: checkCode)
                    .frame(width: 240)
            }
        }
        .frame(maxHeight: .infinity)
        .background(DigitKeyCatcher(onDigit: typeCode, onDelete: deleteCode, onEnter: checkCode))
        .onAppear(perform: makeSecret)
    }

    private func makeSecret() {
        guard secret == nil else { return }
        do { secret = try model.core?.createEmergencySecret(); secretError = nil }
        catch { secretError = "ما قدرت أجهز كود الطوارئ: الحارس ما يرد. سكّر التطبيق وافتحه من جديد." }
    }

    private func typeCode(_ d: Int) {
        codeError = false
        if codeOK { codeOK = false }
        if code.count < 6 { code.append(String(d)) }
        if code.count == 6 { checkCode() }
    }

    private func deleteCode() {
        codeOK = false; codeError = false
        if !code.isEmpty { code.removeLast() }
    }

    private func groups(_ s: String) -> String {
        stride(from: 0, to: s.count, by: 4).map { i in
            let a = s.index(s.startIndex, offsetBy: i), b = s.index(a, offsetBy: min(4, s.count - i))
            return String(s[a..<b])
        }.joined(separator: " ")
    }

    private func checkCode() {
        guard code.count == 6 else { codeError = true; return }
        var ok = false
        model.perform { ok = $0.confirmEmergencyCode(code) }
        codeOK = ok
        codeError = !ok
        if !ok { code = "" }
    }

    // MARK: الأزرار

    private var nextDisabled: Bool {
        switch step {
        case 0: return selected.isEmpty
        case 1: return !deadlineValid
        case 3: return model.core?.hasPin != true
        case 4: return !codeOK
        default: return false
        }
    }

    private var footer: some View {
        HStack {
            Button("رجوع") { step -= 1 }
                .buttonStyle(.plain)
                .font(MojFont.text(15))
                .foregroundStyle(Moj.muted)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .contentShape(Capsule())
                .disabled(step == 0)
                .opacity(step == 0 ? 0.45 : 1)
            Spacer()
            Button(step == 2 ? "سلّم للشخص الثاني" : step == 4 ? "ابدأ الفترة" : "التالي") {
                if step == 4 { confirmStart = true } else { step += 1 }
            }
            .buttonStyle(SetupNextStyle(final: step == 4))
            .disabled(nextDisabled)
            .keyboardShortcut(step == 3 || step == 4 ? nil : .defaultAction)
        }
        .padding(.top, 6)
    }

    private func start() {
        confirmStart = false
        let order = model.catalog?.allLessons.map(\.key) ?? []
        let lessons = order.filter(selected.contains)
        let config = PeriodConfig(start: startMoment, deadline: deadline,
                                  timeZoneId: TimeZone.current.identifier, lessons: lessons)
        do {
            try model.perform { try $0.startPeriod(config) }
            model.tab = .today
        } catch { NSSound.beep() }
    }
}

/// زر «التالي» في الإعداد: خط العناوين ١٨، ويصير رمادي إذا معطّل.
private struct SetupNextStyle: ButtonStyle {
    var final = false
    func makeBody(configuration: Configuration) -> some View { NextBody(configuration: configuration, final: final) }
    private struct NextBody: View {
        let configuration: Configuration
        let final: Bool
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(MojFont.display(18, .semibold))
                .foregroundStyle(!enabled ? Moj.inkSecondary : final ? Color.white : Moj.onPrimary)
                .padding(.horizontal, 30).frame(minHeight: 54)
                .background(Capsule().fill(!enabled ? Moj.track : final ? Moj.tealButton : Moj.primary))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.spring, value: configuration.isPressed)
        }
    }
}

enum CheckState { case on, off, mixed }

/// مربع اختيار بشكل النموذج.
struct CheckBox: View {
    var state: CheckState
    var size: CGFloat = 24
    var radius: CGFloat = 7
    @Environment(\.mojTint) private var tint
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(state == .off ? Color.clear : tint.solid)
            if state == .off {
                RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Moj.outline, lineWidth: 1.5)
            }
            Image(systemName: state == .mixed ? "minus" : "checkmark")
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(.white)
                .opacity(state == .off ? 0 : 1)
                .scaleEffect(state == .off ? 0.4 : 1)
        }
        .frame(width: size, height: size)
        .animation(Motion.spring, value: state)
    }
}

/// تقويم شهري (الأحد أول الأسبوع). الأيام قبل اليوم معطّلة.
struct MonthCalendar: View {
    @Binding var month: Date
    @Binding var selection: Date
    var rangeStart: Date
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 1
        c.locale = Locale(identifier: "ar")
        return c
    }

    var body: some View {
        let today = cal.startOfDay(for: Date())
        let first = cal.date(from: cal.dateComponents([.year, .month], from: month))!
        let lead = cal.component(.weekday, from: first) - 1
        let count = cal.range(of: .day, in: .month, for: first)!.count
        let cells: [Date?] = Array(repeating: nil, count: lead) + (0..<count).map { cal.date(byAdding: .day, value: $0, to: first) }
        let canGoBack = first > cal.date(from: cal.dateComponents([.year, .month], from: today))!
        VStack(spacing: 10) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)) }
                    .buttonStyle(.plain).frame(width: 32, height: 32).contentShape(Rectangle())
                    .disabled(!canGoBack).opacity(canGoBack ? 1 : 0.3)
                    .accessibilityLabel("الشهر السابق")
                Spacer()
                Text(AR.date(first, style: "MMMM y")).mojDisplay(18, .bold)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)) }
                    .buttonStyle(.plain).frame(width: 32, height: 32).contentShape(Rectangle())
                    .accessibilityLabel("الشهر الجاي")
            }
            .foregroundStyle(Moj.ink)
            let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
            LazyVGrid(columns: cols, spacing: 4) {
                ForEach(["أحد", "إثن", "ثلا", "أرب", "خمي", "جمع", "سبت"], id: \.self) { d in
                    Text(d).mojText(13, .regular, Moj.muted)
                }
            }
            LazyVGrid(columns: cols, spacing: 4) {
                ForEach(cells.indices, id: \.self) { i in
                    if let d = cells[i] { day(d, today: today) } else { Color.clear.frame(height: 34) }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.surfaceSoft))
    }

    private func shift(_ n: Int) {
        if let m = cal.date(byAdding: .month, value: n, to: month) { withAnimation(Motion.out(0.3)) { month = m } }
    }

    private func day(_ d: Date, today: Date) -> some View {
        let past = d <= today
        let sel = cal.isDate(d, inSameDayAs: selection)
        let isToday = cal.isDate(d, inSameDayAs: today)
        let inRange = d > rangeStart && d < selection
        return Button { selection = d } label: {
            Text(AR.n(cal.component(.day, from: d)))
                .font(MojFont.text(14, sel ? .semibold : .regular))
                .foregroundStyle(sel ? Moj.onPrimary : past ? Moj.faint : Moj.ink)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(sel ? Moj.primary : inRange ? Moj.mint : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isToday && !sel ? Moj.tealButton : Color.clear, lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(past)
        .accessibilityLabel(AR.date(d))
    }
}

enum QR {
    static func make(_ text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let rep = NSCIImageRep(ciImage: out)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }
}

/// الموسيقى تنحط هنا قبل القفل، وبعدها تشتغل من «الأدوات».
struct SetupMusicRow: View {
    @State private var music = MusicPlayer.shared

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "music.note.list").font(.system(size: 18)).foregroundStyle(Moj.tealText)
                .frame(width: 44, height: 44).background(Circle().fill(Moj.mint))
            VStack(alignment: .leading, spacing: 2) {
                Text("الموسيقى").mojText(15, .medium)
                Text(music.tracks.isEmpty ? "حط ملفات أو مجلد صوت الحين، وتشغّلها بعد القفل من «الأدوات»"
                     : "\(AR.n(music.tracks.count)) مقطع جاهز، تشغّلها من «الأدوات»")
                    .mojText(13, .regular, Moj.muted)
            }
            Spacer()
            if !music.tracks.isEmpty {
                Button("امسحها") { music.removeAll() }.buttonStyle(.moj(.ghost, size: 14, height: 40))
            }
            Button(music.tracks.isEmpty ? "اختر موسيقى" : "أضف") { pick() }.buttonStyle(.moj(.soft, size: 14, height: 40))
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.surfaceSoft))
    }

    private func pick() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.canChooseFiles = true
        p.allowedContentTypes = [.audio, .folder]
        p.prompt = "أضف"
        p.message = "اختر ملفات صوت أو مجلد فيه موسيقى"
        if p.runModal() == .OK { music.importItems(p.urls) }
    }
}
