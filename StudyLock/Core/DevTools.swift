#if DEV_ESCAPE
import SwiftUI

/// أدوات نسخة التطوير (Ctrl+Option+Cmd+Shift+D). ما تنبني في نسخة الإصدار.
struct DevPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("أدوات التطوير").font(.system(size: 14, weight: .bold))
                Spacer()
                Button("✕") { model.showDevPanel = false }.buttonStyle(.borderless)
            }
            Text("الحالة: \(model.state.phase.rawValue)  |  القفل \(model.kioskBypassed ? "متوقف (المخرج السري)" : "شغال")")
                .font(.system(size: 12, design: .monospaced))
            Text("الوقت: \(model.now.formatted(date: .abbreviated, time: .standard))").font(.system(size: 12, design: .monospaced))
            if let c = model.core?.devCurrentEmergencyCode() {
                Text("كود الطوارئ الحالي: \(c)").font(.system(size: 12, design: .monospaced))
            }
            Divider()
            Text("الساعة المزيفة").font(.system(size: 12, weight: .semibold))
            HStack {
                Button("+١ د") { model.devAdvance(60) }
                Button("+١٠ د") { model.devAdvance(600) }
                Button("+١ س") { model.devAdvance(3600) }
                Button("+١ يوم") { model.devAdvance(86400) }
                Button("+٧ أيام") { model.devAdvance(7 * 86400) }
            }
            HStack {
                Text("السرعة")
                ForEach([1.0, 10, 60, 600], id: \.self) { sp in
                    Button("×\(Int(sp))") { model.fakeClock?.speed = sp }
                }
            }
            Divider()
            HStack {
                Button("+١٠ د مذاكرة") { model.devAddStudy(600) }
                Button("+٤٩ د مذاكرة") { model.devAddStudy(49 * 60) }
            }
            HStack {
                Button(model.kioskBypassed ? "شغّل القفل" : "وقّف القفل") {
                    model.kioskBypassed.toggle()
                    model.onWindowModeChange?()
                }
                Button("مسح الحالة والخروج", role: .destructive) { model.devReset() }
            }
        }
        .buttonStyle(.bordered)
        .font(.system(size: 12))
        .padding(16)
        .frame(width: 460)
        .background(RoundedRectangle(cornerRadius: 16).fill(.regularMaterial))
        .environment(\.layoutDirection, .rightToLeft)
    }
}
#endif
