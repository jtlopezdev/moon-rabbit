import CoreGraphics
import Testing

@testable import MoonRabbit

struct SplitDividerGeometryTests {
    @Test
    func reservesDividerThicknessOnTheSplitAxis() {
        let size = CGSize(width: 710, height: 410)
        let right = SplitDividerGeometry(direction: .right, size: size, thickness: 10)
        let below = SplitDividerGeometry(direction: .below, size: size, thickness: 10)
        #expect(right.fraction(of: 175) == 0.25)
        #expect(below.fraction(of: 100) == 0.25)
        #expect(
            right.position(
                for: .fraction(nil), nativeMinimum: 0, nativeMaximum: 700, minimumPaneExtent: 1)
                == 350)
        #expect(
            below.position(
                for: .fraction(nil), nativeMinimum: 0, nativeMaximum: 400, minimumPaneExtent: 1)
                == 200)
    }

    @Test(arguments: [nil, -0.1, 0, 1, 1.1, Double.infinity, -Double.infinity, Double.nan])
    func rejectsFractionsThatDoNotDivideTwoVisiblePanes(fraction: Double?) {
        #expect(SplitDividerGeometry.validFraction(fraction) == nil)
        #expect(position(for: fraction, minimum: 0, maximum: 100, pane: 8) == 50)
    }

    @Test(arguments: [CGFloat(-1), 0, 100, 101, .infinity, .nan])
    func doesNotCaptureUnusablePaneGeometry(primaryExtent: CGFloat) {
        let geometry = SplitDividerGeometry(
            direction: .below, size: CGSize(width: 200, height: 110), thickness: 10)
        #expect(geometry.fraction(of: primaryExtent) == nil)
    }

    @Test(arguments: [CGFloat.zero, 10, 8, .infinity, .nan])
    func rejectsUnusableSplitExtents(height: CGFloat) {
        let geometry = SplitDividerGeometry(
            direction: .below, size: CGSize(width: 100, height: height), thickness: 10)
        #expect(geometry.fraction(of: 25) == nil)
        #expect(
            geometry.position(
                for: .fraction(0.25), nativeMinimum: 0, nativeMaximum: 100, minimumPaneExtent: 8)
                == nil)
    }

    @Test
    func clampsToNativeLimitsAndSpaceForTerminalContent() {
        #expect(position(for: 0.25, minimum: 0, maximum: 100, pane: 0) == 25)
        #expect(position(for: 0.25, minimum: 20, maximum: 85, pane: 8) == 25)
        #expect(position(for: 0.05, minimum: 20, maximum: 85, pane: 8) == 20)
        #expect(position(for: 0.95, minimum: 20, maximum: 85, pane: 8) == 85)
        #expect(position(for: 0.05, minimum: 0, maximum: 100, pane: 12) == 12)
        #expect(position(for: 0.95, minimum: 0, maximum: 100, pane: 12) == 88)
        #expect(position(for: 0.8, minimum: 0, maximum: 100, pane: 60) == 50)
    }

    @Test
    func ignoresInconsistentNativeLimitsAndPaneExtents() {
        #expect(position(for: 0.25, minimum: 65, maximum: 55, pane: 8) == nil)
        #expect(position(for: 0.25, minimum: .nan, maximum: 100, pane: 8) == nil)
        #expect(position(for: 0.25, minimum: 0, maximum: .infinity, pane: 8) == nil)
        #expect(position(for: 0.25, minimum: 0, maximum: 100, pane: .nan) == nil)
        #expect(position(for: 0.25, minimum: 0, maximum: 100, pane: -1) == nil)
    }

    @Test
    func resizesEitherPaneUntilItReachesTheLimitWithoutReversing() {
        #expect(resize(.grow, from: 50, primary: true) == 60)
        #expect(resize(.shrink, from: 50, primary: true) == 40)
        #expect(resize(.grow, from: 50, primary: false) == 40)
        #expect(resize(.shrink, from: 50, primary: false) == 60)
        #expect(resize(.grow, from: 77, primary: true) == 80)
        #expect(resize(.grow, from: 79, primary: true) == 80)
        #expect(resize(.grow, from: 79.5, primary: true) == nil)
        #expect(resize(.grow, from: 18, primary: false) == 15)
        #expect(resize(.grow, from: 80, primary: true) == nil)
        #expect(resize(.grow, from: 15, primary: false) == nil)
        #expect(resize(.grow, from: 90, primary: true) == nil)
        #expect(resize(.grow, from: 10, primary: false) == nil)
        #expect(resize(.grow, from: .nan, primary: true) == nil)
        #expect(resize(.grow, from: .infinity, primary: false) == nil)
        #expect(resize(.grow, from: 0, primary: true) == 15)
    }

    @Test
    func ignoresAnUnreachableHalfPointAtTheMinimumSize() {
        let geometry = SplitDividerGeometry(
            direction: .below, size: CGSize(width: 320, height: 131), thickness: 10)
        for current in [60.0, 60.5, 61.0] {
            for action in [PaneResize.grow, .shrink] {
                #expect(
                    geometry.position(
                        for: .resize(action, primary: true, from: current), nativeMinimum: 0,
                        nativeMaximum: 121, minimumPaneExtent: 74) == nil)
            }
        }
        #expect(
            geometry.position(
                for: .resize(.grow, primary: true, from: 44), nativeMinimum: 0,
                nativeMaximum: 121, minimumPaneExtent: 74) == 60.5)
    }

    private func resize(_ action: PaneResize, from current: CGFloat, primary: Bool) -> CGFloat? {
        let geometry = SplitDividerGeometry(
            direction: .right, size: CGSize(width: 110, height: 200), thickness: 10)
        return geometry.position(
            for: .resize(action, primary: primary, from: current), nativeMinimum: 5,
            nativeMaximum: 80, minimumPaneExtent: 15)
    }

    private func position(for fraction: Double?, minimum: CGFloat, maximum: CGFloat, pane: CGFloat)
        -> CGFloat?
    {
        let geometry = SplitDividerGeometry(
            direction: .right, size: CGSize(width: 110, height: 200), thickness: 10)
        return geometry.position(
            for: .fraction(fraction), nativeMinimum: minimum, nativeMaximum: maximum,
            minimumPaneExtent: pane)
    }
}
