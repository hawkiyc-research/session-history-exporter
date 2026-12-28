import SwiftUI
import SessionHistoryCore

/// The Settings window (app menu > 設定…, ⌘,). `Settings { SettingsView() }` in the
/// App declaration creates the window and its menu item.
public struct SettingsView: View {
    @State private var selected = AppIconManager.current
    @State private var problem: String?
    // @Bindable gives `$languageSettings.preference` for the picker.
    @Bindable private var languageSettings = LanguageSettings.shared
    @AppStorage(AppModel.showArchivedKey) private var showArchived = true
    @AppStorage(AppModel.showTimestampsKey) private var showTimestamps = true

    public init() {}

    public var body: some View {
        Form {
            Section {
                Picker(tr("介面語言", "Interface language"), selection: $languageSettings.preference) {
                    ForEach(LanguagePreference.allCases) { preference in
                        Text(name(of: preference)).tag(preference)
                    }
                }
                Text(tr("app 裡的文字與匯出檔案中的標籤會立即切換。",
                        "Text in the app and labels in exported files switch right away."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if languageSettings.needsRelaunchForMenus {
                    Label(tr("選單列、視窗標題等 macOS 內建的文字，會在重新開啟 app 後換成\(languageSettings.language.nativeName)。",
                             "The menu bar, window titles and other text provided by macOS switch to \(languageSettings.language.nativeName) after you reopen the app."),
                          systemImage: "arrow.clockwise.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text(tr("語言", "Language"))
            }

            Section {
                conversationToggle(tr("顯示已封存的對話", "Show archived conversations"), isOn: $showArchived)
                Text(tr("關閉後，已封存的對話會從清單隱藏，勾選整個 App 或專案時也不會匯出。",
                        "When off, archived conversations are hidden and excluded from app and project exports."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                conversationToggle(tr("顯示訊息時間戳", "Show message timestamps"), isOn: $showTimestamps)
            } header: {
                Text(tr("對話", "Conversations"))
            }

            Section {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(AppIconStyle.allCases) { style in
                        IconChoice(style: style, isSelected: style == selected) {
                            selected = style
                            Task { problem = await AppIconManager.select(style) }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                Text(tr("選擇後立刻套用到 Dock；Finder 與 Launchpad 可能要稍等一下才會更新。選回「\(AppIconStyle.bundled.displayName)」就會還原成內建圖示。", "The Dock updates right away; Finder and Launchpad may take a moment. Choose “\(AppIconStyle.bundled.displayName)” to restore the built-in icon."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text(tr("App 圖示", "App Icon"))
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 560)
        // The window takes the form's natural height instead of a default size.
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension SettingsView {
    private func conversationToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack {
                Text(title)
                Spacer()
                Text(isOn.wrappedValue ? tr("已開啟", "On") : tr("已關閉", "Off"))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .toggleStyle(.switch)
    }

    /// Option names: languages in their own language, so anyone can find theirs.
    private func name(of preference: LanguagePreference) -> String {
        preference.fixedLanguage?.nativeName
            ?? tr("跟隨系統（\(languageSettings.systemLanguage.nativeName)）",
                  "System (\(languageSettings.systemLanguage.nativeName))")
    }
}

/// One selectable icon: the artwork, its name, and a ring when selected.
private struct IconChoice: View {
    let style: AppIconStyle
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(nsImage: style.image(size: 128))
                    .resizable()
                    .frame(width: 84, height: 84)
                Text(style.displayName)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                Text(style == .bundled ? tr("預設", "Default") : " ")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            // Makes the whole tile clickable, not only the drawn parts.
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .help(style.summary)
        .accessibilityLabel(style.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
