import CoreVideo
import simd

/// A move in pixels. Besides turning and scaling it can lean and squeeze, which is what a face
/// does when the head turns away.
struct Move {
  var m = matrix_identity_float2x2
  var t = SIMD2<Float>.zero

  func apply(_ p: SIMD2<Float>) -> SIMD2<Float> { m * p + t }

  /// First `other`, then this one.
  func after(_ other: Move) -> Move { Move(m: m * other.m, t: apply(other.t)) }
}

/// One small gray picture with ever smaller copies of itself.
final class GrayPicture {
  final class Level {
    let width: Int
    let height: Int
    let pixels: UnsafeMutablePointer<Float>

    init(width: Int, height: Int) {
      self.width = width
      self.height = height
      pixels = .allocate(capacity: width * height)
      pixels.initialize(repeating: 0, count: width * height)
    }

    deinit { pixels.deallocate() }

    @inline(__always) func at(_ x: Float, _ y: Float) -> Float {
      let (ix, iy) = (Int(x), Int(y))
      let (fx, fy) = (x - Float(ix), y - Float(iy))
      let p = pixels + (iy * width + ix)
      let upper = p[0] + (p[1] - p[0]) * fx
      let lower = p[width] + (p[width + 1] - p[width]) * fx
      return upper + (lower - upper) * fy
    }

    /// Whether a window around this place lies in the picture.
    @inline(__always) func holds(_ p: SIMD2<Float>, margin: Float) -> Bool {
      p.x >= margin && p.y >= margin && p.x < Float(width) - margin - 1
        && p.y < Float(height) - margin - 1
    }
  }

  static let count = 3
  let levels: [Level]
  var size: SIMD2<Float> { SIMD2(Float(levels[0].width), Float(levels[0].height)) }

  init(width: Int, height: Int) {
    levels = (0..<Self.count).map { Level(width: width >> $0, height: height >> $0) }
  }

  /// Shrinks an upright BGRA picture of the same shape.
  func read(_ buffer: CVPixelBuffer) {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self)
    else { return }
    let row = CVPixelBufferGetBytesPerRow(buffer)
    let out = levels[0]
    // Four by four samples for each pixel.
    let columns = (0..<out.width * 4).map {
      ($0 * 2 + 1) * CVPixelBufferGetWidth(buffer) / (out.width * 8) * 4
    }
    let rows = (0..<out.height * 4).map {
      ($0 * 2 + 1) * CVPixelBufferGetHeight(buffer) / (out.height * 8) * row
    }
    columns.withUnsafeBufferPointer { columns in
      for y in 0..<out.height {
        for x in 0..<out.width {
          var sum = 0
          for v in 0..<4 {
            let line = base + rows[y * 4 + v]
            for u in 0..<4 {
              let p = line + columns[x * 4 + u]
              sum += Int(p[0]) + 2 * Int(p[1]) + Int(p[2])
            }
          }
          out.pixels[y * out.width + x] = Float(sum) / 64
        }
      }
    }
    for i in 1..<Self.count { halve(levels[i - 1], levels[i]) }
  }

  private func halve(_ from: Level, _ to: Level) {
    for y in 0..<to.height {
      for x in 0..<to.width {
        let p = from.pixels + (y * 2 * from.width + x * 2)
        to.pixels[y * to.width + x] = (p[0] + p[1] + p[from.width] + p[from.width + 1]) / 4
      }
    }
  }
}

/// Finds out how a face moved from one picture to the next. It is far quicker than searching for
/// the face again, so it can be done for every single picture: first the face as a whole is
/// looked for nearby, then each point is followed on its own, and what most points agree on
/// counts. Twin of FaceMotion.kt.
struct FaceMotion {
  private static let top = GrayPicture.count - 1
  /// In pixels of the smallest picture, so a face may jump by a fifth of the width.
  private static let reach = 7
  private static let half = 3
  private static let margin: Float = 4
  private static let area = (half * 2 + 1) * (half * 2 + 1)

  /// `points` are places in `from`; `guess` is roughly where they went.
  func find(
    from: GrayPicture, to: GrayPicture, points: [SIMD2<Float>], guess: Move = Move()
  ) -> Move {
    guard points.count >= 4 else { return guess }
    let start = shifted(from, to, points, guess)
    let followed = points.map { follow(from, to, $0, start.apply($0)) }
    return agree(points, followed, start)
  }

  /// Tries places around `guess` and takes the one where the face looks most alike.
  private func shifted(
    _ from: GrayPicture, _ to: GrayPicture, _ points: [SIMD2<Float>], _ guess: Move
  ) -> Move {
    let step = Float(1 << Self.top)
    let (a, b) = (from.levels[Self.top], to.levels[Self.top])
    let low = points.reduce(points[0]) { simd_min($0, $1) }
    let high = points.reduce(points[0]) { simd_max($0, $1) }
    let middle = (low + high) / 2
    let go = ((guess.apply(middle) - middle) / step).rounded(.toNearestOrAwayFromZero)
    guard abs(go.x) < 10_000, abs(go.y) < 10_000 else { return guess }
    func cell(_ v: Float, _ limit: Int) -> Int { min(max(Int(v / step), 0), limit - 1) }
    let (x0, x1) = (cell(low.x, a.width), cell(high.x, a.width))
    let (y0, y1) = (cell(low.y, a.height), cell(high.y, a.height))
    var best = Float.greatestFiniteMagnitude
    var found = SIMD2<Float>.zero
    for sy in -Self.reach...Self.reach {
      for sx in -Self.reach...Self.reach {
        let (dx, dy) = (Int(go.x) + sx, Int(go.y) + sy)
        let (left, right) = (max(x0, -dx), min(x1, b.width - 1 - dx))
        let (upper, lower) = (max(y0, -dy), min(y1, b.height - 1 - dy))
        guard left <= right, upper <= lower else { continue }
        let n = (right - left + 1) * (lower - upper + 1)
        guard n * 3 >= (x1 - x0 + 1) * (y1 - y0 + 1) else { continue }
        var sum: Float = 0
        var squares: Float = 0
        for y in upper...lower {
          let p = a.pixels + y * a.width
          let q = b.pixels + ((y + dy) * b.width + dx)
          for x in left...right {
            let d = p[x] - q[x]
            sum += d
            squares += d * d
          }
        }
        // Without the average, so a change of exposure does not count. Near is likelier than far.
        let score = ((squares - sum * sum / Float(n)) / Float(n) + 1)
          * (1 + 0.004 * Float(sx * sx + sy * sy))
        if score < best {
          best = score
          found = SIMD2(Float(sx), Float(sy))
        }
      }
    }
    return Move(m: guess.m, t: guess.t + found * step)
  }

  /// Lucas-Kanade: slides a small window until it matches, from the smallest picture up.
  private func follow(
    _ from: GrayPicture, _ to: GrayPicture, _ point: SIMD2<Float>, _ start: SIMD2<Float>
  ) -> (at: SIMD2<Float>, trust: Float) {
    let nothing = (at: start, trust: Float(0))
    var go = start
    var window = [SIMD3<Float>](repeating: .zero, count: Self.area)
    for l in (0...Self.top).reversed() {
      let scale = 1 / Float(1 << l)
      let (a, b) = (from.levels[l], to.levels[l])
      // Middles of pixels, not their corners.
      let p = (point + 0.5) * scale - 0.5
      var q = (go + 0.5) * scale - 0.5
      guard a.holds(p, margin: Self.margin), b.holds(q, margin: Self.margin) else { return nothing }
      var (xx, xy, yy, mean): (Float, Float, Float, Float) = (0, 0, 0, 0)
      var k = 0
      for v in -Self.half...Self.half {
        for u in -Self.half...Self.half {
          let (x, y) = (p.x + Float(u), p.y + Float(v))
          let sx = (a.at(x + 1, y) - a.at(x - 1, y)) / 2
          let sy = (a.at(x, y + 1) - a.at(x, y - 1)) / 2
          let c = a.at(x, y)
          window[k] = SIMD3(sx, sy, c)
          mean += c
          xx += sx * sx
          xy += sx * sy
          yy += sy * sy
          k += 1
        }
      }
      let area = Float(Self.area)
      mean /= area
      let det = xx * yy - xy * xy
      let weakest = (xx + yy - ((xx - yy) * (xx - yy) + 4 * xy * xy).squareRoot()) / 2 / area
      if weakest < 0.4 {
        // Nothing to hold on to here.
        if l == 0 { return nothing }
        continue
      }
      var left: Float = 0
      for _ in 0..<8 {
        var other: Float = 0
        for v in -Self.half...Self.half {
          for u in -Self.half...Self.half { other += b.at(q.x + Float(u), q.y + Float(v)) }
        }
        other /= area
        var e = SIMD2<Float>.zero
        left = 0
        k = 0
        for v in -Self.half...Self.half {
          for u in -Self.half...Self.half {
            let w = window[k]
            let d = (w.z - mean) - (b.at(q.x + Float(u), q.y + Float(v)) - other)
            e += SIMD2(w.x, w.y) * d
            left += abs(d)
            k += 1
          }
        }
        let step = SIMD2(yy * e.x - xy * e.y, xx * e.y - xy * e.x) / det
        q += step
        guard b.holds(q, margin: Self.margin) else { return nothing }
        if simd_length_squared(step) < 0.0009 { break }
      }
      go = (q + 0.5) / scale - 0.5
      if l == 0 { return (go, 1 / (1 + left / area / 4)) }
    }
    return nothing
  }

  /// The move that most points agree on; points that went elsewhere lose their say.
  private func agree(
    _ points: [SIMD2<Float>], _ followed: [(at: SIMD2<Float>, trust: Float)], _ start: Move
  ) -> Move {
    var move = start
    var say: [Float] = []
    for round in 0..<6 {
      // At first only points that stayed near the first guess are believed.
      let width: Float = round < 3 ? 12 : 4.5
      say = zip(points, followed).map { point, to -> Float in
        let far = simd_distance_squared(move.apply(point), to.at)
        if round == 0 { return to.trust / (1 + far / 16) }
        let t = far / (width * width)
        return t < 1 ? to.trust * (1 - t) * (1 - t) : 0
      }
      guard say.filter({ $0 > 0.05 }).count >= 5 else { return move }
      let total = say.reduce(0, +)
      var (p, q) = (SIMD2<Float>.zero, SIMD2<Float>.zero)
      for i in points.indices {
        p += points[i] * say[i]
        q += followed[i].at * say[i]
      }
      p /= total
      q /= total
      var (spread, dot, cross): (Float, Float, Float) = (0, 0, 0)
      for i in points.indices {
        let a = points[i] - p
        let b = followed[i].at - q
        spread += say[i] * simd_length_squared(a)
        dot += say[i] * simd_dot(a, b)
        cross += say[i] * (a.x * b.y - a.y * b.x)
      }
      guard spread >= 1 else { return move }
      // A head cannot grow or turn much from one picture to the next.
      let (a, b) = (min(max(dot / spread, 0.8), 1.25), min(max(cross / spread, -0.3), 0.3))
      move = Move(m: simd_float2x2(columns: (SIMD2(a, b), SIMD2(-b, a))))
      move.t = q - move.apply(p)
    }
    return leaned(points, followed, say, move)
  }

  /// Adds to `move` what turning and scaling cannot explain: the mouth and the eyes shift against
  /// each other when the head turns. Held back a little, because it needs all points at once.
  private func leaned(
    _ points: [SIMD2<Float>], _ followed: [(at: SIMD2<Float>, trust: Float)], _ say: [Float],
    _ move: Move
  ) -> Move {
    let total = say.reduce(0, +)
    guard total >= 1 else { return move }
    let left = zip(points, followed).map { $1.at - move.apply($0) }
    var (p, r) = (SIMD2<Float>.zero, SIMD2<Float>.zero)
    for i in points.indices {
      p += points[i] * say[i] / total
      r += left[i] * say[i] / total
    }
    var (spread, by) = (simd_float2x2(0), simd_float2x2(0))
    for i in points.indices {
      let (a, b) = (points[i] - p, left[i] - r)
      spread += simd_float2x2(columns: (a * a.x, a * a.y)) * say[i]
      by += simd_float2x2(columns: (b * a.x, b * a.y)) * say[i]
    }
    let hold = 0.06 * (spread[0][0] + spread[1][1]) + 1
    var lean = by * (spread + simd_float2x2(diagonal: SIMD2(hold, hold))).inverse
    for c in 0..<2 { lean[c] = simd_clamp(lean[c], SIMD2(-0.2, -0.2), SIMD2(0.2, 0.2)) }
    return Move(m: move.m + lean, t: move.t + r - lean * p)
  }
}

/// Keeps faces in place in every picture. The search takes longer than one picture lasts, so its
/// answer is always about an earlier one: the motion since then is added, and motion alone
/// carries the face until the next answer. For one thread.
final class FaceFollower {
  private static let width = 144
  private let tracker: FaceTracker
  private let motion = FaceMotion()
  private var pool: [GrayPicture] = []
  private var previous: GrayPicture?
  private var shown = FaceFrame.none
  private var points: [[SIMD2<Float>]] = []
  /// For each face: from the picture it was found in to now, and from the last search to now.
  private var moves: [Move] = []
  private var sinceSearch: [Move] = []

  init(_ tracker: FaceTracker) { self.tracker = tracker }

  func update(_ buffer: CVPixelBuffer) -> FaceFrame {
    let height = Self.width * CVPixelBufferGetHeight(buffer) / CVPixelBufferGetWidth(buffer) / 4 * 4
    var answer = tracker.latest
    let size = SIMD2(Float(Self.width), Float(height))
    if pool.first?.size != size {
      // Another shape of picture: what was known no longer fits.
      pool = (0..<5).map { _ in GrayPicture(width: Self.width, height: height) }
      previous = nil
      shown = .none
      (points, moves, sinceSearch) = ([], [], [])
    }
    if let picture = answer.picture, picture.size != size { answer = .none }
    let now = pool.first { $0 !== previous && $0 !== answer.picture && $0 !== tracker.searching }!
    now.read(buffer)
    if answer.picture !== shown.picture {
      let old = shown.shapes
      points = answer.shapes.map { $0.trackPoints(size: size) }
      moves = answer.shapes.enumerated().map { i, shape in
        let near = old.indices.min {
          simd_distance(old[$0].marks[4], shape.marks[4])
            < simd_distance(old[$1].marks[4], shape.marks[4])
        }
        let guess = near.flatMap { $0 < sinceSearch.count ? sinceSearch[$0] : nil } ?? Move()
        return motion.find(from: answer.picture!, to: now, points: points[i], guess: guess)
      }
      sinceSearch = moves
      shown = answer
    } else if let previous = previous, !moves.isEmpty {
      for i in moves.indices {
        let here = points[i].map(moves[i].apply)
        let step = motion.find(from: previous, to: now, points: here)
        moves[i] = step.after(moves[i])
        if i < sinceSearch.count { sinceSearch[i] = step.after(sinceSearch[i]) }
      }
    }
    previous = now
    let placed = shown.moved(moves, size: size)
    if tracker.isIdle, tracker.latest.picture === answer.picture {
      let expected = zip(shown.shapes, moves).map { $0.moved($1, size: size) }
      tracker.submit(buffer, gray: now, expected: expected)
      sinceSearch = moves.map { _ in Move() }
    }
    return placed
  }
}
