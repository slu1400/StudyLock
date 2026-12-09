import SwiftUI

/// أول تشغيل: الحارس مو مثبت. زر واحد يثبته على نفس الحساب.
struct GuardInstallView: View {
    @State private var working = false
    @State private var message: String?
    @State private var isError = false

    var body: some View {
        VStack(spacing: 26) {
            MojLogo(size: 84).reveal()
            VStack(spacing: 12) {
                Text("خطوة وحدة قبل البداية").mojDisplay(36, .semibold).multilineTextAlignment(.center)
                Text("موج يحتاج يثبّت «الحارس»، وهو اللي يمنع إغلاق التطبيق ويحفظ الوقت والرقم السري. بيطلب منك كلمة سر الماك مرة وحدة.")
                    .mojText(17, .regular, Moj.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 560)
            .reveal(0.06)

            VStack(alignment: .leading, spacing: 12) {
                row("checkmark.shield", "يشتغل على نفس حسابك، ما تحتاج حساب ثاني.")
                row("lock", "بعد ما تبدأ الفترة، ما تقدر تطلع إلا بالرقم السري أو بكود الطوارئ.")
                row("terminal", "طول الفترة: Terminal ومراقب النشاط ممنوعة.")
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .mojCard(radius: 28)
            .reveal(0.1)

            Button {
                Task { await install() }
            } label: {
                HStack(spacing: 10) {
                    if working { ProgressView().controlSize(.small) }
                    Text(working ? "جاري التثبيت…" : "ثبّت الحارس").font(MojFont.display(18, .semibold))
                }
                .foregroundStyle(Moj.onPrimary)
                .padding(.horizontal, 34).frame(height: 54)
                .background(Capsule().fill(Moj.primary))
                .opacity(working ? 0.6 : 1)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(working)
            .reveal(0.14)

            if let message {
                Text(message)
                    .mojText(14, .regular, isError ? Moj.danger : Moj.tealDeep)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .frame(maxWidth: 560)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Moj.mint)
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Moj.tealDeep)
            }
            .frame(width: 34, height: 34)
            Text(text).mojText(15, .regular, Moj.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    @MainActor
    private func install() async {
        message = nil
        isError = false
        guard let pack = GuardInstaller.findPack() ?? GuardInstaller.choosePack() else {
            isError = true
            message = "ما لقيت ملف الإجابات. افتح ملف الـDMG وجرّب مرة ثانية."
            return
        }
        working = true
        defer { working = false }
        do {
            try await GuardInstaller.install(pack: pack)
            message = "تم. الحارس شغال."
            _ = GuardInstaller.relaunchFromApplicationsIfNeeded()
        } catch GuardInstaller.InstallError.cancelled {
            isError = true
            message = "ألغيت. اضغط «ثبّت الحارس» لما تكون جاهز."
        } catch GuardInstaller.InstallError.failed(let text) {
            isError = true
            message = "التثبيت ما نجح: \(text)"
        } catch {
            isError = true
            message = "التثبيت ما نجح: \(error.localizedDescription)"
        }
    }
}
