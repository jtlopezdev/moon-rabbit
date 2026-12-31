import CoreGraphics
import Testing

@testable import MoonRabbit

extension SplitDividerGeometry {
    fileprivate init(_ direction: SplitDirection, _ width: CGFloat, _ height: CGFloat) {
        self.init(direction: direction, size: CGSize(width: width, height: height), thickness: 10)
    }

    fileprivate func place(_ target: Target, limits: (CGFloat, CGFloat), pane: CGFloat) -> CGFloat?
    {
        position(
            for: target, nativeMinimum: limits.0, nativeMaximum: limits.1, minimumPaneExtent: pane)
    }
}

struct SplitDividerGeometryTests {
    private let divider = SplitDividerGeometry(.right, 110, 200)

    @Test(arguments: [(SplitDirection.right, CGFloat(700)), (.below, 400)])
    func reservesDividerThicknessOnTheSplitAxis(direction: SplitDirection, usable: CGFloat) {
        let geometry = SplitDividerGeometry(direction, 710, 410)
        #expect(geometry.fraction(of: usable / 4) == 0.25)
        #expect(geometry.place(.fraction(nil), limits: (0, usable), pane: 1) == usable / 2)
    }

    @Test(arguments: [nil, -0.1, 0, 1, 1.1, Double.infinity, -Double.infinity, Double.nan])
    func rejectsFractionsThatDoNotDivideTwoVisiblePanes(fraction: Double?) {
        #expect(SplitDividerGeometry.validFraction(fraction) == nil)
        #expect(position(for: fraction, minimum: 0, maximum: 100, pane: 8) == 50)
    }

    @Test(arguments: [CGFloat(-1), 0, 100, 101, .infinity, .nan])
    func doesNotCaptureUnusablePaneGeometry(primaryExtent: CGFloat) {
        let geometry = SplitDividerGeometry(.below, 200, 110)
        #expect(geometry.fraction(of: primaryExtent) == nil)
    }

    @Test(arguments: [CGFloat.zero, 10, 8, .infinity, .nan])
    func rejectsUnusableSplitExtents(height: CGFloat) {
        let geometry = SplitDividerGeometry(.below, 100, height)
        #expect(geometry.fraction(of: 25) == nil)
        #expect(geometry.place(.fraction(0.25), limits: (0, 100), pane: 8) == nil)
    }

    @Test
    func clampsToNativeLimitsAndSpaceForTerminalContent() {
        expectPolicy(
            position(for:minimum:maximum:pane:),
            ((0.25, 0, 100, 0), 25), ((0.25, 20, 85, 8), 25), ((0.05, 20, 85, 8), 20),
            ((0.95, 20, 85, 8), 85), ((0.05, 0, 100, 12), 12), ((0.95, 0, 100, 12), 88),
            ((0.8, 0, 100, 60), 50))
    }

    @Test
    func ignoresInconsistentNativeLimitsAndPaneExtents() {
        expectPolicy(
            position(for:minimum:maximum:pane:),
            ((0.25, 65, 55, 8), nil), ((0.25, .nan, 100, 8), nil),
            ((0.25, 0, .infinity, 8), nil), ((0.25, 0, 100, .nan), nil), ((0.25, 0, 100, -1), nil))
    }

    @Test(
        arguments: [
            (.grow, 50, true, 60), (.shrink, 50, true, 40),
            (.grow, 50, false, 40), (.shrink, 50, false, 60),
            (.grow, 77, true, 80), (.grow, 79, true, 80), (.grow, 79.5, true, nil),
            (.grow, 18, false, 15), (.grow, 80, true, nil), (.grow, 15, false, nil),
            (.grow, 90, true, nil), (.grow, 10, false, nil), (.grow, .nan, true, nil),
            (.grow, .infinity, false, nil), (.grow, 0, true, 15),
        ] as [(PaneResize, CGFloat, Bool, CGFloat?)])
    func resizesEitherPaneUntilItReachesTheLimitWithoutReversing(
        action: PaneResize, from current: CGFloat, primary: Bool, expected: CGFloat?
    ) {
        #expect(
            divider.place(
                .resize(action, primary: primary, from: current), limits: (5, 80), pane: 15)
                == expected)
    }

    @Test
    func ignoresAnUnreachableHalfPointAtTheMinimumSize() {
        let geometry = SplitDividerGeometry(.below, 320, 131)
        for current in [60.0, 60.5, 61.0] {
            for action in [PaneResize.grow, .shrink] {
                #expect(
                    geometry.place(
                        .resize(action, primary: true, from: current), limits: (0, 121), pane: 74)
                        == nil)
            }
        }
        #expect(
            geometry.place(.resize(.grow, primary: true, from: 44), limits: (0, 121), pane: 74)
                == 60.5)
    }

    private func position(for fraction: Double?, minimum: CGFloat, maximum: CGFloat, pane: CGFloat)
        -> CGFloat?
    {
        divider.place(.fraction(fraction), limits: (minimum, maximum), pane: pane)
    }
}

struct SplitDirectionTests {
    @Test
    func choosesTheAccentEdgeFacingTheFocusedPaneInEitherCoordinateDirection() {
        let left = CGRect(x: 0, y: 0, width: 100, height: 60)
        let upright = CGRect(x: 100, y: 0, width: 10, height: 60)
        let right = left.offsetBy(dx: 110, dy: 0)
        #expect(SplitDirection.right.accentEdge(in: upright, nextTo: left) == .minXEdge)
        #expect(SplitDirection.right.accentEdge(in: upright, nextTo: right) == .maxXEdge)

        let across = CGRect(x: 0, y: 60, width: 100, height: 10)
        let other = left.offsetBy(dx: 0, dy: 70)
        #expect(SplitDirection.below.accentEdge(in: across, nextTo: left) == .minYEdge)
        #expect(SplitDirection.below.accentEdge(in: across, nextTo: other) == .maxYEdge)
    }
}
