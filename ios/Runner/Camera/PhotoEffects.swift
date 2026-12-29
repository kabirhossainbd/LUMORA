import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Gives a captured photo the look the preview showed: skin smoothing, portrait blur, framing.
enum PhotoEffects {
  private static let context = CIContext()
  private static let previewAspect: Float = 9.0 / 16.0

  static func isNeeded(_ values: CameraEffects.Values) -> Bool {
    values.beauty.isOn || values.portraitBlur || values.frameAspect > 0.05
  }

  /// Returns a new upright JPEG that keeps the camera metadata, or nil if it cannot be made.
  static func apply(
    _ values: CameraEffects.Values, to photo: Data, renderer: MetalPreviewRenderer
  ) -> (data: Data, width: Int, height: Int)? {
    guard let image = CIImage(data: photo, options: [.applyOrientationProperty: true]),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let source = CGImageSourceCreateWithData(photo as CFData, nil) else { return nil }
    var picture = image

    if values.beauty.isOn || values.portraitBlur {
      let width = Int(image.extent.width)
      let height = Int(image.extent.height)
      guard let input = MetalPreviewRenderer.makePool(width: width, height: height)
        .flatMap(MetalPreviewRenderer.makeBuffer) else { return nil }
      context.render(image, to: input, bounds: image.extent, colorSpace: space)
      var look = values
      // The preview's color filter stays an editing step, and framing is a real crop below.
      look.lutIntensity = 0
      look.frameAspect = 0
      look.frame = nil
      let aspect = Float(width) / Float(height)
      let scale = SIMD2<Float>(max(1, aspect / previewAspect), max(1, previewAspect / aspect))
      guard let output = renderer.processPhoto(input, values: look, screenScale: scale) else {
        return nil
      }
      picture = CIImage(cvPixelBuffer: output, options: [.colorSpace: space])
    }

    if values.frameAspect > 0.05 {
      let extent = picture.extent
      let target = CGFloat(values.frameAspect)
      let size = extent.width / extent.height > target
        ? CGSize(width: extent.height * target, height: extent.height)
        : CGSize(width: extent.width, height: extent.width / target)
      picture = picture.cropped(to: CGRect(
        x: (extent.midX - size.width / 2).rounded(), y: (extent.midY - size.height / 2).rounded(),
        width: size.width.rounded(.down), height: size.height.rounded(.down)
      ))
    }

    guard let result = context.createCGImage(
      picture, from: picture.extent, format: .RGBA8, colorSpace: space
    ) else { return nil }
    var metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
    metadata[kCGImagePropertyOrientation as String] = 1
    metadata[kCGImagePropertyPixelWidth as String] = result.width
    metadata[kCGImagePropertyPixelHeight as String] = result.height
    if var tiff = metadata[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
      tiff[kCGImagePropertyTIFFOrientation as String] = 1
      metadata[kCGImagePropertyTIFFDictionary as String] = tiff
    }
    if var exif = metadata[kCGImagePropertyExifDictionary as String] as? [String: Any] {
      exif[kCGImagePropertyExifPixelXDimension as String] = result.width
      exif[kCGImagePropertyExifPixelYDimension as String] = result.height
      metadata[kCGImagePropertyExifDictionary as String] = exif
    }
    metadata[kCGImageDestinationLossyCompressionQuality as String] = 0.96
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
      data, UTType.jpeg.identifier as CFString, 1, nil
    ) else { return nil }
    CGImageDestinationAddImage(destination, result, metadata as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return (data as Data, result.width, result.height)
  }
}
