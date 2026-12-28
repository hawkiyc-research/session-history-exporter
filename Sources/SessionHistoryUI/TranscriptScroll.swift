import AppKit
import SwiftUI
import SessionHistoryCore

/// A List can have a single expanded row taller than the viewport. Use the
/// clip view's legal scroll positions, including insets, instead of row IDs.
@MainActor
@Observable
final class TranscriptScroll: NSObject {
    struct PinnedHeader: Equatable {
        // Match a standard single-line transcript row. The next row pushes
        // this header offscreen over the last few points of the detail.
        static let height: CGFloat = 29
        let index: Int
        let visibleHeight: CGFloat
    }

    private(set) var directions: VerticalEdge.Set = []
    private(set) var pinnedHeader: PinnedHeader?
    @ObservationIgnored private var expandedRows: Set<Int> = []
    @ObservationIgnored private weak var scrollView: NSScrollView?
    @ObservationIgnored private var updatePending = false

    func observe(_ view: NSScrollView) {
        guard scrollView !== view, let document = view.documentView else { return }
        let center = NotificationCenter.default
        center.removeObserver(self)
        scrollView = view
        let clip = view.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        document.postsFrameChangedNotifications = true
        center.addObserver(self, selector: #selector(scheduleUpdate(_:)), name: NSView.boundsDidChangeNotification, object: clip)
        center.addObserver(self, selector: #selector(scheduleUpdate(_:)), name: NSView.frameDidChangeNotification, object: clip)
        center.addObserver(self, selector: #selector(scheduleUpdate(_:)), name: NSView.frameDidChangeNotification, object: document)
        scheduleUpdate()
    }

    func trackExpandedRows(_ rows: Set<Int>) {
        expandedRows = rows
        scheduleUpdate()
    }

    // AppKit may send several notifications during the same SwiftUI layout pass.
    @objc private func scheduleUpdate(_ notification: Notification? = nil) {
        guard !updatePending else { return }
        updatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updatePending = false
            let next = self.scrollView.map { Self.directions(in: $0.contentView) } ?? []
            if self.directions != next { self.directions = next }
            let header = self.headerAtTop()
            if self.pinnedHeader != header { self.pinnedHeader = header }
        }
    }

    // TranscriptList has exactly one table row per block. Consult just the
    // row crossing the top edge, even for a transcript with many open rows.
    private func headerAtTop() -> PinnedHeader? {
        guard !expandedRows.isEmpty, let clip = scrollView?.contentView,
              let table = clip.documentView as? NSTableView, clip.bounds.height > 0 else { return nil }
        let visible = table.convert(clip.bounds, from: clip)
        let index = table.row(at: NSPoint(x: visible.midX, y: visible.minY))
        guard index >= 0, expandedRows.contains(index) else { return nil }
        let row = table.rect(ofRow: index)
        let remaining = row.maxY - visible.minY
        guard visible.minY > row.minY, remaining > 0 else { return nil }
        return PinnedHeader(index: index, visibleHeight: min(remaining, PinnedHeader.height))
    }

    // Align the real row before it shrinks. AppKit can then keep its top
    // in place or clamp to the new bottom when less than a page remains.
    func revealPinnedRow(_ index: Int) {
        guard let view = scrollView, let table = view.documentView as? NSTableView,
              pinnedHeader?.index == index, index < table.numberOfRows else { return }
        let clip = view.contentView
        var target = clip.bounds
        target.origin.y = clip.convert(table.rect(ofRow: index), from: table).minY
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        view.reflectScrolledClipView(clip)
    }

    static func directions(in clip: NSClipView) -> VerticalEdge.Set {
        guard clip.bounds.height > 0 else { return [] }
        let top = destination(.top, in: clip).y
        let bottom = destination(.bottom, in: clip).y
        // Ignore fractional rounding and elastic overscroll on either edge.
        guard abs(top - bottom) > 0.5 else { return [] }
        let y = min(max(clip.bounds.minY, min(top, bottom)), max(top, bottom))
        var result: VerticalEdge.Set = []
        if abs(y - top) > 0.5 { result.insert(.top) }
        if abs(y - bottom) > 0.5 { result.insert(.bottom) }
        return result
    }

    private static func destination(_ edge: VerticalEdge, in clip: NSClipView) -> NSPoint {
        var rect = clip.bounds
        let low = (edge == .top) == clip.isFlipped
        rect.origin.y = low ? clip.documentRect.minY - rect.height : clip.documentRect.maxY
        return clip.constrainBoundsRect(rect).origin
    }

    func jump(to edge: VerticalEdge) {
        guard let scrollView else { return }
        // List estimates offscreen row heights. Let AppKit measure the last
        // page before aligning its actual end, even when the last row is tall.
        if edge == .bottom, let table = scrollView.documentView as? NSTableView, table.numberOfRows > 0 {
            table.scrollRowToVisible(table.numberOfRows - 1)
            table.layoutSubtreeIfNeeded()
        }
        let clip = scrollView.contentView
        clip.scroll(to: Self.destination(edge, in: clip))
        scrollView.reflectScrolledClipView(clip)
    }
}

/// The first row provides a direct path to this list's scroll view on macOS 14+.
/// The list owns the observer, so recycling the row does not stop observation.
struct TranscriptScrollAnchor: NSViewRepresentable {
    let scroll: TranscriptScroll

    final class Anchor: NSView {
        weak var scroll: TranscriptScroll?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let enclosingScrollView { scroll?.observe(enclosingScrollView) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ anchor: Anchor, context: Context) {
        anchor.scroll = scroll
        if let view = anchor.enclosingScrollView { scroll.observe(view) }
    }
}

struct TranscriptScrollButtons: View {
    let scroll: TranscriptScroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if scroll.directions.contains(.top) {
                JumpButton(symbol: "arrow.up", title: tr("移至對話頂端", "Go to top of conversation")) {
                    scroll.jump(to: .top)
                }
            }
            Spacer(minLength: 0)
            if scroll.directions.contains(.bottom) {
                JumpButton(symbol: "arrow.down", title: tr("移至對話底端", "Go to bottom of conversation")) {
                    scroll.jump(to: .bottom)
                }
            }
        }
        .padding(.vertical, 12)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: scroll.directions)
    }
}

private struct JumpButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 32, height: 32)
                .background(.primary.opacity(hovering ? 0.09 : 0), in: Circle())
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.primary.opacity(hovering ? 0.35 : 0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}
