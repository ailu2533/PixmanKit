@testable import PixmanKit
import Testing

@Test
func fromXYWHPreservesBounds() {
    let rect = DirtyRect32.fromXYWH(x: -5, y: 7, width: 9, height: 11)
    #expect(rect == DirtyRect32(x1: -5, y1: 7, x2: 4, y2: 18))
}
