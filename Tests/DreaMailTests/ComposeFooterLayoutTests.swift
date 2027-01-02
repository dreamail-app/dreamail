import XCTest

final class ComposeFooterLayoutTests: XCTestCase {

    /// When the card is narrower than left+right ideals, left tools shrink
    /// first so draft status / trash / Send stay fully visible.
    func testLeftToolsYieldWidthToRightCluster() {
        let card: CGFloat = 400
        let right: CGFloat = 220
        XCTAssertEqual(
            ComposeFooterLayout.leftToolsMaxWidth(cardInnerWidth: card,
                                                  rightClusterWidth: right),
            180)
        XCTAssertTrue(
            ComposeFooterLayout.rightClusterFits(cardInnerWidth: card,
                                                 rightClusterWidth: right))
    }

    /// Pathologically narrow card: left goes to zero; right still reports
    /// its ideal (SwiftUI keeps fixedSize; card may clip only if host is
    /// smaller than the right cluster alone — placement clamps the host).
    func testLeftToolsZeroWhenRightClaimsAllWidth() {
        XCTAssertEqual(
            ComposeFooterLayout.leftToolsMaxWidth(cardInnerWidth: 180,
                                                  rightClusterWidth: 220),
            0)
        XCTAssertFalse(
            ComposeFooterLayout.rightClusterFits(cardInnerWidth: 180,
                                                 rightClusterWidth: 220))
    }

    func testNeverNegativeLeftWidth() {
        XCTAssertEqual(
            ComposeFooterLayout.leftToolsMaxWidth(cardInnerWidth: 100,
                                                  rightClusterWidth: 500),
            0)
        XCTAssertEqual(
            ComposeFooterLayout.leftToolsMaxWidth(cardInnerWidth: 500,
                                                  rightClusterWidth: -10),
            500)
    }

    /// Typical floating card (620 − 28pt padding) must fit a reserved status
    /// + Send right cluster so the screenshot clip cannot recur at default
    /// width.
    func testDefaultFloatingInnerWidthFitsRightCluster() {
        let cardInner = ComposePlacement.preferredFloatingWidth - 28
        // status sizer (~95+8) + trash (~24) + Send+chevron (~80) + gaps ≈ 220
        // (status is left of trash so trash/Send stay adjacent)
        let rightCluster: CGFloat = 220
        XCTAssertTrue(
            ComposeFooterLayout.rightClusterFits(cardInnerWidth: cardInner,
                                                 rightClusterWidth: rightCluster))
        XCTAssertGreaterThan(
            ComposeFooterLayout.leftToolsMaxWidth(cardInnerWidth: cardInner,
                                                  rightClusterWidth: rightCluster),
            200)
    }

    // MARK: How many tools fit

    private let widths = ComposeFooterLayout.MeasuredWidths(snippets: 80, more: 20)

    /// As the footer draws them: cells of 24 pt and hairlines of 1 pt, 2 pt
    /// apart, and "⋮" last (20 pt). Added up here a second time, on purpose.
    private func drawnWidth(_ tools: [ComposeToolbarItem]) -> CGFloat {
        var cells: [CGFloat] = []
        for (i, tool) in tools.enumerated() {
            if i > 0, tool.isFormat, tools[i - 1].isFormat, tool.isStructure != tools[i - 1].isStructure {
                cells.append(1)
            }
            cells.append(tool == .snippets ? 80 : 24)
        }
        cells.append(20)
        return cells.reduce(0, +) + 2 * CGFloat(cells.count - 1)
    }

    /// Every tool set the footer can have: n tools show from exactly their
    /// width on, and one point less moves the last of them into "⋮".
    func testEachToolAppearsExactlyWhenItFits() {
        let all = ComposeToolbarItem.displayOrder
        let sets: [String: [ComposeToolbarItem]] = [
            "all": all,
            "no AI, or Encrypt on": all.filter { $0 != .ai },
            "no AI, no Drive": all.filter { $0 != .ai && $0 != .drive },
            "no Snippets": all.filter { $0 != .snippets },
            "plain text mode": all.filter(\.isLeftTool),
            "a hairline between every two": [.snippets, .bold, .heading, .italic, .bullet, .code, .attach, .math],
            "one tool": [.attach],
        ]
        func shown(_ tools: [ComposeToolbarItem], _ width: CGFloat) -> Int {
            ComposeFooterLayout.toolsShown(tools, in: width, widths: widths)
        }
        for (name, tools) in sets {
            for n in 1...tools.count {
                let width = drawnWidth(Array(tools.prefix(n)))
                XCTAssertEqual(shown(tools, width), n, "\(name): \(n) tools fill \(width) pt")
                XCTAssertEqual(shown(tools, width - 0.5), n - 1, "\(name): \(n) tools do not fit")
            }
            // "⋮" holds tools exactly below the width of them all.
            XCTAssertEqual(shown(tools, 4000), tools.count, name)
            // Too narrow for any, for "⋮" alone, not laid out yet.
            for width in [45, 20, 10, 0, -5] as [CGFloat] { XCTAssertEqual(shown(tools, width), 0, "\(name) at \(width)") }
        }
        XCTAssertEqual(shown([], 400), 0)
    }

    /// One toolbar is built, from the same numbers (the view cannot be built
    /// here: read from the source).
    func testTheFooterBuildsOneToolbar() throws {
        let view = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertFalse(view.contains("ViewThatFits("))
        XCTAssertEqual(view.components(separatedBy: "toolbarCluster(").count - 1, 2, "defined once and used once")
        XCTAssertEqual(view.components(separatedBy: ".frame(width: ComposeFooterLayout.toolWidth, height: ComposeFooterLayout.toolHeight)").count - 1,
                       3, "the tools and Signature take their width from what is counted (and ⋮ its label's)")
    }
}
