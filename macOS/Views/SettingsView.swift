import SwiftUI
import ServiceManagement

/// Preferences pane for the macOS app.
struct SettingsView: View {
    @ObservedObject private var loginItem = LoginItem.shared
    @AppStorage("defaultDelivery") private var defaultDelivery: String = CaptureItem.Delivery.wakeOnly.rawValue
    @AppStorage("showWakePanel") private var showWakePanel: Bool = true
    @State private var account: CloudKitStore.AccountState?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { _ in loginItem.toggle() }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at login")
                        Text(loginItem.statusDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("General")
            }

            Section {
                Toggle("Show reminder panel when my Mac wakes", isOn: $showWakePanel)
                Picker("New reminders show", selection: $defaultDelivery) {
                    Text("When my Mac wakes").tag(CaptureItem.Delivery.wakeOnly.rawValue)
                    Text("Right away").tag(CaptureItem.Delivery.immediate.rawValue)
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("The wake panel appears front-and-center the moment you lift your Mac's lid — before tabs, mail, or Slack pull you off track.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                if let account {
                    Label(account.explanation, systemImage: account.isReady ? "checkmark.icloud" : "exclamationmark.icloud")
                        .foregroundStyle(account.isReady ? Color.secondary : Color.orange)
                        .font(.caption)
                }
            } header: {
                Text("iCloud")
            } footer: {
                Text("memotoself stores everything in your personal iCloud — no third-party servers, no separate account.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(appVersion).foregroundStyle(.secondary)
                }
            } header: {
                Text("About")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 420)
        .task {
            account = await CloudKitStore.shared.accountState()
        }
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }
}