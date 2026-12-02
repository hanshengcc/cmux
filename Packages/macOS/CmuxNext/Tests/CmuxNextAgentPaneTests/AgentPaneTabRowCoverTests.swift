import Testing
@testable import CmuxNextAgentPane

/// #73119: the pane lays a chat's page over its tab row only while the page's tools are in the row, but it offers the
/// row to tools that left it (their need kept). A New Tab page, whose parked chat view reports no tools, sat below the
/// strip and still pushed its omnibar down by the row's height: a second, empty row under the tabs. The `tabRow` event
/// says whether the row covers the page, and the page moves down only then (header/tabRow.ts `tabRowCover`).
@MainActor
struct AgentPaneTabRowCoverTests {
    @Test func theTabRowEventCarriesTheCoverFlag() {
        #expect(AgentPageEvent.tabRow(height: 38, trailingInset: 30, nativeRowTools: false, covered: true).value["covered"]?.boolValue == true)
        #expect(AgentPageEvent.tabRow(height: 38, trailingInset: 30, nativeRowTools: false).value["covered"]?.boolValue == false)
    }

    @Test func toolsInTheRowCoverThePage() {
        let row = AgentPaneTabRow()
        row.report(width: 106)
        #expect(row.covers(on: true, zoom: 1))
        #expect(!row.covers(on: false, zoom: 1), "no row offered covers nothing")
    }

    @Test func toolsThatLeftTheRowLeaveThePageBelowTheStrip() {
        let row = AgentPaneTabRow()
        row.report(width: 106)
        row.report(width: 0) // a New Tab page's parked chat view (header/tabRow.ts useTabRowTools)
        #expect(row.sharedNeed(zoom: 1) != nil, "the need stays, so the pane still offers the row")
        #expect(!row.covers(on: true, zoom: 1), "the pane lays the page under the strip, so the row does not cover it")
    }

    @Test func aRowNeverOfferedSaysItCoversNothing() {
        #expect(AgentPaneTabRow().event.value["covered"]?.boolValue == false)
    }
}
