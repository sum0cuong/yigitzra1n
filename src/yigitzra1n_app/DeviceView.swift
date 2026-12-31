import SwiftUI

struct DeviceView: View {
    @EnvironmentObject var state: AppState
    @State private var wifiSSHBusy: Bool = false
    @State private var showPasswordSheet: Bool = false
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var passwordBusy: Bool = false
    @State private var passwordError: String? = nil
    @State private var securityBanner: String? = nil
    @State private var securityError: String? = nil

    private func chargePercent(_ tel: HardwareTelemetry) -> Int? {
        guard let current = tel.currentCapacity, current >= 0 else { return nil }
        if current <= 100 { return current }
        guard let nominal = tel.nominalCapacity, nominal > 100, current <= nominal else { return nil }
        return Int((Double(current) / Double(nominal) * 100).rounded())
    }

    private func powerWatts(tel: HardwareTelemetry) -> String? {
        guard let mv = tel.voltageMv, let ma = tel.instantAmperageMa else { return nil }
        let w = (Double(mv) * Double(ma)) / 1_000_000.0
        return String(format: "%+.1f W", w)
    }

    private func chargeBarColor(level: Int, charging: Bool) -> Color {
        if charging { return YGTheme.accent }
        if level <= 20 { return YGTheme.danger }
        if level <= 35 { return YGTheme.warn }
        return YGTheme.primary
    }

    var body: some View {
        NavigationStack {
            List {
                if let st = state.status {
                    if let tel = st.telemetry {
                        let percent = chargePercent(tel)
                        Section {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack(alignment: .firstTextBaseline) {
                                    if let cur = percent {
                                        Text("\(cur)%")
                                            .font(.system(size: 36, weight: .semibold, design: .monospaced))
                                            .foregroundColor(YGTheme.primary)
                                    } else {
                                        Text("--%")
                                            .font(.system(size: 36, weight: .semibold, design: .monospaced))
                                            .foregroundColor(YGTheme.secondary)
                                    }

                                    Spacer()

                                    if let charging = tel.isCharging, let ext = tel.externalConnected {
                                        let label = charging ? "Charging" : (ext ? "Plugged In" : "On Battery")
                                        let icon = charging ? "bolt.fill" : (ext ? "powerplug.fill" : "battery.100")
                                        Label(label, systemImage: icon)
                                            .font(.caption.weight(.medium))
                                            .foregroundColor(charging ? YGTheme.accent : YGTheme.secondary)
                                    }
                                }

                                if let level = percent {
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.white.opacity(0.10))
                                            Capsule()
                                                .fill(chargeBarColor(level: level, charging: tel.isCharging == true))
                                                .frame(width: geo.size.width * CGFloat(level) / 100.0)
                                        }
                                    }
                                    .frame(height: 6)
                                }

                                Divider()
                                    .background(YGTheme.border)

                                HStack(spacing: 0) {
                                    metricTile(
                                        title: "Health",
                                        value: tel.batteryHealthPercent.map { "\($0)%" } ?? "N/A",
                                        valueColor: (tel.batteryHealthPercent ?? 100) < 80 ? YGTheme.warn : YGTheme.primary
                                    )
                                    metricDivider
                                    metricTile(
                                        title: "Temp",
                                        value: tel.temperatureC.map { String(format: "%.1f °C", $0) } ?? "N/A",
                                        valueColor: (tel.temperatureC ?? 0) >= 40.0 ? YGTheme.warn : YGTheme.primary
                                    )
                                    metricDivider
                                    metricTile(
                                        title: "Power",
                                        value: powerWatts(tel: tel) ?? "N/A",
                                        valueColor: (tel.instantAmperageMa ?? 0) > 0 ? YGTheme.accent : YGTheme.primary
                                    )
                                }
                            }
                            .padding(.vertical, 6)
                            .listRowBackground(YGTheme.card)
                        } header: {
                            Text("Battery Overview")
                        }

                        Section("Battery Telemetry") {
                            if let nom = tel.nominalCapacity, let des = tel.designCapacity {
                                rowItem("Capacity", "\(nom) / \(des) mAh", icon: "battery.100.bolt", color: YGTheme.accent)
                            } else {
                                rowItem("Capacity", "Unavailable", icon: "battery.100.bolt", color: YGTheme.secondary)
                            }

                            rowItem(
                                "Cycle Count",
                                tel.cycleCount.map { "\($0)" } ?? "Unavailable",
                                icon: "arrow.triangle.2.circlepath",
                                color: YGTheme.blue
                            )

                            if let mv = tel.voltageMv {
                                rowItem("Voltage", "\(mv) mV", icon: "bolt.circle", color: YGTheme.warn)
                            } else {
                                rowItem("Voltage", "Unavailable", icon: "bolt.circle", color: YGTheme.secondary)
                            }

                            if let ma = tel.instantAmperageMa {
                                rowItem("Current", "\(ma > 0 ? "+" : "")\(ma) mA", icon: "waveform.path.ecg", color: YGTheme.indigo)
                            } else {
                                rowItem("Current", "Unavailable", icon: "waveform.path.ecg", color: YGTheme.secondary)
                            }
                        }
                    }

                    Section("Hardware & System") {
                        rowItem("Model", st.deviceDisplayName, icon: "iphone", color: YGTheme.primary)
                        rowItem("Board", "\(st.productType) · \(st.board)", icon: "cpu", color: YGTheme.blue)
                        rowItem("System", "iOS \(st.iosVersion) (\(st.buildVersion))", icon: "gearshape.2", color: YGTheme.secondary)
                        rowItem("yigitzra1n", "v\(YIGITZRA1N_APP_VERSION)", icon: "checkmark.seal", color: YGTheme.accent)
                    }

                    Section {
                        if let secErr = securityError {
                            Text(secErr)
                                .font(.footnote)
                                .foregroundColor(YGTheme.danger)
                                .listRowBackground(YGTheme.card)
                        }
                        if let secMsg = securityBanner {
                            Text(secMsg)
                                .font(.footnote)
                                .foregroundColor(YGTheme.accent)
                                .listRowBackground(YGTheme.card)
                        }

                        if st.isA10Ios18 || st.ssh?.isKeyOnly == true {
                            rowItem("SSH Access", "Key-only (Port 2222)", icon: "lock.shield", color: YGTheme.accent)
                        } else {
                            Toggle(isOn: Binding(
                                get: { st.ssh?.wifiEnabled ?? false },
                                set: { nextVal in
                                    toggleWifiSSH(nextVal)
                                }
                            )) {
                                HStack(spacing: 11) {
                                    YGIconBadge(systemName: "wifi", color: YGTheme.blue)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Wi-Fi SSH")
                                            .font(.subheadline)
                                            .foregroundColor(YGTheme.primary)
                                        Text((st.ssh?.wifiEnabled ?? false) ? "Listening on 0.0.0.0:22" : "USB tunnel only (127.0.0.1:22)")
                                            .font(.caption)
                                            .foregroundColor(YGTheme.secondary)
                                    }
                                }
                            }
                            .disabled(wifiSSHBusy)
                            .listRowBackground(YGTheme.card)
                        }

                        if let ssh = st.ssh {
                            rowItem(
                                "Root Password",
                                ssh.defaultRootPassword ? "Default (alpine)" : "Custom",
                                icon: "key.fill",
                                color: ssh.defaultRootPassword ? YGTheme.warn : YGTheme.accent
                            )
                        }

                        Button {
                            YGHaptics.impact(.light)
                            newPassword = ""
                            confirmPassword = ""
                            passwordError = nil
                            showPasswordSheet = true
                        } label: {
                            HStack(spacing: 11) {
                                YGIconBadge(systemName: "key.horizontal", color: YGTheme.primary)
                                Text("Change Root Password")
                                    .font(.subheadline)
                                    .foregroundColor(YGTheme.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(YGTheme.secondary)
                            }
                        }
                        .listRowBackground(YGTheme.card)
                    } header: {
                        Text("SSH & Security")
                    } footer: {
                        Text(st.isA10Ios18
                             ? "Changing the root password updates sudo authentication on this device."
                             : "Keep Wi-Fi SSH off on untrusted networks; USB tunneling always works. Changing the root password updates both SSH and sudo.")
                            .foregroundColor(YGTheme.secondary)
                    }
                } else if state.isLoading {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Reading hardware sensors...")
                                .font(.footnote)
                                .foregroundColor(YGTheme.secondary)
                        }
                        .listRowBackground(YGTheme.card)
                    }
                } else {
                    Section {
                        Button {
                            YGHaptics.impact(.light)
                            state.refreshStatus()
                        } label: {
                            Label("Reload Hardware Info", systemImage: "arrow.clockwise")
                                .foregroundColor(YGTheme.primary)
                        }
                        .listRowBackground(YGTheme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(YGTheme.bg)
            .navigationTitle("Device")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                state.refreshStatus()
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        YGHaptics.impact(.light)
                        state.refreshStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(YGTheme.secondary)
                    }
                    .disabled(state.isLoading)
                }
            }
            .onAppear {
                state.refreshStatus()
            }
            .sheet(isPresented: $showPasswordSheet) {
                NavigationStack {
                    Form {
                        Section {
                            SecureField("New Password", text: $newPassword)
                                .textContentType(.newPassword)
                                .autocorrectionDisabled(true)
                                .textInputAutocapitalization(.never)
                            SecureField("Confirm Password", text: $confirmPassword)
                                .textContentType(.newPassword)
                                .autocorrectionDisabled(true)
                                .textInputAutocapitalization(.never)
                        } header: {
                            Text("Root Password")
                        } footer: {
                            Text("Minimum 4 characters. Applies to SSH and sudo on this device.")
                        }

                        if let perr = passwordError {
                            Section {
                                Text(perr)
                                    .font(.footnote)
                                    .foregroundColor(YGTheme.danger)
                            }
                        }
                    }
                    .navigationTitle("Change Root Password")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") {
                                showPasswordSheet = false
                            }
                            .disabled(passwordBusy)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(passwordBusy ? "Saving..." : "Save") {
                                saveRootPassword()
                            }
                            .disabled(passwordBusy || newPassword.isEmpty || confirmPassword.isEmpty)
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
    }

    private func toggleWifiSSH(_ enable: Bool) {
        wifiSSHBusy = true
        securityError = nil
        securityBanner = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let res = HelperBridge.shared.setWifiSSH(enabled: enable)
            DispatchQueue.main.async {
                wifiSSHBusy = false
                if res.ok {
                    YGHaptics.notify(.success)
                    securityBanner = enable ? "Wi-Fi SSH enabled (0.0.0.0:22)." : "Wi-Fi SSH disabled (USB only)."
                    state.refreshStatus(force: true)
                } else {
                    YGHaptics.notify(.error)
                    securityError = res.error ?? "Failed updating SSH settings."
                }
            }
        }
    }

    private func saveRootPassword() {
        passwordError = nil
        if newPassword.count < 4 {
            passwordError = "Password must be at least 4 characters."
            return
        }
        if newPassword != confirmPassword {
            passwordError = "Passwords do not match."
            return
        }
        let pwToSave = newPassword
        passwordBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = HelperBridge.shared.setRootPassword(pwToSave)
            DispatchQueue.main.async {
                passwordBusy = false
                if res.ok {
                    YGHaptics.notify(.success)
                    newPassword = ""
                    confirmPassword = ""
                    showPasswordSheet = false
                    securityError = nil
                    securityBanner = "Root password updated."
                    state.refreshStatus(force: true)
                } else {
                    YGHaptics.notify(.error)
                    passwordError = res.error ?? "Failed updating root password."
                }
            }
        }
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(YGTheme.border)
            .frame(width: 0.5, height: 28)
    }

    private func metricTile(title: String, value: String, valueColor: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundColor(YGTheme.secondary)
            Text(value)
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .foregroundColor(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private func rowItem(_ k: String, _ v: String, icon: String, color: Color) -> some View {
        HStack(spacing: 11) {
            YGIconBadge(systemName: icon, color: color)
            Text(k)
                .font(.subheadline)
                .foregroundColor(YGTheme.secondary)
            Spacer()
            Text(v)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundColor(YGTheme.primary)
        }
        .listRowBackground(YGTheme.card)
    }
}
