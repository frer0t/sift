import CoreGraphics
import Foundation

/// Squarified treemap layout (Bruls, Huizing and van Wijk): places the largest values first and keeps
/// cells close to square, so sizes are easy to compare by eye.
public enum Treemap {
    /// One rectangle per value, in the same order as `values`. Zero or negative values get `.zero`.
    public static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var result = Array(repeating: CGRect.zero, count: values.count)
        let total = values.reduce(0) { $0 + max($1, 0) }
        guard total > 0, rect.width > 0, rect.height > 0 else { return result }

        typealias Item = (index: Int, area: Double)
        let scale = Double(rect.width * rect.height) / total
        var pending: [Item] = values.enumerated()
            .filter { $0.element > 0 }
            .map { (index: $0.offset, area: $0.element * scale) }
            .sorted { $0.area > $1.area }
        var free = rect
        var row: [Item] = []

        /// The worst aspect ratio in a row laid along a side of length `side`. Lower is squarer.
        func worst(_ row: [Item], side: Double) -> Double {
            let sum = row.reduce(0) { $0 + $1.area }
            guard sum > 0, side > 0, let largest = row.map(\.area).max(), let smallest = row.map(\.area).min() else {
                return .infinity
            }
            return max(side * side * largest / (sum * sum), (sum * sum) / (side * side * smallest))
        }

        /// Fills a strip along the shorter side of the free space with `row`.
        func place(_ row: [Item]) {
            let sum = row.reduce(0) { $0 + $1.area }
            if free.width >= free.height {
                let width = sum / Double(free.height)
                var y = Double(free.minY)
                for item in row {
                    let height = item.area / width
                    result[item.index] = CGRect(x: Double(free.minX), y: y, width: width, height: height)
                    y += height
                }
                free = CGRect(x: free.minX + width, y: free.minY, width: max(free.width - width, 0), height: free.height)
            } else {
                let height = sum / Double(free.width)
                var x = Double(free.minX)
                for item in row {
                    let width = item.area / height
                    result[item.index] = CGRect(x: x, y: Double(free.minY), width: width, height: height)
                    x += width
                }
                free = CGRect(x: free.minX, y: free.minY + height, width: free.width, height: max(free.height - height, 0))
            }
        }

        while let next = pending.first {
            let side = Double(min(free.width, free.height))
            if row.isEmpty || worst(row + [next], side: side) <= worst(row, side: side) {
                row.append(next)
                pending.removeFirst()
            } else {
                place(row)
                row = []
            }
        }
        if !row.isEmpty { place(row) }
        return result
    }
}
