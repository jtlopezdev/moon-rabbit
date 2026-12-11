import CoreGraphics
import Testing

@testable import MoonRabbit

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
