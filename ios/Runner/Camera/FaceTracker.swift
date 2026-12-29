import CoreVideo
import Foundation
import Vision

/// Finds faces on the device; pictures never leave the phone.
final class FaceTracker {
  private let queue = DispatchQueue(label: "lumora.faces", qos: .userInitiated)
  private let lock = NSLock()
  private var busy = false
  private var newest = FaceFrame.none
  private var missed = 0
  /// How faces are found; tests put a known face here.
  let find: (CVPixelBuffer) -> [FaceShape]

  init(find: @escaping (CVPixelBuffer) -> [FaceShape] = FaceTracker.search) { self.find = find }

  var latest: FaceFrame {
    lock.lock()
    defer { lock.unlock() }
    return newest
  }

  var isIdle: Bool {
    lock.lock()
    defer { lock.unlock() }
    return !busy
  }

  /// The gray copy of the picture being searched. Only for the thread that submits.
  private(set) var searching: GrayPicture?

  /// Looks at `picture` unless the previous search is still running. `gray` is a copy of it, and
  /// `expected` is where the known faces are in it.
  func submit(_ picture: CVPixelBuffer, gray: GrayPicture, expected: [FaceShape]) {
    lock.lock()
    let start = !busy
    busy = true
    lock.unlock()
    guard start else { return }
    searching = gray
    queue.async { [self] in
      var result: FaceFrame?
      let found = find(picture)
      // One missed picture must not make the makeup blink.
      if found.isEmpty, !expected.isEmpty, missed < 3 {
        missed += 1
      } else {
        missed = 0
        let before = latest.shapes
        let steady = found.map { face -> FaceShape in
          func nearest(_ others: [FaceShape]) -> FaceShape? {
            others.min {
              simd_distance($0.marks[4], face.marks[4]) < simd_distance($1.marks[4], face.marks[4])
            }
          }
          return face.steadied(from: nearest(expected), before: nearest(before))
        }
        let aspect = Float(CVPixelBufferGetWidth(picture)) / Float(CVPixelBufferGetHeight(picture))
        result = FaceFrame(steady, aspect: aspect, picture: gray)
      }
      lock.lock()
      if let result = result { newest = result }
      busy = false
      lock.unlock()
    }
  }

  /// Faces in an upright picture, largest first.
  static func search(_ picture: CVPixelBuffer) -> [FaceShape] {
    let request = VNDetectFaceLandmarksRequest()
    do {
      try VNImageRequestHandler(cvPixelBuffer: picture, orientation: .up).perform([request])
    } catch {
      NSLog("LUMORA face search failed: \(error)")
      return []
    }
    return (request.results ?? [])
      .sorted { $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height }
      .compactMap(shape)
  }

  private static func shape(_ face: VNFaceObservation) -> FaceShape? {
    let box = face.boundingBox
    // Vision counts from the bottom left of the face box.
    func points(_ region: VNFaceLandmarkRegion2D?) -> [SIMD2<Float>] {
      (region?.normalizedPoints ?? []).map {
        SIMD2(
          Float(box.minX + $0.x * box.width), Float(1 - (box.minY + $0.y * box.height))
        )
      }
    }
    guard let marks = face.landmarks else { return nil }
    func sides(_ a: [SIMD2<Float>], _ b: [SIMD2<Float>]) -> ([SIMD2<Float>], [SIMD2<Float>]) {
      FaceSpace.center(a).x < FaceSpace.center(b).x ? (a, b) : (b, a)
    }
    let eyes = sides(points(marks.leftEye), points(marks.rightEye))
    let brows = sides(points(marks.leftEyebrow), points(marks.rightEyebrow))
    let contour = points(marks.faceContour)
    let nose = points(marks.nose)
    let outer = points(marks.outerLips)
    let inner = points(marks.innerLips)
    guard eyes.0.count > 2, eyes.1.count > 2, brows.0.count > 2, brows.1.count > 2,
          contour.count > 4, outer.count > 2, inner.count > 2,
          let noseLeft = nose.min(by: { $0.x < $1.x }),
          let noseRight = nose.max(by: { $0.x < $1.x }),
          let first = contour.first, let end = contour.last else { return nil }
    let edges = first.x < end.x ? [first, end] : [end, first]
    return FaceShape(
      outerLips: outer, innerLips: inner, eyeLeft: eyes.0, eyeRight: eyes.1,
      browLeft: brows.0, browRight: brows.1,
      marks: edges + [noseLeft, noseRight, contour[contour.count / 2]]
    )
  }
}
