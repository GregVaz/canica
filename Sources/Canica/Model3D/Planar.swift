import Dispatch
import simd

/// A closed outline in the (x, z) plane of the mouse, with a signed distance to it.
struct Outline: Sendable {
    let points: [Vec2]

    /// A smooth closed curve through the control points (Catmull-Rom), as a polyline.
    init(through controls: [Vec2], subdivisions: Int = 32) {
        var result: [Vec2] = []
        let count = controls.count
        for index in 0..<count {
            let p0 = controls[(index + count - 1) % count], p1 = controls[index]
            let p2 = controls[(index + 1) % count], p3 = controls[(index + 2) % count]
            for step in 0..<subdivisions {
                let t = Float(step) / Float(subdivisions)
                let t2 = t * t, t3 = t2 * t
                result.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                                     + (3 * p1 - p0 - 3 * p2 + p3) * t3))
            }
        }
        points = result
    }

    /// A polygon with straight edges.
    init(polygon: [Vec2]) { points = polygon }

    /// Negative inside, in millimetres.
    func distance(_ p: Vec2) -> Float {
        var best = Float.greatestFiniteMagnitude
        var inside = false
        var previous = points[points.count - 1]
        for current in points {
            let edge = current - previous, toPoint = p - previous
            let t = min(max(simd_dot(toPoint, edge) / simd_dot(edge, edge), 0), 1)
            best = min(best, simd_length_squared(toPoint - edge * t))
            // Crossing count for the sign.
            if (current.y > p.y) != (previous.y > p.y),
               p.x < previous.x + (p.y - previous.y) / (current.y - previous.y) * edge.x {
                inside.toggle()
            }
            previous = current
        }
        return inside ? -best.squareRoot() : best.squareRoot()
    }

    /// The smallest and largest x of the outline at each z of a range, for shaping the cross-section.
    func extents(zRange: ClosedRange<Float>, step: Float) -> (left: Profile, right: Profile) {
        var left: [Float] = [], right: [Float] = []
        var z = zRange.lowerBound
        while z <= zRange.upperBound + 0.001 {
            var low = Float.greatestFiniteMagnitude, high = -Float.greatestFiniteMagnitude
            var previous = points[points.count - 1]
            for current in points {
                if (current.y > z) != (previous.y > z) {
                    let x = previous.x + (z - previous.y) / (current.y - previous.y) * (current.x - previous.x)
                    low = min(low, x)
                    high = max(high, x)
                }
                previous = current
            }
            if low > high { low = 0; high = 0 }
            left.append(low)
            right.append(high)
            z += step
        }
        return (Profile(start: zRange.lowerBound, step: step, values: left),
                Profile(start: zRange.lowerBound, step: step, values: right))
    }
}

/// Samples of a function of one variable, read back with linear interpolation.
struct Profile: Sendable {
    let start: Float, step: Float
    let values: [Float]

    init(start: Float, step: Float, values: [Float]) {
        self.start = start
        self.step = step
        self.values = values
    }

    /// A smooth curve through (position, value) pairs, resampled at a fixed step.
    init(through pairs: [(Float, Float)], step: Float = 0.5) {
        let lower = pairs[0].0, upper = pairs[pairs.count - 1].0
        var samples: [Float] = []
        var position = lower
        while position <= upper + 0.001 {
            samples.append(Self.interpolate(pairs, at: position))
            position += step
        }
        self.init(start: lower, step: step, values: samples)
    }

    /// Monotone cubic (Fritsch-Carlson) so that the curve never overshoots the measured points.
    private static func interpolate(_ pairs: [(Float, Float)], at x: Float) -> Float {
        let count = pairs.count
        var slopes = (0..<count - 1).map { (pairs[$0 + 1].1 - pairs[$0].1) / (pairs[$0 + 1].0 - pairs[$0].0) }
        var tangents = [Float](repeating: 0, count: count)
        tangents[0] = slopes[0]
        tangents[count - 1] = slopes[count - 2]
        for index in 1..<count - 1 {
            tangents[index] = slopes[index - 1] * slopes[index] <= 0 ? 0 : (slopes[index - 1] + slopes[index]) / 2
        }
        for index in 0..<count - 1 where slopes[index] != 0 {
            let a = tangents[index] / slopes[index], b = tangents[index + 1] / slopes[index]
            let scale = a * a + b * b
            if scale > 9 {
                tangents[index] = 3 * a / scale.squareRoot() * slopes[index]
                tangents[index + 1] = 3 * b / scale.squareRoot() * slopes[index]
            }
        }
        slopes.removeAll()
        var segment = 0
        while segment < count - 2, x > pairs[segment + 1].0 { segment += 1 }
        let x0 = pairs[segment].0, x1 = pairs[segment + 1].0
        let h = x1 - x0, t = min(max((x - x0) / h, 0), 1)
        let t2 = t * t, t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * pairs[segment].1 + (t3 - 2 * t2 + t) * h * tangents[segment]
            + (-2 * t3 + 3 * t2) * pairs[segment + 1].1 + (t3 - t2) * h * tangents[segment + 1]
    }

    /// A blurred copy: three passes of a moving average, about `sigma` wide.
    func smoothed(sigma: Float) -> Profile {
        let radius = max(Int((sigma / step).rounded()), 1)
        var current = values
        for _ in 0..<3 {
            var next = current
            for index in current.indices {
                let low = max(index - radius, 0), high = min(index + radius, current.count - 1)
                var sum: Float = 0
                for neighbour in low...high { sum += current[neighbour] }
                next[index] = sum / Float(high - low + 1)
            }
            current = next
        }
        return Profile(start: start, step: step, values: current)
    }

    func value(at x: Float) -> Float {
        let position = (x - start) / step
        if position <= 0 { return values[0] }
        let last = Float(values.count - 1)
        if position >= last { return values[values.count - 1] }
        let index = Int(position), t = position - Float(index)
        return values[index] * (1 - t) + values[index + 1] * t
    }
}

/// A 2D function sampled once on a grid and read back with bilinear interpolation, so that the
/// body field costs a few memory reads instead of a walk along a polygon.
struct Grid2D: Sendable {
    let minimum: Vec2
    let step: Float
    let columns: Int, rows: Int
    let values: [Float]

    init(minimum: Vec2, maximum: Vec2, step: Float, _ function: @Sendable (Vec2) -> Float) {
        self.minimum = minimum
        self.step = step
        columns = Int(((maximum.x - minimum.x) / step).rounded(.up)) + 1
        rows = Int(((maximum.y - minimum.y) / step).rounded(.up)) + 1
        let columns = self.columns, rows = self.rows
        let buffer = UnsafeMutableBufferPointer<Float>.allocate(capacity: columns * rows)
        defer { buffer.deallocate() }
        nonisolated(unsafe) let output = buffer
        DispatchQueue.concurrentPerform(iterations: rows) { row in
            for column in 0..<columns {
                output[row * columns + column] = function(minimum + Vec2(Float(column), Float(row)) * step)
            }
        }
        values = Array(buffer)
    }

    func value(at p: Vec2) -> Float {
        let q = (p - minimum) / step
        let cx = min(max(q.x, 0), Float(columns - 1)), cy = min(max(q.y, 0), Float(rows - 1))
        let x0 = min(Int(cx), columns - 2), y0 = min(Int(cy), rows - 2)
        let tx = cx - Float(x0), ty = cy - Float(y0)
        let i = y0 * columns + x0
        let top = values[i] * (1 - tx) + values[i + 1] * tx
        let bottom = values[i + columns] * (1 - tx) + values[i + columns + 1] * tx
        let inside = top * (1 - ty) + bottom * ty
        // Outside the sampled area the distance keeps growing instead of flattening out.
        let overshoot = simd_length(q - Vec2(cx, cy)) * step
        return inside + overshoot
    }
}
