import SwiftUI
import SessionHistoryCore

/// Right column: pick the question / answer rows to export, modelled on the
/// browser extension's "select messages" panel.
struct MessageSelectionView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        content
            .task(id: model.selectedSessionID) {
                await model.loadSelectedTranscript()
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.selectedSession == nil {
            ContentUnavailableView(
                tr("尚未選擇對話", "No Conversation Selected"),
                systemImage: "checklist",
                description: Text(tr("在中間的清單選擇一段對話，就可以在這裡勾選要匯出的訊息。", "Choose a conversation in the middle list, then check the messages to export here."))
            )
        } else {
            switch model.transcriptState {
            case .idle, .loading:
                ProgressView(tr("讀取對話內容…", "Loading conversation…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ContentUnavailableView {
                    Label(tr("無法讀取這段對話", "Could Not Read This Conversation"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                }
            case .loaded(let transcript):
                VStack(spacing: 0) {
                    TranscriptHeader(transcript: transcript)
                    QuickSelectionBar()
                    Divider()
                    List(transcript.blocks) { block in
                        BlockRow(block: block)
                    }
                    .listStyle(.inset)
                    Divider()
                    ExportFooter(total: transcript.blocks.count)
                }
            }
        }
    }
}

private struct TranscriptHeader: View {
    let transcript: Transcript

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(transcript.session.title)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
            HStack(spacing: 10) {
                Text(transcript.session.source.displayName)
                if let workspace = transcript.session.workspace, !workspace.isEmpty {
                    Text(workspace).lineLimit(1).truncationMode(.middle)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            ForEach(transcript.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct QuickSelectionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            ForEach(QuickSelection.allCases, id: \.self) { quick in
                Button {
                    model.apply(quick)
                } label: {
                    // The frame goes on the label so the bordered button itself stretches.
                    Text(quick.title).frame(maxWidth: .infinity)
                }
            }
        }
        .controlSize(.small)
        .buttonStyle(.bordered)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}
