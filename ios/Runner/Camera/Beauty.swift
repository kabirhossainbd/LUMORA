import CoreGraphics
import Foundation
import Metal
import simd

/// Everything in the Beauty panel. Strengths run from 0 to 1. Twin of Beauty.kt.
struct BeautySettings: Equatable {
  var smooth: Float = 0
  var bright: Float = 0
  var slim: Float = 0
  var jaw: Float = 0
  var chin: Float = 0
  var eyes: Float = 0
  var nose: Float = 0
  var lips: Float = 0
  var lipstick: Float = 0
  var blush: Float = 0
  var shadow: Float = 0
  var liner: Float = 0
  var brows: Float = 0
  var eyeLight: Float = 0
  var lipColor = SIMD3<Float>(1, 1, 1)
  var blushColor = SIMD3<Float>(1, 1, 1)
  var shadowColor = SIMD3<Float>(1, 1, 1)
  var acne: Float = 0
  var rosy: Float = 0
  var clarity: Float = 0
  var sharpen: Float = 0
  var contour: Float = 0
  var teeth: Float = 0
  var darkCircles: Float = 0
  var wrinkles: Float = 0
  /// Brightens the whole picture instead of skin only.
  var brightAll = false

  var needsFace: Bool {
    let tools = [
      slim, jaw, chin, eyes, nose, lips, lipstick, blush, shadow, liner, brows, eyeLight, acne,
      contour, teeth, darkCircles, wrinkles,
    ]
    return tools.contains { $0 > 0.01 }
  }
  /// Whether the picture has to be split into tone and texture.
  var needsLayers: Bool {
    [smooth, bright, rosy, clarity, acne, darkCircles, wrinkles, brows, eyeLight].contains { $0 > 0.01 }
  }
  var isOn: Bool { needsLayers || sharpen > 0.01 || needsFace }
}

extension BeautySettings {
  init(map: [String: Any]) {
    func strength(_ key: String) -> Float {
      max(0, min(1, (map[key] as? NSNumber)?.floatValue ?? 0))
    }
    func color(_ key: String) -> SIMD3<Float> {
      guard let value = (map[key] as? NSNumber)?.int64Value else { return [1, 1, 1] }
      return SIMD3(Float(value >> 16 & 255), Float(value >> 8 & 255), Float(value & 255)) / 255
    }
    self.init(
      smooth: strength("smooth"), bright: strength("bright"), slim: strength("slim"),
      jaw: strength("jaw"), chin: strength("chin"), eyes: strength("eyes"),
      nose: strength("nose"), lips: strength("lips"), lipstick: strength("lipstick"),
      blush: strength("blush"), shadow: strength("shadow"), liner: strength("liner"),
      brows: strength("brows"), eyeLight: strength("eyeLight"), lipColor: color("lipColor"),
      blushColor: color("blushColor"), shadowColor: color("shadowColor"),
      acne: strength("acne"), rosy: strength("rosy"), clarity: strength("clarity"),
      sharpen: strength("sharpen"), contour: strength("contour"), teeth: strength("teeth"),
      darkCircles: strength("darkCircles"), wrinkles: strength("wrinkles"),
      brightAll: map["brightAll"] as? Bool ?? false
    )
  }
}

/// One face. Every point is a position in the upright picture, from 0,0 at the top left to 1,1.
/// "Left" is the left side of the picture.
struct FaceShape {
  typealias Point = SIMD2<Float>
  var outerLips: [Point]
  var innerLips: [Point]
  var eyeLeft: [Point]
  var eyeRight: [Point]
  var browLeft: [Point]
  var browRight: [Point]
  /// Left edge, right edge, left and right side of the nose, chin.
  var marks: [Point]

  private static let parts: [WritableKeyPath<FaceShape, [Point]>] = [
    \.outerLips, \.innerLips, \.eyeLeft, \.eyeRight, \.browLeft, \.browRight, \.marks,
  ]

  /// This face after `move`, which counts in pixels of a picture of `size`.
  func moved(_ move: Move, size: SIMD2<Float>) -> FaceShape {
    var result = self
    for part in Self.parts {
      result[keyPath: part] = self[keyPath: part].map { move.apply($0 * size) / size }
    }
    return result
  }

  /// Places on the face that are easy to follow, in pixels.
  func trackPoints(size: SIMD2<Float>) -> [Point] {
    func some(_ points: [Point], _ count: Int) -> [Point] {
      let step = max(1, points.count / count)
      return stride(from: 0, to: points.count, by: step).map { points[$0] }
    }
    let bridge = (FaceSpace.center(eyeLeft) + FaceSpace.center(eyeRight)) / 2
    let nose = (marks[2] + marks[3]) / 2
    var chosen = [marks[2], marks[3], nose, bridge, (bridge + nose) / 2]
    for eye in [eyeLeft, eyeRight] { chosen += some(eye, 6) }
    for brow in [browLeft, browRight] { chosen += some(brow, 4) }
    chosen += some(outerLips, 7)
    return chosen.map { $0 * size }
  }

  /// Moves from `old` towards this face: slowly while it rests, so nothing trembles.
  ///
  /// `old` is where the face is expected and `before` where it was seen last: once it moves, only
  /// this face counts.
  func steadied(from old: FaceShape?, before: FaceShape?) -> FaceShape {
    guard let old = old else { return self }
    let width = simd_distance(marks[0], marks[1])
    func moved(_ part: WritableKeyPath<FaceShape, [Point]>) -> Float {
      zip(self[keyPath: part], old[keyPath: part]).map { simd_distance($0, $1) }.max()! / max(width, 1e-6)
    }
    guard Self.parts.allSatisfy({ self[keyPath: $0].count == old[keyPath: $0].count }),
      moved(\.marks) <= 0.5
    else { return self }
    let shift = before.map { b in
      zip(marks, b.marks).map { simd_distance($0, $1) }.max()! / max(width, 1e-6)
    } ?? 0
    var result = self
    for part in Self.parts {
      // Each part for itself: a mouth can open while the head rests.
      let k = min(1, 0.35 + max(moved(part), shift) * 12)
      result[keyPath: part] = zip(old[keyPath: part], self[keyPath: part]).map { $0 + ($1 - $0) * k }
    }
    return result
  }
}

/// Coordinates that move and turn with the face: 0,0 between the eyes, x along the line through
/// the eyes, y towards the chin, and 1 is half the width of the face.
struct FaceSpace {
  let shape: FaceShape
  private let aspect: Float
  private let origin: SIMD2<Float>
  private let axis: SIMD2<Float>

  init(_ shape: FaceShape, aspect: Float) {
    self.shape = shape
    self.aspect = aspect
    let left = Self.center(shape.eyeLeft)
    let right = Self.center(shape.eyeRight)
    origin = (left + right) / 2
    let scale = SIMD2<Float>(aspect, 1)
    let along = (right - left) * scale
    let unit = along / max(simd_length(along), 1e-6)
    let half = simd_dot((shape.marks[1] - shape.marks[0]) * scale, unit) / 2
    axis = unit / max(half, 1e-6)
  }

  static func center(_ points: [SIMD2<Float>]) -> SIMD2<Float> {
    points.reduce(.zero, +) / Float(max(points.count, 1))
  }

  func toFace(_ p: SIMD2<Float>) -> SIMD2<Float> {
    let d = (p - origin) * SIMD2(aspect, 1)
    return SIMD2(simd_dot(d, axis), simd_dot(d, SIMD2(-axis.y, axis.x)))
  }

  /// False for faces seen so far from the side that the points no longer make sense.
  var isUsable: Bool {
    toFace(shape.marks[0]).x < -0.25 && toFace(shape.marks[1]).x > 0.25
      && toFace(shape.marks[4]).y > 0.5
  }

  /// What the shader reads for one face.
  var values: [SIMD4<Float>] {
    let eyeL = toFace(Self.center(shape.eyeLeft))
    let eyeR = toFace(Self.center(shape.eyeRight))
    let eyeWidth = [shape.eyeLeft, shape.eyeRight].map { eye -> Float in
      let xs = eye.map { toFace($0).x }
      return xs.max()! - xs.min()!
    }.max()!
    let noseL = toFace(shape.marks[2])
    let noseR = toFace(shape.marks[3])
    let mouth = shape.outerLips.map(toFace)
    let left = mouth.map(\.x).min()!
    let right = mouth.map(\.x).max()!
    let mouthY = (mouth.map(\.y).min()! + mouth.map(\.y).max()!) / 2
    return [
      SIMD4(origin.x, origin.y, axis.x, axis.y),
      SIMD4(eyeL.x, eyeL.y, eyeR.x, eyeR.y),
      SIMD4((noseL.x + noseR.x) / 2, (noseL.y + noseR.y) / 2, abs(noseR.x - noseL.x) / 2, eyeWidth / 2),
      SIMD4((left + right) / 2, mouthY, (right - left) / 2, toFace(shape.marks[4]).y),
      SIMD4(toFace(shape.marks[0]).x, toFace(shape.marks[1]).x, -axis.y, axis.x),
    ]
  }
}

/// Faces turned into what the shader reads: numbers for reshaping and a picture for makeup.
struct FaceFrame {
  static let maxFaces = 2
  static let vectors = 5
  static let none = FaceFrame(count: 0, values: Array(repeating: .zero, count: maxFaces * vectors), mask: nil)

  let count: Int
  let values: [SIMD4<Float>]
  let mask: MTLTexture?
  let shapes: [FaceShape]
  /// The picture the faces were found in.
  let picture: GrayPicture?

  private init(
    count: Int, values: [SIMD4<Float>], mask: MTLTexture?, shapes: [FaceShape] = [],
    picture: GrayPicture? = nil
  ) {
    self.count = count
    self.values = values
    self.mask = mask
    self.shapes = shapes
    self.picture = picture
  }

  /// The same faces after `moves`: only where they are changes, not the makeup itself.
  func moved(_ moves: [Move], size: SIMD2<Float>) -> FaceFrame {
    guard count > 0 else { return self }
    var placed = values
    for (i, move) in moves.enumerated() {
      let base = values[i * Self.vectors]
      let origin = move.apply(SIMD2(base.x, base.y) * size) / size
      // Back through the move, then into the face as before.
      let back = move.m.inverse.transpose
      let across = back * SIMD2(base.z, base.w)
      let edges = values[i * Self.vectors + 4]
      let down = back * SIMD2(edges.z, edges.w)
      placed[i * Self.vectors] = SIMD4(origin.x, origin.y, across.x, across.y)
      placed[i * Self.vectors + 4] = SIMD4(edges.x, edges.y, down.x, down.y)
    }
    return FaceFrame(count: count, values: placed, mask: mask, shapes: shapes, picture: picture)
  }

  /// `aspect` is width / height of the picture the points belong to.
  init(_ faces: [FaceShape], aspect: Float, picture: GrayPicture? = nil) {
    let shown = Array(faces.map { FaceSpace($0, aspect: aspect) }.filter(\.isUsable).prefix(Self.maxFaces))
    guard !shown.isEmpty else {
      self = .none
      return
    }
    var values = shown.flatMap(\.values)
    values += Array(repeating: .zero, count: Self.maxFaces * Self.vectors - values.count)
    self.init(
      count: shown.count, values: values, mask: MakeupMask.draw(shown), shapes: shown.map(\.shape),
      picture: picture
    )
  }
}

/// Paints where each tool works. Each face has four squares, one above the other, with an area each
/// in red, green and blue: lips, cheeks and eyelids; eyeliner, brows and eyes; under the eyes,
/// wrinkles and the open mouth; highlights, shade and the plain skin of the face.
private enum MakeupMask {
  static let cell = 160
  /// The part of the face space that a square covers. The shader uses the same numbers.
  private static let corner = SIMD2<Float>(-1.4, -1.0)
  private static let unit = Float(cell) / 2.8
  private static let device = MTLCreateSystemDefaultDevice()

  static func draw(_ faces: [FaceSpace]) -> MTLTexture? {
    let width = cell * FaceFrame.maxFaces
    let height = cell * 4
    let info = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info
    ), let pixels = context.data else { return nil }
    context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // Rows run from the top, as in the texture.
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.setBlendMode(.plusLighter)
    for (i, face) in faces.enumerated() {
      let on = { (points: [SIMD2<Float>]) in points.map { (face.toFace($0) - corner) * unit } }
      square(context, column: i, row: 0) { first(context, face.shape, on) }
      square(context, column: i, row: 1) { second(context, face.shape, on) }
      square(context, column: i, row: 2) { third(context, face.shape, on) }
      square(context, column: i, row: 3) { fourth(context, face.shape, on) }
    }
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false
    )
    let texture = device?.makeTexture(descriptor: desc)
    texture?.replace(
      region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels,
      bytesPerRow: width * 4
    )
    return texture
  }

  private static func square(_ context: CGContext, column: Int, row: Int, paint: () -> Void) {
    context.saveGState()
    context.translateBy(x: CGFloat(column * cell), y: CGFloat(row * cell))
    // An empty rim keeps neighbouring squares from showing through.
    context.clip(to: CGRect(x: 2, y: 2, width: cell - 4, height: cell - 4))
    paint()
    context.restoreGState()
  }

  private static func first(
    _ context: CGContext, _ shape: FaceShape, _ on: ([SIMD2<Float>]) -> [SIMD2<Float>]
  ) {
    let lips = closed(on(shape.outerLips))
    lips.addPath(closed(on(shape.innerLips)))
    fill(context, lips, [1, 0, 0], blur: 0.025, evenOdd: true)

    let eyes = [on(shape.eyeLeft), on(shape.eyeRight)]
    let brows = [on(shape.browLeft), on(shape.browRight)]
    let mouth = FaceSpace.center(on(shape.outerLips))
    let between = (FaceSpace.center(eyes[0]).x + FaceSpace.center(eyes[1]).x) / 2
    let edges = on([shape.marks[0], shape.marks[1]])
    for (i, (eye, brow)) in zip(eyes, brows).enumerated() {
      let e = FaceSpace.center(eye)
      // The far cheek of a turned head is narrow, and its blush too.
      let reach = abs(edges[i].x - between)
      let aside = min(abs(e.x - between) * 1.35, reach * 0.6)
      let half = min(0.2 * unit, reach * 0.2)
      let cheek = SIMD2(between + (i == 0 ? -aside : aside), e.y + (mouth.y - e.y) * 0.62)
      let oval = CGRect(
        x: CGFloat(cheek.x - half), y: CGFloat(cheek.y - 0.13 * unit),
        width: CGFloat(half * 2), height: CGFloat(0.26 * unit)
      )
      fill(context, CGPath(ellipseIn: oval, transform: nil), [0, 1, 0], blur: 0.16)
      let lid = upperLid(eye)
      let lift = (e.y - FaceSpace.center(brow).y) * 0.5
      let top = lid.enumerated().map { i, p -> SIMD2<Float> in
        let arch = 1 - abs(2 * Float(i) / Float(max(lid.count - 1, 1)) - 1)
        return SIMD2(p.x, p.y - lift * (0.35 + 0.65 * arch))
      }
      fill(context, closed(lid + top.reversed()), [0, 0, 1], blur: 0.05)
    }
  }

  private static func second(
    _ context: CGContext, _ shape: FaceShape, _ on: ([SIMD2<Float>]) -> [SIMD2<Float>]
  ) {
    let eyes = [on(shape.eyeLeft), on(shape.eyeRight)]
    let between = (FaceSpace.center(eyes[0]).x + FaceSpace.center(eyes[1]).x) / 2
    for eye in eyes {
      fill(context, closed(eye), [0, 0, 1], blur: 0.02)
      // From the inner corner outwards, ending in a small wing.
      let lid = upperLid(eye).sorted { abs($0.x - between) < abs($1.x - between) }
      guard let start = lid.first, let end = lid.last else { continue }
      let width = abs(end.x - start.x)
      let outwards: Float = end.x > between ? 1 : -1
      let line = lid + [SIMD2(end.x + outwards * width * 0.16, end.y - width * 0.1)]
      let upper = line.enumerated().map { i, p -> SIMD2<Float> in
        let along = Float(i) / Float(line.count - 1)
        return SIMD2(p.x, p.y - (i == line.count - 1 ? 0 : width * 0.09 * (0.25 + along)))
      }
      fill(context, closed(line + upper.reversed()), [1, 0, 0], blur: 0.012)
    }
    for brow in [shape.browLeft, shape.browRight] {
      fill(context, closed(on(brow)), [0, 1, 0], blur: 0.035)
    }
  }

  private static func third(
    _ context: CGContext, _ shape: FaceShape, _ on: ([SIMD2<Float>]) -> [SIMD2<Float>]
  ) {
    let mouth = on(shape.outerLips)
    let nose = on([shape.marks[2], shape.marks[3]])
    let corners = [mouth.min { $0.x < $1.x }!, mouth.max { $0.x < $1.x }!]
    for (i, eye) in [on(shape.eyeLeft), on(shape.eyeRight)].enumerated() {
      let outwards: Float = i == 0 ? -1 : 1
      let middle = FaceSpace.center(eye)
      let low = eye.map(\.y).max()!
      let half = (eye.map(\.x).max()! - eye.map(\.x).min()!) / 2
      // A crescent below the lower lid.
      let under = CGMutablePath()
      under.move(to: point(middle.x - half * 1.1, low - half * 0.1))
      under.addQuadCurve(
        to: point(middle.x + half * 1.1, low - half * 0.1), control: point(middle.x, low + half * 0.35)
      )
      under.addQuadCurve(
        to: point(middle.x - half * 1.1, low - half * 0.1), control: point(middle.x, low + half * 1.7)
      )
      fill(context, under, [1, 0, 0], blur: 0.045)
      // Laugh lines, crow's feet and below the eyes.
      let line = CGMutablePath()
      line.move(to: point(nose[i].x + outwards * 0.02 * unit, nose[i].y - 0.06 * unit))
      line.addQuadCurve(
        to: point(corners[i].x + outwards * 0.1 * unit, corners[i].y + 0.05 * unit),
        control: point(corners[i].x + outwards * 0.12 * unit, (nose[i].y + corners[i].y) / 2)
      )
      let stroke = line.copy(
        strokingWithWidth: CGFloat(0.13 * unit), lineCap: .butt, lineJoin: .round, miterLimit: 1
      )
      fill(context, stroke, [0, 1, 0], blur: 0.05)
      fill(context, under, [0, 1, 0], blur: 0.05)
      let x = middle.x + outwards * half * 1.55
      fill(context, oval(x, middle.y + half * 0.05, half * 0.45, half * 0.55), [0, 1, 0], blur: 0.05)
    }
    let brows = on(shape.browLeft) + on(shape.browRight)
    let top = brows.map(\.y).min()!
    fill(
      context, oval(FaceSpace.center(brows).x, top - 0.23 * unit, 0.55 * unit, 0.19 * unit),
      [0, 1, 0], blur: 0.06
    )
    fill(context, closed(on(shape.innerLips)), [0, 0, 1], blur: 0.012)
  }

  private static func fourth(
    _ context: CGContext, _ shape: FaceShape, _ on: ([SIMD2<Float>]) -> [SIMD2<Float>]
  ) {
    let marks = on(shape.marks)
    let (left, right, noseLeft, noseRight, chin) = (marks[0], marks[1], marks[2], marks[3], marks[4])
    let eyes = [on(shape.eyeLeft), on(shape.eyeRight)]
    let brows = [on(shape.browLeft), on(shape.browRight)]
    let between = (FaceSpace.center(eyes[0]) + FaceSpace.center(eyes[1])) / 2
    let (middle, eyeY) = (between.x, between.y)
    let tip = (noseLeft + noseRight) / 2
    let mouth = FaceSpace.center(on(shape.outerLips))

    let top = brows.flatMap { $0 }.map(\.y).min()! - 0.38 * unit
    let low = chin.y - eyeY
    let face = CGMutablePath()
    face.move(to: point(middle, top))
    for (from, side) in [(true, right), (false, left)] {
      let upper = [
        point(side.x * 0.75 + middle * 0.25, top), point(side.x, top + 0.25 * unit),
      ]
      let lower = [
        point(side.x, eyeY + low * 0.6), point(chin.x + (side.x - middle) * 0.55, chin.y),
      ]
      if from {
        face.addCurve(to: point(side.x, eyeY), control1: upper[0], control2: upper[1])
        face.addCurve(to: point(chin.x, chin.y), control1: lower[0], control2: lower[1])
      } else {
        face.addCurve(to: point(side.x, eyeY), control1: lower[1], control2: lower[0])
        face.addCurve(to: point(middle, top), control1: upper[1], control2: upper[0])
      }
    }
    face.closeSubpath()
    fill(context, face, [0, 0, 1], blur: 0.05)
    // Everything on the face that is not skin.
    context.setBlendMode(.normal)
    for part in eyes + brows + [on(shape.outerLips)] {
      fill(context, closed(part), [0, 0, 0], blur: 0.04)
    }
    context.setBlendMode(.plusLighter)

    func shade(_ color: SIMD3<Float>, _ x: Float, _ y: Float, _ w: Float, _ h: Float, _ blur: Float, _ turn: Float = 0) {
      var place = CGAffineTransform(translationX: CGFloat(x), y: CGFloat(y))
        .rotated(by: CGFloat(turn) * .pi / 180)
      let path = oval(0, 0, w * unit, h * unit).copy(using: &place)!
      fill(context, path, color, blur: blur)
    }
    let bridge = (tip.y - eyeY) / unit
    let light = SIMD3<Float>(1, 0, 0)
    let dark = SIMD3<Float>(0, 1, 0)
    shade(light, (middle + tip.x) / 2, eyeY + bridge * 0.45 * unit, 0.035, bridge * 0.42, 0.05)
    shade(light, middle, top + 0.2 * unit, 0.3, 0.09, 0.12)
    shade(light, chin.x, mouth.y + (chin.y - mouth.y) * 0.62, 0.12, 0.05, 0.08)
    for (i, eye) in eyes.enumerated() {
      let outwards: Float = i == 0 ? -1 : 1
      let edge = i == 0 ? left : right
      let x = FaceSpace.center(eye).x + outwards * 0.14 * unit
      shade(light, x, eyeY + (tip.y - eyeY) * 0.58, 0.17, 0.045, 0.08, -outwards * 22)
      // The hollow of the cheek and the line of the jaw.
      shade(
        dark, edge.x - outwards * 0.2 * unit, tip.y + (mouth.y - tip.y) * 0.1, 0.3, 0.06, 0.2,
        -outwards * 34
      )
      shade(
        dark, chin.x + outwards * 0.62 * unit, mouth.y + (chin.y - mouth.y) * 0.45, 0.3, 0.05, 0.11,
        -outwards * 48
      )
      let side = i == 0 ? noseLeft : noseRight
      shade(
        dark, (middle + side.x) / 2 + outwards * 0.035 * unit, eyeY + bridge * 0.5 * unit, 0.02,
        bridge * 0.34, 0.045
      )
    }
  }

  private static func point(_ x: Float, _ y: Float) -> CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }

  private static func oval(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> CGPath {
    CGPath(
      ellipseIn: CGRect(
        x: CGFloat(x - w), y: CGFloat(y - h), width: CGFloat(w * 2), height: CGFloat(h * 2)
      ), transform: nil
    )
  }

  /// The upper edge of the eye from left to right, corners included.
  private static func upperLid(_ eye: [SIMD2<Float>]) -> [SIMD2<Float>] {
    guard let a = eye.min(by: { $0.x < $1.x }), let b = eye.max(by: { $0.x < $1.x }) else { return [] }
    let slope = (b.y - a.y) / max(b.x - a.x, 1e-3)
    return eye.filter { $0 == a || $0 == b || $0.y < a.y + ($0.x - a.x) * slope }
      .sorted { $0.x < $1.x }
  }

  private static func closed(_ points: [SIMD2<Float>]) -> CGMutablePath {
    let path = CGMutablePath()
    path.addLines(between: points.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
    path.closeSubpath()
    return path
  }

  /// Core Graphics only blurs shadows, so this draws the shadow of a shape that is out of view.
  private static func fill(
    _ context: CGContext, _ path: CGPath, _ color: SIMD3<Float>, blur: Float, evenOdd: Bool = false
  ) {
    let away: CGFloat = 4000
    context.saveGState()
    let paint = CGColor(
      red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1
    )
    // Shadow offsets ignore the current transform. Twice the radius matches Android's blur.
    context.setShadow(
      offset: CGSize(width: away, height: 0), blur: CGFloat(max(blur * unit, 0.5)) * 2, color: paint
    )
    context.translateBy(x: -away, y: 0)
    context.addPath(path)
    context.setFillColor(paint)
    context.fillPath(using: evenOdd ? .evenOdd : .winding)
    context.restoreGState()
  }
}
