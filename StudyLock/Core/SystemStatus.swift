import SwiftUI
import IOKit.ps
import CoreWLAN
import CoreAudio
import AudioToolbox
import CoreLocation
import IOBluetooth
import Observation

/// الساعة والبطارية والواي فاي والصوت، لأن شريط النظام مخفي وقت القفل.
@MainActor
@Observable
final class SystemStatus: NSObject, CLLocationManagerDelegate {
    static let shared = SystemStatus()

    var batteryPercent: Int?
    var charging = false
    var wifiOn = false
    var ssid: String?
    var rssi: Int = 0
    var networks: [WiFiNetwork] = []
    var scanning = false
    var joinError: String?
    var volume: Float = 0.5
    var outputs: [AudioOutput] = []
    var currentOutput: AudioDeviceID = 0

    private var timer: Timer?
    private let location = CLLocationManager()

    struct WiFiNetwork: Identifiable, Hashable {
        var id: String { ssid }
        let ssid: String
        let rssi: Int
        let secure: Bool
        let network: CWNetwork
    }

    struct AudioOutput: Identifiable, Hashable {
        let id: AudioDeviceID
        let name: String
    }

    func start() {
        // macOS يطلب إذن الموقع عشان يعرض أسماء الشبكات.
        location.delegate = self
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {}

    func refresh() {
        refreshBattery()
        refreshWiFi()
        refreshAudio()
    }

    // MARK: البطارية

    private func refreshBattery() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { batteryPercent = nil; return }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any] else { continue }
            if let cap = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 {
                batteryPercent = cap * 100 / max
                charging = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
                return
            }
        }
        batteryPercent = nil
    }

    // MARK: الواي فاي

    private var iface: CWInterface? { CWWiFiClient.shared().interface() }

    private func refreshWiFi() {
        guard let i = iface else { wifiOn = false; return }
        wifiOn = i.powerOn()
        ssid = i.ssid()
        rssi = i.rssiValue()
    }

    func scan() {
        guard let i = iface else { return }
        scanning = true
        joinError = nil
        Task.detached {
            let found = (try? i.scanForNetworks(withName: nil)) ?? []
            await MainActor.run { self.applyScan(found) }
        }
    }

    private func applyScan(_ found: Set<CWNetwork>) {
        do {
            var bySSID: [String: WiFiNetwork] = [:]
            for n in found {
                guard let name = n.ssid, !name.isEmpty else { continue }
                let item = WiFiNetwork(ssid: name, rssi: n.rssiValue, secure: !n.supportsSecurity(.none), network: n)
                if let old = bySSID[name], old.rssi >= item.rssi { continue }
                bySSID[name] = item
            }
            networks = bySSID.values.sorted { $0.rssi > $1.rssi }
            scanning = false
        }
    }

    func join(_ n: WiFiNetwork, password: String?) {
        guard let i = iface else { return }
        do {
            try i.associate(to: n.network, password: password)
            joinError = nil
            refreshWiFi()
        } catch {
            joinError = "ما قدرنا نتصل. تأكد من كلمة السر."
        }
    }

    func setWiFi(on: Bool) {
        try? iface?.setPower(on)
        refreshWiFi()
    }

    var wifiBars: Int {
        guard wifiOn, ssid != nil else { return 0 }
        switch rssi { case ..<(-80): return 1; case ..<(-67): return 2; default: return 3 }
    }

    // MARK: الصوت

    private func refreshAudio() {
        currentOutput = Self.defaultOutput()
        volume = Self.getVolume(currentOutput) ?? volume
        outputs = Self.outputDevices()
    }

    func setVolume(_ v: Float) {
        volume = v
        Self.setVolume(currentOutput, v)
    }

    func setOutput(_ id: AudioDeviceID) {
        var dev = id
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &dev)
        refreshAudio()
    }

    nonisolated static func defaultOutput() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    nonisolated static func getVolume(_ id: AudioDeviceID) -> Float? {
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(id, &addr) == true else { return nil }
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    nonisolated static func setVolume(_ id: AudioDeviceID, _ value: Float) {
        var v = Float32(max(0, min(1, value)))
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(id, &addr) == true else { return }
        AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
    }

    nonisolated static func outputDevices() -> [AudioOutput] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var sAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                   mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var sSize: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &sAddr, 0, nil, &sSize)
            guard sSize > 0 else { return nil }
            var nAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                   mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var name: Unmanaged<CFString>?
            var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            AudioObjectGetPropertyData(id, &nAddr, 0, nil, &nSize, &name)
            return AudioOutput(id: id, name: (name?.takeRetainedValue() as String?) ?? "مخرج صوت")
        }
    }
}

// MARK: - الواجهة

struct StatusCluster: View {
    /// في الشريط الجانبي المضغوط: عمود بدل صف.
    var vertical = false
    var battery = true
    @State private var status = SystemStatus.shared
    @State private var showWiFi = false
    @State private var showSound = false
    @State private var showBT = false

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 0))
        VStack(alignment: vertical ? .center : .leading, spacing: 4) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(AR.time(ctx.date)).font(MojFont.display(vertical ? 15 : 22, .semibold)).monospacedDigit()
                    .foregroundStyle(Moj.ink)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, vertical ? 0 : 8)
            layout {
                Button { showWiFi.toggle(); if showWiFi { status.scan() } } label: {
                    Image(systemName: status.wifiOn ? (status.wifiBars > 0 ? "wifi" : "wifi.exclamationmark") : "wifi.slash")
                        .frame(width: 34, height: 34).contentShape(Circle())
                }
                .buttonStyle(PressScale())
                .help("الواي فاي")
                .accessibilityLabel("الواي فاي")
                .popover(isPresented: $showWiFi, arrowEdge: .trailing) { WiFiPopover().environment(\.layoutDirection, .rightToLeft) }
                Button { showSound.toggle() } label: {
                    Image(systemName: status.volume < 0.01 ? "speaker.slash" : (status.volume < 0.5 ? "speaker.wave.1" : "speaker.wave.2"))
                        .frame(width: 34, height: 34).contentShape(Circle())
                }
                .buttonStyle(PressScale())
                .help("الصوت")
                .accessibilityLabel("الصوت")
                .popover(isPresented: $showSound, arrowEdge: .trailing) { SoundPopover().environment(\.layoutDirection, .rightToLeft) }
                Button { showBT.toggle() } label: {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .frame(width: 34, height: 34).contentShape(Circle())
                }
                .buttonStyle(PressScale())
                .help("البلوتوث")
                .accessibilityLabel("البلوتوث")
                .popover(isPresented: $showBT, arrowEdge: .trailing) { BluetoothPopover().environment(\.layoutDirection, .rightToLeft) }
                if battery, let b = status.batteryPercent {
                    HStack(spacing: 4) {
                        Image(systemName: batteryIcon(b)).font(.system(size: 15, weight: .regular))
                        if !vertical { Text(AR.percent(Double(b))).font(MojFont.text(13)) }
                    }
                    .frame(minHeight: 34)
                    .padding(.horizontal, vertical ? 0 : 6)
                    .help("البطارية \(AR.percent(Double(b)))")
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("البطارية \(AR.percent(Double(b)))")
                }
            }
            .font(.system(size: 15, weight: .regular))
            .foregroundStyle(Moj.muted)
        }
        .fixedSize()
    }

    private func batteryIcon(_ b: Int) -> String {
        if status.charging { return "battery.100.bolt" }
        switch b { case ..<13: return "battery.0"; case ..<38: return "battery.25"; case ..<63: return "battery.50"; case ..<88: return "battery.75"; default: return "battery.100" }
    }
}

struct WiFiPopover: View {
    @State private var status = SystemStatus.shared
    @State private var joining: SystemStatus.WiFiNetwork?
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("الواي فاي").mojText(16, .semibold)
                Spacer()
                Toggle("", isOn: Binding(get: { status.wifiOn }, set: { status.setWiFi(on: $0) })).toggleStyle(.switch).labelsHidden()
            }
            if let s = status.ssid { Text("متصل: \(s)").mojText(14, .regular, Moj.tealText) }
            Divider()
            if status.scanning { ProgressView().controlSize(.small) }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(status.networks) { n in
                        Button {
                            if n.secure { joining = n; password = "" } else { status.join(n, password: nil) }
                        } label: {
                            HStack {
                                Image(systemName: "wifi")
                                Text(n.ssid).mojText(14)
                                Spacer()
                                if n.secure { Image(systemName: "lock.fill").font(.system(size: 11)) }
                            }
                            .padding(.vertical, 6).padding(.horizontal, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if !status.scanning && status.networks.isEmpty {
                        Text("ما لقينا شبكات. لو الأسماء ما تظهر، فعّل إذن الموقع لموج من حساب المدير.").mojText(13, .regular, Moj.muted)
                    }
                }
            }
            .frame(maxHeight: 260)
            if let n = joining {
                VStack(alignment: .leading, spacing: 8) {
                    Text("كلمة سر \(n.ssid)").mojText(14, .medium)
                    SecureField("", text: $password).textFieldStyle(.roundedBorder)
                    HStack {
                        Button("اتصل") { status.join(n, password: password); joining = nil }.buttonStyle(.moj(.primary, size: 14, height: 36))
                        Button("إلغاء") { joining = nil }.buttonStyle(.moj(.ghost, size: 14, height: 36))
                    }
                }
            }
            if let e = status.joinError { Text(e).mojText(13, .regular, Moj.danger) }
        }
        .padding(16)
        .frame(width: 320)
    }
}

struct SoundPopover: View {
    @State private var status = SystemStatus.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("الصوت").mojText(16, .semibold)
            HStack {
                Image(systemName: "speaker.fill")
                Slider(value: Binding(get: { Double(status.volume) }, set: { status.setVolume(Float($0)) }), in: 0...1)
                Image(systemName: "speaker.wave.3.fill")
            }
            .environment(\.layoutDirection, .leftToRight)
            Divider()
            Text("المخرج").mojText(13, .medium, Moj.muted)
            ForEach(status.outputs) { o in
                Button { status.setOutput(o.id) } label: {
                    HStack {
                        Image(systemName: o.id == status.currentOutput ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(o.id == status.currentOutput ? Moj.tealText : Moj.outline)
                        Text(o.name).mojText(14)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}

// MARK: - البلوتوث

/// الأجهزة المقترنة (سماعات، فأرة، كيبورد): اتصال وفصل من داخل القفل، لأن إعدادات النظام مقفلة.
@MainActor @Observable
final class BluetoothStatus {
    static let shared = BluetoothStatus()

    struct Device: Identifiable, Hashable {
        let id: String
        let name: String
        let connected: Bool
        let icon: String
    }

    var powered = false
    var devices: [Device] = []
    var busy: String?
    var error: String?

    func refresh() {
        powered = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        devices = paired.map { d in
            Device(id: d.addressString ?? UUID().uuidString, name: d.name ?? d.addressString ?? "جهاز",
                   connected: d.isConnected(), icon: Self.icon(d))
        }
        .sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
    }

    func toggle(_ dev: Device) {
        guard let d = IOBluetoothDevice(addressString: dev.id) else { return }
        busy = dev.id
        error = nil
        Task.detached {
            let r: IOReturn = dev.connected ? d.closeConnection() : d.openConnection()
            await MainActor.run {
                self.busy = nil
                if r != kIOReturnSuccess { self.error = dev.connected ? "ما قدرنا نفصل \(dev.name)" : "ما قدرنا نوصل \(dev.name). تأكد إنه شغال وقريب." }
                self.refresh()
            }
        }
    }

    private static func icon(_ d: IOBluetoothDevice) -> String {
        let n = (d.name ?? "").lowercased()
        if n.contains("airpods") || n.contains("buds") || n.contains("headphone") || n.contains("سماع") { return "headphones" }
        if n.contains("mouse") || n.contains("ماوس") || n.contains("فأرة") { return "computermouse" }
        if n.contains("keyboard") || n.contains("كيبورد") { return "keyboard" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("speaker") || n.contains("سبيكر") { return "hifispeaker" }
        return "dot.radiowaves.left.and.right"
    }
}

struct BluetoothPopover: View {
    @State private var bt = BluetoothStatus.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("البلوتوث").mojText(16, .semibold)
                Spacer()
                Text(bt.powered ? "شغال" : "مطفي").mojText(13, .regular, bt.powered ? Moj.tealText : Moj.muted)
            }
            Divider()
            if !bt.powered {
                Text("البلوتوث مطفي. شغّله من حساب المدير قبل القفل.").mojText(13, .regular, Moj.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else if bt.devices.isEmpty {
                Text("ما فيه أجهزة مقترنة. الاقتران الأول يكون من إعدادات النظام قبل القفل.").mojText(13, .regular, Moj.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("الأجهزة المقترنة").mojText(13, .medium, Moj.muted)
                ForEach(bt.devices) { d in
                    Button { bt.toggle(d) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: d.icon).frame(width: 22).foregroundStyle(d.connected ? Moj.tealText : Moj.muted)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(d.name).mojText(14).lineLimit(1)
                                Text(d.connected ? "متصل" : "غير متصل").mojText(12.5, .regular, d.connected ? Moj.tealText : Moj.muted)
                            }
                            Spacer()
                            if bt.busy == d.id { ProgressView().controlSize(.small) }
                            else { Text(d.connected ? "افصل" : "وصّل").mojText(13, .medium, Moj.tealText) }
                        }
                        .padding(.vertical, 6).padding(.horizontal, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(bt.busy != nil)
                }
            }
            if let e = bt.error { Text(e).mojText(13, .regular, Moj.danger).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { bt.refresh() }
    }
}
