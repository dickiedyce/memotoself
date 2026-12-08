import SwiftUI
import HouseStyle

/// Settings window for the macOS app, built on the house-style design system
/// (icon-over-label toolbar navigation, uniform-width `SettingsCard`s).
/// See the HouseStyle repo's STYLE.md for the spec.
struct SettingsView: View {
    @ObservedObject private var loginItem = LoginItem.shared
    @AppStorage("defaultDelivery") private var defaultDelivery: String = CaptureItem.Delivery.wakeOnly.rawValue
    @AppStorage("showWakePanel") private var showWakePanel: Bool = true
    @State private var account: CloudKitStore.AccountState?

    private enum Pane: SettingsPane {
        case general, reminders, iCloud, about

        var id: Pane { self }

        var title: String {
            switch self {
            case .general: return "General"
            case .reminders: return "Reminders"
            case .iCloud: return "iCloud"
            case .about: return "About"
            }
        }

        var symbolName: String {
            switch self {
            case .general: return "gearshape"
            case .reminders: return "bell.badge"
            case .iCloud: return "icloud"
            case .about: return "info.circle"
            }
        }
    }

    var body: some View {
        SettingsContainer(initialPane: Pane.general) { pane in
            switch pane {
            case .general:
                SettingsCard(
                    title: "Launch at Login",
                    subtitle: "Start memotoself automatically when you log in."
                ) {
                    ToggleField(
                        "Launch at login",
                        caption: loginItem.statusDescription,
                        isOn: Binding(
                            get: { loginItem.isEnabled },
                            set: { _ in loginItem.toggle() }
                        )
                    )
                }

            case .reminders:
                SettingsCard(
                    title: "Reminders",
                    subtitle: "How and when memotoself gets your attention."
                ) {
                    ToggleField(
                        "Show reminder panel when my Mac wakes",
                        isOn: $showWakePanel
                    )
                    SettingsRow("New reminders show") {
                        Picker("", selection: $defaultDelivery) {
                            Text("When my Mac wakes").tag(CaptureItem.Delivery.wakeOnly.rawValue)
                            Text("Right away").tag(CaptureItem.Delivery.immediate.rawValue)
                        }
                        .labelsHidden()
                    }
                    SettingsText(
                        "Wake panel",
                        caption: "The wake panel appears front-and-center the moment you lift your Mac's lid — before tabs, mail, or Slack pull you off track."
                    )
                }

            case .iCloud:
                SettingsCard(
                    title: "iCloud",
                    subtitle: "memotoself stores everything in your personal iCloud — no third-party servers, no separate account."
                ) {
                    if let account {
                        SettingsRow("Status") {
                            Label(account.explanation, systemImage: account.isReady ? "checkmark.icloud" : "exclamationmark.icloud")
                                .foregroundStyle(account.isReady ? Color.secondary : Color.orange)
                                .font(HouseStyle.captionFont)
                        }
                    } else {
                        SettingsText("Status", caption: "Checking iCloud…")
                    }
                }

            case .about:
                SettingsCard(title: "About", subtitle: "memotoself") {
                    SettingsRow("Version") {
                        Text(appVersion)
                            .font(HouseStyle.captionFont)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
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
