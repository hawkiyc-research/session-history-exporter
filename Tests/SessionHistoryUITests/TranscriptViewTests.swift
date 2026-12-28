import AppKit
import SwiftUI
import Testing
@testable import SessionHistoryUI

@Suite struct TranscriptViewTests {
    @Test func timestampsShowFullLocalDateAndMinutes() throws {
        let midnight = Date(timeIntervalSince1970: 16 * 3600 + 9)
        let local = try #require(TimeZone(identifier: "Asia/Taipei"))
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        #expect(MessageTimestamp.string(for: midnight, timeZone: local) == "1970-01-02 00:00")
        #expect(MessageTimestamp.string(for: midnight, timeZone: utc) == "1970-01-01 16:00")
    }

    @Test func timestampsUseCalendarYearAndDoNotRoundSeconds() throws {
        let date = try #require(ISO8601DateFormatter().date(from: "2007-12-31T23:59:59Z"))
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        #expect(MessageTimestamp.string(for: date, timeZone: utc) == "2007-12-31 23:59")
        #expect(MessageTimestamp.string(for: date + 1, timeZone: utc) == "2008-01-01 00:00")
    }

    @MainActor
    @Test func timestampWidthIsStableWhenSpaceIsTightOrDateIsMissing() {
        let timestamp = NSHostingController(rootView: MessageTimestamp(date: Date(timeIntervalSince1970: 0)))
        let missing = NSHostingController(rootView: MessageTimestamp(date: nil))
        let wide = CGSize(width: 200, height: 28)
        let narrow = CGSize(width: 50, height: 28)
        let size = timestamp.sizeThatFits(in: wide)
        #expect(size.width > narrow.width)
        #expect(timestamp.sizeThatFits(in: narrow) == size)
        #expect(missing.sizeThatFits(in: narrow) == size)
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
    @Test func onlyTheExpandedRowCrossingTheTopPinsAndItsTailPushesItOut() async {
        let list = TranscriptTable([32, 600, 30, 750, 32])
        let scroll = list.scroll
        scroll.trackExpandedRows([1, 3])
        await flushUpdates()
        #expect(scroll.pinnedHeader == nil)

        list.show(row: 1, offset: 0)
        await flushUpdates()
        #expect(scroll.pinnedHeader == nil)
        list.show(row: 1, offset: 180)
        await flushUpdates()
        #expect(scroll.pinnedHeader == .init(index: 1, visibleHeight: 29))
        list.show(row: 1, offset: 586)
        await flushUpdates()
        #expect(scroll.pinnedHeader == .init(index: 1, visibleHeight: 14))
        list.show(row: 2, offset: 3)
        await flushUpdates()
        #expect(scroll.pinnedHeader == nil)
        list.show(row: 3, offset: 90)
        await flushUpdates()
        #expect(scroll.pinnedHeader?.index == 3)

        // Rewinding or collapsing can change membership without scrolling.
        scroll.trackExpandedRows([1])
        await flushUpdates()
        #expect(scroll.pinnedHeader == nil)
        scroll.trackExpandedRows([3])
        await flushUpdates()
        #expect(scroll.pinnedHeader?.index == 3)
        scroll.jump(to: .top)
        await flushUpdates()
        #expect(scroll.pinnedHeader == nil)
    }

    @MainActor
    @Test func collapsingAPinnedRowRestoresItsSummaryAndLeavesOtherRowsOpen() async {
        let list = TranscriptTable([80, 1200, 700])
        list.scroll.trackExpandedRows([1, 2])
        list.show(row: 1, offset: 800)
        await flushUpdates()
        #expect(list.scroll.pinnedHeader?.index == 1)
        list.scroll.revealPinnedRow(1)
        list.collapse(1, remaining: [2])
        await flushUpdates()
        #expect(list.scroll.pinnedHeader == nil)
        #expect(list.table.rect(ofRow: 1).minY == list.clip.bounds.minY)
        #expect(list.table.rect(ofRow: 2).height == 700)
    }

    @MainActor
    @Test func finalRowCanPinAtTheBottomAndCollapsesIntoTheLastPage() async {
        let list = TranscriptTable([600, 1200])
        list.scroll.trackExpandedRows([1])
        list.scroll.jump(to: .bottom)
        await flushUpdates()
        #expect(list.scroll.pinnedHeader?.index == 1)
        #expect(list.scroll.directions == .top)
        list.scroll.revealPinnedRow(1)
        list.collapse(1, remaining: [])
        await flushUpdates()
        #expect(list.scroll.pinnedHeader == nil)
        #expect(list.clip.bounds.contains(list.table.rect(ofRow: 1)))
        #expect(list.scroll.directions == .top)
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

/// Exercise the same variable row geometry as SwiftUI List without opening a window.
@MainActor
private final class TranscriptTable: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = TranscriptScroll()
    let table = NSTableView()
    private let view = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 350))
    var clip: NSClipView { view.contentView }
    private var heights: [CGFloat]

    init(_ heights: [CGFloat]) {
        self.heights = heights
        super.init()
        table.headerView = nil
        table.intercellSpacing = .zero
        table.usesAutomaticRowHeights = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("message"))
        column.width = clip.bounds.width
        table.addTableColumn(column)
        table.delegate = self
        table.dataSource = self
        view.documentView = table
        table.reloadData()
        table.layoutSubtreeIfNeeded()
        scroll.observe(view)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { heights.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { heights[row] }

    func show(row: Int, offset: CGFloat) {
        clip.scroll(to: NSPoint(x: 0, y: table.rect(ofRow: row).minY + offset))
    }

    func collapse(_ row: Int, remaining: Set<Int>) {
        heights[row] = 29
        table.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row))
        table.layoutSubtreeIfNeeded()
        scroll.trackExpandedRows(remaining)
    }
}
