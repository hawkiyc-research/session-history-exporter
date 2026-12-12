import SessionHistoryCore

// Names live outside AppIconArtwork.swift, which scripts/render_icons.sh compiles on its own
// with AppKit and Core Graphics only.
extension AppIconStyle {
    public var displayName: String {
        switch self {
        case .graphite: tr("石墨匯出", "Graphite Export")
        case .document: tr("對話成文件", "Chat to Document")
        case .timeline: tr("時間軸選取", "Timeline Select")
        case .layers: tr("黑白疊層", "Mono Layers")
        }
    }

    public var summary: String {
        switch self {
        case .graphite: tr("深灰底、對話框與藍色下載箭頭", "Dark gray, chat bubble and blue download arrow")
        case .document: tr("藍底白色文件與對話標記", "Blue, white document with a chat mark")
        case .timeline: tr("淺灰底訊息時間軸，橘點標出選取範圍", "Light gray message timeline, orange dots mark a range")
        case .layers: tr("近黑底兩層對話框與青綠色箭頭", "Near-black, two stacked bubbles and a teal arrow")
        }
    }
}
