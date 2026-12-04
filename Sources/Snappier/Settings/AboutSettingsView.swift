import AppKit
import SwiftUI

/// Settings › About: what Snappier is, which version is running, updates,
/// and where to find out more.
struct AboutSettingsView: View {
    static let website = URL(string: "https://jmiralva.github.io/snappier/")!
    static let repository = URL(string: "https://github.com/jmiralva/snappier")!
    static let privacy = URL(string: "https://jmiralva.github.io/snappier/#privacy")!

    @ObservedObject var model: SettingsModel

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 80, height: 80)
                Text("Snappier")
                    .font(.title2.weight(.semibold))
                Text(version)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text("Screenshots, markup, and short recordings from the menu bar.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)

            SettingsSection("Updates", footer: "Snappier checks once a day and asks before installing anything.") {
                SettingsRow("Check for updates automatically") {
                    Toggle("", isOn: $model.checksForUpdates)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                Divider()
                HStack {
                    Button("Check for Updates…") { model.checkForUpdates() }
                        .disabled(!model.canCheckForUpdates)
                    Spacer()
                }
            }

            SettingsSection("Privacy", footer: "Counts how often Snappier is used and which capture types, never what you capture or search for.") {
                SettingsRow("Share anonymous usage data") {
                    Toggle("", isOn: $model.sharesUsageData)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                Divider()
                HStack {
                    Link("What's shared", destination: Self.privacy)
                    Spacer()
                }
            }

            SettingsSection("Links", footer: "Tip: click the menu bar icon for History, or right-click it for Settings, updates, and Quit.") {
                HStack(spacing: 16) {
                    Link("Website", destination: Self.website)
                    Link("GitHub", destination: Self.repository)
                    Spacer()
                }
            }

            VStack(spacing: 2) {
                Text("Inspired by Zappy.")
                Text("© 2026 Jorge Mir Alvarez · MIT License")
                    .foregroundStyle(.tertiary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
