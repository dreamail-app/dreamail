import AppKit
import SwiftUI
import XCTest

final class ThreadListMetricsTests: XCTestCase {
    func testComfortableIsTodaysLayout() {
        for scale in [0.8, 1.0, 1.3] {
            let m = ThreadListMetrics(density: .comfortable, fontScale: scale)
            XCTAssertEqual(m.rowVerticalPadding, 6 * scale, accuracy: 0.001)
            XCTAssertEqual(m.rowContentHeight, 18 * scale, accuracy: 0.001)
            XCTAssertEqual(m.hitExtraV, ThreadRowActionLayout.hitExtraV)
        }
    }

    func testCompactOnlyReducesThePadding() {
        for scale in [0.8, 1.0, 1.3] {
            let c = ThreadListMetrics(density: .compact, fontScale: scale)
            let k = ThreadListMetrics(density: .comfortable, fontScale: scale)
            XCTAssertEqual(c.rowVerticalPadding, 2 * scale, accuracy: 0.001)
            XCTAssertEqual(c.rowContentHeight, k.rowContentHeight)
            XCTAssertLessThanOrEqual(c.hitExtraV, c.rowVerticalPadding)
        }
    }

    /// The heights the table measured for real rows on macOS 27, and the
    /// subject line as SwiftUI draws it: each point the estimate falls short
    /// moves the list by as much when the row is measured, and more than the
    /// real height would make every row taller.
    @MainActor
    func testRowHeightEstimateIsTheRealOne() {
        let measured: [(ListDensity, Double, line: Double, wrapped: Double)] = [
            (.compact, 0.9, 28, 63.5), (.comfortable, 0.9, 35, 70.5),
            (.compact, 1, 30, 69), (.comfortable, 1, 38, 77),
            (.compact, 1.25, 35.5, 83), (.comfortable, 1.25, 45.5, 93),
        ]
        for (density, scale, line, wrapped) in measured {
            let m = ThreadListMetrics(density: density, fontScale: scale)
            for (estimate, real) in [(m.rowHeight(wraps: false), line), (m.rowHeight(wraps: true), wrapped)] {
                // The table rounds to half points.
                XCTAssertLessThanOrEqual(estimate, real + 0.25, "\(density) \(scale)")
                XCTAssertGreaterThan(estimate, real - 1, "\(density) \(scale)")
            }
        }
        for scale in AppFontScale.options.map(\.value) {
            let m = ThreadListMetrics(density: .compact, fontScale: scale)
            let text = m.rowHeight(wraps: true) - m.rowHeight(wraps: false)
                - m.rowContentHeight - 2 * ThreadListMetrics.wrappedLineSpacing
            let drawn = NSHostingView(rootView: Text("Subject").font(.system(size: 14 * scale))).fittingSize.height
            XCTAssertLessThanOrEqual(text, drawn + 0.25, "\(scale)")
            XCTAssertGreaterThan(text, drawn - 1, "\(scale)")
        }
    }

    func testMissingOrMalformedStoredValueIsCompact() {
        XCTAssertEqual(ListDensity.from(raw: ""), .compact)
        XCTAssertEqual(ListDensity.from(raw: "nope"), .compact)
        XCTAssertEqual(ListDensity.from(raw: "comfortable"), .comfortable)
    }

    func testTextSizeDefaultAndLadder() {
        XCTAssertEqual(AppFontScale.defaultValue, 0.9)
        XCTAssertEqual(AppFontScale.options.first { $0.value == AppFontScale.defaultValue }?.title, "Default")
        XCTAssertEqual(AppFontScale.options.map(\.value), [0.7, 0.8, 0.9, 1.0, 1.15, 1.3, 1.45])
        XCTAssertEqual(AppFontScale.closest(1.6), 1.45, "a stored 1.6 snaps to the new top")
        XCTAssertEqual(AppFontScale.step(0.7, direction: -1), 0.7)
        XCTAssertEqual(AppFontScale.step(1.45, direction: 1), 1.45)
        XCTAssertEqual(AppFontScale.step(0.9, direction: 1), 1.0)
    }

    func testSidebarDensity() {
        XCTAssertEqual(SidebarDensity.comfortable.minRowHeight, 30)
        XCTAssertLessThan(SidebarDensity.compact.minRowHeight, 30)
        XCTAssertNil(SidebarDensity.comfortable.listRowSize)
        XCTAssertEqual(SidebarDensity.compact.listRowSize, .small)
        XCTAssertEqual(SidebarDensity.from(raw: "nope"), .compact)
        XCTAssertEqual(SidebarDensity.from(raw: ""), .compact)
        XCTAssertEqual(SidebarDensity.from(raw: "comfortable"), .comfortable)
    }

    /// The label "⋮" is no taller than the row's glyph, whatever the sidebar
    /// icon size, and its dots sit on whole points.
    func testLabelMenuDotsAreNoTallerThanTheGlyph() {
        for rowSize in [SidebarRowSize.small, .medium, .large] {
            let l = LabelMenuDots.layout(rowSize: rowSize)
            let glyph = MailIconMetrics(rowSize: rowSize).pointSize
            XCTAssertLessThanOrEqual(LabelMenuDots.size(rowSize: rowSize).height, glyph)
            XCTAssertGreaterThan(LabelMenuDots.size(rowSize: rowSize).height,
                                 LabelMenuDots.size(rowSize: rowSize).width)
            XCTAssertEqual(l.gap, l.gap.rounded())
            XCTAssertEqual(l.diameter, l.diameter.rounded())
        }
    }

    /// Titles that repeat (an empty name becomes "Signature"; one may be
    /// called "No signature") keep one menu item each, so the item picked is
    /// the signature stored.
    func testSignatureDefaultPopUpKeepsSameNamedItems() {
        let items: [SignatureDefaultItem] = [
            .init(title: "No signature", value: .none),
            .init(title: "Signature", value: .signature(1)),
            .init(title: "Signature", value: .signature(2)),
            .init(title: "No signature", value: .signature(3)),
        ]
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        SignatureDefaultItems.fill(button, with: items)
        XCTAssertEqual(button.numberOfItems, items.count)
        button.selectItem(at: 2)
        XCTAssertEqual(SignatureDefaultItems.pick(button, from: items), .signature(2))
        button.selectItem(at: 3)
        XCTAssertEqual(SignatureDefaultItems.pick(button, from: items), .signature(3))
    }
}
