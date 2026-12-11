import Testing
@testable import SessionHistoryCore

@Test func everySourceHasDisplayNameAndIcon() {
    for source in SourceKind.allCases {
        #expect(!source.displayName.isEmpty)
        #expect(!source.systemImage.isEmpty)
    }
}
