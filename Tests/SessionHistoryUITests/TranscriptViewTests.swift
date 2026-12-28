import AppKit
import SwiftUI
import Testing
@testable import SessionHistoryUI

@Suite struct TranscriptViewTests {
    @Test func timestampsAdaptToColumnWidthAndLocalMidnight() throws {
        let midnight = Date(timeIntervalSince1970: 16 * 3600 + 9)
        let local = try #require(TimeZone(identifier: "Asia/Taipei"))
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        #expect(TimestampStyle(columnWidth: 760).string(for: midnight, timeZone: local) == "1970-01-02 00:00:09")
        #expect(TimestampStyle(columnWidth: 640).string(for: midnight, timeZone: local) == "01/02 00:00:09")
        #expect(TimestampStyle(columnWidth: 520).string(for: midnight, timeZone: local) == "01/02 00:00")
        #expect(TimestampStyle.full.string(for: midnight, timeZone: utc) == "1970-01-01 16:00:09")
    }

    @MainActor
    @Test func scrollButtonsFollowViewportAndExpandedContent() async {
        let view = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 400))
        let clip = view.contentView
        let document = FlippedDocument(frame: clip.bounds)
        view.documentView = document
        let scroll = TranscriptScroll()
        scroll.observe(view)
        await flushUpdates()
        #expect(scroll.directions.isEmpty)

        // A single row can grow beyond the viewport without changing the row count.
        document.setFrameSize(NSSize(width: 520, height: 1_200))
        await flushUpdates()
        #expect(scroll.directions == .bottom)
        clip.scroll(to: NSPoint(x: 0, y: 350))
        await flushUpdates()
        #expect(scroll.directions == [.top, .bottom])
        scroll.jump(to: .bottom)
        await flushUpdates()
        #expect(scroll.directions == .top)
        #expect(clip.bounds.maxY == document.frame.maxY)

        // A refresh can append a reply while the old end is visible.
        document.setFrameSize(NSSize(width: 520, height: 1_400))
        await flushUpdates()
        #expect(scroll.directions == [.top, .bottom])
        scroll.jump(to: .top)
        await flushUpdates()
        #expect(scroll.directions == .bottom)
        #expect(clip.bounds.minY == 0)

        view.setFrameSize(NSSize(width: 520, height: 1_500))
        await flushUpdates()
        #expect(scroll.directions.isEmpty)
        view.setFrameSize(NSSize(width: 520, height: 400))
        await flushUpdates()
        #expect(scroll.directions == .bottom)
        document.setFrameSize(NSSize(width: 520, height: 40))
        await flushUpdates()
        #expect(scroll.directions.isEmpty)
    }

    @MainActor
    @Test func reattachingDoesNotScrollThePreviousConversation() async {
        let frame = NSRect(x: 0, y: 0, width: 520, height: 400)
        let previous = NSScrollView(frame: frame)
        previous.documentView = FlippedDocument(frame: NSRect(x: 0, y: 0, width: 520, height: 800))
        let current = NSScrollView(frame: frame)
        current.documentView = FlippedDocument(frame: NSRect(x: 0, y: 0, width: 520, height: 2_000))
        let scroll = TranscriptScroll()
        scroll.observe(previous)
        scroll.observe(current)
        scroll.jump(to: .bottom)
        await flushUpdates()
        #expect(scroll.directions == .top)
        #expect(current.contentView.bounds.maxY == 2_000)
        #expect(previous.contentView.bounds.minY == 0)
    }

    /// Wait for coalesced AppKit notifications without sleeping for a fixed interval.
    @MainActor private func flushUpdates() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}

private final class FlippedDocument: NSView {
    override var isFlipped: Bool { true }
}
