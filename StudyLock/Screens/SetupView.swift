import SwiftUI
import CoreImage.CIFilterBuiltins

/// الإعداد بخمس خطوات: ثلاث للطالب، واثنتين للشخص الثاني.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    private var step: Int {
        get { model.setupStep }
        nonmutating set { model.setupStep = newValue }
    }
    private var selected: Set<String> {
        get { model.setupSelected }
        nonmutating set { model.setupSelected = newValue }
    }
    @State private var deadline = Calendar.current.date(byAdding: .day, value: 14, to: Date())!
    @State private var startNow = true
    @State private var startDate = Date().addingTimeInterval(3600)
    @State private var pinFirst: String?
    @State private var pinError: String?
    @State private var secret: (secret: String, url: String)?
    @State private var code = ""
    @State private var codeOK = false
    @State private var codeError = false
    @State private var confirmStart = false

    private let titles = ["الدروس", "الموعد", "المراجعة", "الرقم السري", "كود الطوارئ"]

    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 14) {
                MojLogo(size: 44)
                Text("إعداد فترة الاختبارات").mojDisplay(34, .bold)
                Spacer()
                stepDots
            }
            .reveal()
            Group {
                switch step {
                case 0: lessonsStep
                case 1: dateStep
                case 2: reviewStep
                case 3: pinStep
                default: codeStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(step)
            .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .opacity))
            footer
        }
        .padding(36)
        .frame(maxWidth: 1100)
        .animation(Motion.out(0.5), value: step)
        .overlay {
            if confirmStart {
                ConfirmCard(title: "ابدأ الفترة؟", message: "من هنا القفل شغال لين تخلص الدروس أو يوصل موعد النهاية أو يلغيه الشخص الثاني.",
                            confirm: "ابدأ", cancel: "رجوع", confirmKind: .teal, onConfirm: start, onCancel: { confirmStart = false })
            }
        }
    }

    private var stepDots: some View {
        HStack(spacing: 8) {
            ForEach(titles.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    Circle().fill(i <= step ? Moj.ink : Color.clear)
                        .overlay(Circle().strokeBorder(i <= step ? Moj.ink : Moj.outline, lineWidth: 1.5))
                        .frame(width: 10, height: 10)
                    if i == step { Text(titles[i]).mojText(14, .semibold) }
                }
            }
            Text(step < 3 ? "الطالب" : "الشخص الثاني").mojText(13, .medium, Moj.tealDeep)
                .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(Moj.mint))
        }
    }

    // MARK: ١. الدروس

    private var lessonsStep: some View {
        let catalog = model.catalog
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("اختر المواد والدروس اللي بتذاكرها في هذي الفترة").mojText(18, .medium, Moj.inkSecondary)
                Spacer()
                Button(allSelected ? "إلغاء الكل" : "اختر الكل") {
                    selected = allSelected ? [] : Set(catalog?.allLessons.map(\.key) ?? [])
                }.buttonStyle(.mojSoft)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], alignment: .leading, spacing: 16) {
                    ForEach(catalog?.subjects ?? []) { s in subjectBox(s) }
                }
                .padding(4)
            }
        }
    }

    private var allSelected: Bool {
        let all = model.catalog?.allLessons.map(\.key) ?? []
        return !all.isEmpty && Set(all).isSubset(of: selected)
    }

    private func subjectBox(_ s: Subject) -> some View {
        let keys = s.units.flatMap { u in u.lessons.map { LessonKey.make(s.id, $0.id) } }
        let all = Set(keys).isSubset(of: selected)
        return VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { all }, set: { on in
                if on { selected.formUnion(keys) } else { selected.subtract(keys) }
            })) {
                HStack {
                    Text(s.name).mojDisplay(22, .bold)
                    if !s.hasTests { Chip(text: "بدون اختبارات", fill: Moj.surfaceSoft, color: Moj.inkSecondary) }
                }
            }
            .toggleStyle(.checkbox)
            ForEach(s.units) { u in
                Text(u.title).mojText(13, .semibold, Moj.muted).padding(.top, 6)
                ForEach(u.lessons) { l in
                    let k = LessonKey.make(s.id, l.id)
                    Toggle(isOn: Binding(get: { selected.contains(k) }, set: { on in
                        if on { selected.insert(k) } else { selected.remove(k) }
                    })) { Text(l.title).mojText(15) }
                    .toggleStyle(.checkbox)
                    .padding(.leading, 12)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mojCard(radius: 24)
    }

    // MARK: ٢. الموعد

    private var dateStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("موعد النهاية (موعد الاختبارات)").mojText(18, .semibold)
                DatePicker("", selection: $deadline, in: Date().addingTimeInterval(3600)..., displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden().datePickerStyle(.field).font(MojFont.text(16))
            }
            .padding(24).mojCard(radius: 24)
            VStack(alignment: .leading, spacing: 10) {
                Text("البداية").mojText(18, .semibold)
                Segmented(options: [(true, "الحين"), (false, "تاريخ ثاني")], selection: $startNow)
                if !startNow {
                    DatePicker("", selection: $startDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden().datePickerStyle(.field)
                }
            }
            .padding(24).mojCard(radius: 24)
            Text("القفل ينتهي لما تخلص كل الدروس أو يوصل هذا الموعد.").mojText(16, .medium, Moj.tealDeep)
            Spacer()
        }
        .frame(maxWidth: 640, alignment: .leading)
    }

    // MARK: ٣. المراجعة

    private var reviewStep: some View {
        let subjects = Set(selected.map(LessonKey.subjectId)).count
        let start = startNow ? Date() : startDate
        let days = max(1, Int(ceil(deadline.timeIntervalSince(start) / 86400)))
        let perDay = Double(selected.count) / Double(days)
        let short = shortLessons
        return VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
                StatTile(title: "المواد", value: AR.n(subjects))
                StatTile(title: "الدروس", value: AR.n(selected.count))
                StatTile(title: "الأيام", value: AR.n(days))
                StatTile(title: "باليوم تقريباً", value: AR.digits(String(format: "%.1f", perDay)), note: "درس")
            }
            Text("من \(AR.date(start)) إلى \(AR.date(deadline))").mojText(17, .medium, Moj.inkSecondary)
            if !short.isEmpty {
                Text("تنبيه للمبرمج: \(AR.n(short.count)) من الدروس فيها أقل من \(AR.n(model.settings.minQuestionsPerLesson)) أسئلة.")
                    .mojText(14, .medium, Moj.mistakeText)
            }
            Text("الخطوتين الجاية للشخص الثاني. سلّمه الجهاز.").mojText(16, .semibold, Moj.tealDeep)
            Spacer()
        }
    }

    private var shortLessons: [String] {
        guard let c = model.content else { return [] }
        return selected.filter { k in
            guard let ref = c.catalog.lesson(key: k), ref.subject.hasTests else { return false }
            return c.questions(lessonKey: k).count < c.catalog.settings.minQuestionsPerLesson
        }
    }

    // MARK: ٤. الرقم السري

    private var pinStep: some View {
        VStack(spacing: 12) {
            Text(pinFirst == nil ? "اكتب رقم سري" : "أكّد الرقم السري").mojDisplay(30, .bold)
            Text("أرقام بس، \(AR.n(model.settings.pinMinDigits)) على الأقل. محد غيرك يعرفه.").mojText(15, .regular, Moj.muted)
            if let pinError { Text(pinError).mojText(14, .medium, Moj.mistakeText) }
            if model.core?.hasPin == true && pinFirst == nil {
                Text("الرقم محفوظ.").mojText(15, .semibold, Moj.tealText)
            }
            PinPad(mode: .setup, onSuccess: {}, switchToCode: {}, minDigits: model.settings.pinMinDigits) { entered in
                if let f = pinFirst {
                    if f == entered {
                        do { try model.perform { try $0.setPin(entered) }; pinFirst = nil; pinError = nil; step = 4 }
                        catch { pinError = "الرقم لازم يكون \(AR.n(model.settings.pinMinDigits)) أرقام على الأقل"; pinFirst = nil }
                    } else { pinError = "الرقمين مو نفس بعض. ابدأ من جديد."; pinFirst = nil }
                } else { pinFirst = entered; pinError = nil }
            }
            .id(pinFirst ?? "first")
        }
        .frame(maxWidth: 420)
    }

    // MARK: ٥. كود الطوارئ

    private var codeStep: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(spacing: 14) {
                if let s = secret, let img = QR.make(s.url) {
                    Image(nsImage: img).interpolation(.none).resizable().frame(width: 240, height: 240)
                        .padding(16).background(RoundedRectangle(cornerRadius: 24).fill(.white))
                    Text(groups(s.secret)).font(.system(size: 13, design: .monospaced)).foregroundStyle(Moj.muted).textSelection(.disabled)
                } else {
                    ProgressView()
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("امسح الرمز بجوالك").mojDisplay(30, .bold)
                Text("بتطبيق مصادقة مثل Google Authenticator أو Microsoft Authenticator. الكود يتغير كل ٣٠ ثانية، ويشتغل بدون إنترنت، ويقدر يعطيه للطالب بالاتصال لو كان بعيد.")
                    .mojText(15, .regular, Moj.inkSecondary)
                Text("اكتب أول كود يطلع عشان نتأكد إنه يشتغل:").mojText(15, .semibold)
                HStack(spacing: 12) {
                    TextField("٠٠٠٠٠٠", text: $code)
                        .textFieldStyle(.plain).font(MojFont.display(30, .bold)).frame(width: 200)
                        .padding(.horizontal, 16).frame(height: 58)
                        .background(RoundedRectangle(cornerRadius: 18).fill(Moj.surface))
                        .environment(\.layoutDirection, .leftToRight)
                        .onSubmit(checkCode)
                        .modifier(NoWritingTools())
                    Button("تأكد") { checkCode() }.buttonStyle(.mojPrimary)
                }
                if codeOK { Label("الكود يشتغل", systemImage: "checkmark.circle.fill").font(MojFont.text(16, .semibold)).foregroundStyle(Moj.tealText) }
                if codeError { Text("الكود غلط. تأكد من وقت الجوال وجرب الكود الجديد.").mojText(14, .medium, Moj.mistakeText) }
            }
            .frame(maxWidth: 460, alignment: .leading)
        }
        .onAppear { if secret == nil { secret = try? model.core?.createEmergencySecret() } }
    }

    private func groups(_ s: String) -> String {
        stride(from: 0, to: s.count, by: 4).map { i in
            let a = s.index(s.startIndex, offsetBy: i), b = s.index(a, offsetBy: min(4, s.count - i))
            return String(s[a..<b])
        }.joined(separator: " ")
    }

    private func checkCode() {
        let c = AR.latinDigits(code).filter(\.isNumber)
        var ok = false
        model.perform { ok = $0.confirmEmergencyCode(c) }
        codeOK = ok
        codeError = !codeOK
    }

    // MARK: الأزرار

    private var footer: some View {
        HStack {
            if step > 0 { Button("رجوع") { step -= 1 }.buttonStyle(.mojOutline) }
            Spacer()
            switch step {
            case 0: Button("التالي") { step = 1 }.buttonStyle(.mojPrimary).disabled(selected.isEmpty)
            case 1: Button("التالي") { step = 2 }.buttonStyle(.mojPrimary).disabled(deadline <= (startNow ? Date() : startDate))
            case 2: Button("التالي") { step = 3 }.buttonStyle(.mojPrimary)
            case 3: Button("التالي") { step = 4 }.buttonStyle(.mojPrimary).disabled(model.core?.hasPin != true)
            default: Button("ابدأ الفترة") { confirmStart = true }.buttonStyle(.moj(.teal, height: 54)).disabled(!codeOK)
            }
        }
    }

    private func start() {
        confirmStart = false
        let order = model.catalog?.allLessons.map(\.key) ?? []
        let lessons = order.filter(selected.contains)
        let config = PeriodConfig(start: startNow ? (model.core?.now ?? Date()) : startDate, deadline: deadline,
                                  timeZoneId: TimeZone.current.identifier, lessons: lessons)
        do {
            try model.perform { try $0.startPeriod(config) }
            if let first = model.selectedSubjects.first { model.tab = .subject(first.id) }
        } catch { NSSound.beep() }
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
