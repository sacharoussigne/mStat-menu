import Testing
@testable import MStatCore

@Suite struct ReleaseNotesTests {
    @Test func showOnlyAfterUpgrade() {
        #expect(ReleaseNotes.shouldShow(current: "1.0.1", seen: "1.0.0"))
        #expect(!ReleaseNotes.shouldShow(current: "1.0.1", seen: nil))      // first install
        #expect(!ReleaseNotes.shouldShow(current: "1.0.1", seen: "1.0.1"))
        #expect(!ReleaseNotes.shouldShow(current: "1.0.0", seen: "1.0.1"))  // downgrade
    }

    @Test func prefixesRemoved() {
        #expect(ReleaseNotes.cleanLine("feat: add a network panel") == "Add a network panel")
        #expect(ReleaseNotes.cleanLine("fix(ui)!: crash on eject") == "Crash on eject")
        #expect(ReleaseNotes.cleanLine("Plain line") == "Plain line")
    }

    @Test func parsesBlocks() {
        let md = """
        Intro line
        continues here.

        ### Nouveautés
        - feat: themes
        * Something

        ### Corrections
        - fix: crash
        """
        #expect(ReleaseNotes.parse(md) == [
            .paragraph("Intro line continues here."),
            .heading("Nouveautés"), .bullet("Themes"), .bullet("Something"),
            .heading("Corrections"), .bullet("Crash"),
        ])
    }
}
