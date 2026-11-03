import CoreGraphics
import Foundation
import Testing
@testable import SiftCore

@Suite struct TreemapTests {
    let bounds = CGRect(x: 0, y: 0, width: 600, height: 240)

    @Test func areasAreProportionalAndFillTheBounds() {
        let values: [Double] = [4.9, 2.3, 1.8, 1.3, 1.2, 1.1, 0.6, 0.2]
        let rects = Treemap.layout(values, in: bounds)
        let total = values.reduce(0, +)
        for (value, rect) in zip(values, rects) {
            let expected = Double(bounds.width * bounds.height) * value / total
            #expect(abs(Double(rect.width * rect.height) - expected) < 0.5)
        }
        let covered = rects.reduce(0.0) { $0 + Double($1.width * $1.height) }
        #expect(abs(covered - Double(bounds.width * bounds.height)) < 1)
    }

    @Test func cellsStayInsideAndDoNotOverlap() {
        let rects = Treemap.layout([5, 3, 3, 2, 1, 1, 0.5], in: bounds)
        for rect in rects {
            #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(rect))
        }
        for i in rects.indices {
            for j in rects.indices where j > i {
                let overlap = rects[i].intersection(rects[j])
                #expect(overlap.isNull || overlap.width * overlap.height < 0.01)
            }
        }
    }

    @Test func keepsInputOrderAndSkipsEmptyValues() {
        let rects = Treemap.layout([1, 0, 3, -2], in: bounds)
        #expect(rects[1] == .zero)
        #expect(rects[3] == .zero)
        #expect(rects[2].width * rects[2].height > rects[0].width * rects[0].height)
    }

    @Test func handlesNothingToLayOut() {
        #expect(Treemap.layout([], in: bounds).isEmpty)
        #expect(Treemap.layout([0, 0], in: bounds) == [.zero, .zero])
        #expect(Treemap.layout([1], in: .zero) == [.zero])
    }

    @Test func cellsAreReasonablySquare() {
        let rects = Treemap.layout(Array(repeating: 1, count: 12), in: CGRect(x: 0, y: 0, width: 400, height: 300))
        for rect in rects {
            #expect(max(rect.width / rect.height, rect.height / rect.width) < 3)
        }
    }
}
