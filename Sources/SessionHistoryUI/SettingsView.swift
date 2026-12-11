import SwiftUI

/// The Settings window (app menu > 設定…, ⌘,). `Settings { SettingsView() }` in the
/// App declaration creates the window and its menu item.
public struct SettingsView: View {
    @State private var selected = AppIconManager.current
    @State private var problem: String?

    public init() {}

    public var body: some View {
        Form {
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
                Text("選擇後立刻套用到 Dock；Finder 與 Launchpad 可能要稍等一下才會更新。選回「\(AppIconStyle.bundled.displayName)」就會還原成內建圖示。")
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
                Text("App 圖示")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 560)
        // The window takes the form's natural height instead of a default size.
        .fixedSize(horizontal: false, vertical: true)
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
                Text(style == .bundled ? "預設" : " ")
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
