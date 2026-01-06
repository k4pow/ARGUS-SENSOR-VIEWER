import SwiftUI
import ARKit
import SceneKit
import CoreImage
import UIKit

struct LidarCameraHeatmapView: UIViewRepresentable {

  var minDepthMeters: Float
  var maxDepthMeters: Float
  var overlayOpacity: CGFloat
  var heatmapFPS: Double
  var gradientMode: HeatmapGradientMode
  var autoRangeToSceneMax: Bool

  @Binding var centerDepthMeters: Float?
  @Binding var lidarAvailable: Bool

  func makeUIView(context: Context) -> ARSCNView {
    let view = ARSCNView()
    view.scene = SCNScene()
    view.preferredFramesPerSecond = 60

    let iv = context.coordinator.overlayImageView
    iv.contentMode = .scaleAspectFill
    iv.backgroundColor = .clear
    iv.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(iv)

    NSLayoutConstraint.activate([
      iv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      iv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      iv.topAnchor.constraint(equalTo: view.topAnchor),
      iv.bottomAnchor.constraint(equalTo: view.bottomAnchor)
    ])

    context.coordinator.start(
      session: view.session,
      minDepth: minDepthMeters,
      maxDepth: maxDepthMeters,
      fps: heatmapFPS,
      centerDepth: $centerDepthMeters,
      lidarAvailable: $lidarAvailable
    )

    context.coordinator.minDepth = minDepthMeters
    context.coordinator.maxDepth = maxDepthMeters
    context.coordinator.overlayAlpha = overlayOpacity
    context.coordinator.gradientMode = gradientMode
    context.coordinator.autoRange = autoRangeToSceneMax

    return view
  }

  func updateUIView(_ uiView: ARSCNView, context: Context) {
    context.coordinator.minDepth = minDepthMeters
    context.coordinator.maxDepth = maxDepthMeters
    context.coordinator.overlayAlpha = overlayOpacity
    context.coordinator.gradientMode = gradientMode
    context.coordinator.autoRange = autoRangeToSceneMax
    context.coordinator.interval = 1.0 / max(1.0, heatmapFPS)
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  final class Coordinator: NSObject, ARSessionDelegate {

    let overlayImageView = UIImageView()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    var minDepth: Float = 0
    var maxDepth: Float = 6
    var overlayAlpha: CGFloat = 1
    var gradientMode: HeatmapGradientMode = .blueGreenRed
    var autoRange: Bool = true
    var interval: Double = 1.0 / 15.0

    private var lastTime: Double = 0
    private var smoothedSceneMax: Float = 6
    private var centerDepthBinding: Binding<Float?>?

    func start(session: ARSession,
               minDepth: Float,
               maxDepth: Float,
               fps: Double,
               centerDepth: Binding<Float?>,
               lidarAvailable: Binding<Bool>) {

      self.minDepth = minDepth
      self.maxDepth = maxDepth
      self.smoothedSceneMax = maxDepth
      self.interval = 1.0 / max(1, fps)
      self.centerDepthBinding = centerDepth

      let config = ARWorldTrackingConfiguration()

      let supportsSmoothed = ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth)
      let supportsRaw = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
      lidarAvailable.wrappedValue = supportsSmoothed || supportsRaw

      if supportsSmoothed {
        config.frameSemantics.insert(.smoothedSceneDepth)
      } else if supportsRaw {
        config.frameSemantics.insert(.sceneDepth)
      }

      session.delegate = self
      session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
      guard frame.timestamp - lastTime >= interval else { return }
      lastTime = frame.timestamp

      guard let depthPB = frame.smoothedSceneDepth?.depthMap
         ?? frame.sceneDepth?.depthMap else { return }

      if let center = depthAtCenter(depthPB) {
        DispatchQueue.main.async { self.centerDepthBinding?.wrappedValue = center }
      }

      if autoRange, let p95 = percentileDepth(depthPB, percentile: 0.95, step: 8) {
        smoothedSceneMax = smoothedSceneMax * 0.80 + p95 * 0.20
      }

      let img = renderHeatmap(
        depthPB,
        effectiveMaxDepth: autoRange ? smoothedSceneMax : maxDepth
      )

      DispatchQueue.main.async { self.overlayImageView.image = img }
    }

    private func depthAtCenter(_ depth: CVPixelBuffer) -> Float? {
      CVPixelBufferLockBaseAddress(depth, .readOnly)
      defer { CVPixelBufferUnlockBaseAddress(depth, .readOnly) }

      let w = CVPixelBufferGetWidth(depth)
      let h = CVPixelBufferGetHeight(depth)
      guard let base = CVPixelBufferGetBaseAddress(depth) else { return nil }
      let f = base.assumingMemoryBound(to: Float.self)
      let v = f[(h / 2) * w + (w / 2)]
      return v.isFinite && v > 0 ? v : nil
    }

    private func percentileDepth(_ depth: CVPixelBuffer,
                                 percentile: Float,
                                 step: Int) -> Float? {
      CVPixelBufferLockBaseAddress(depth, .readOnly)
      defer { CVPixelBufferUnlockBaseAddress(depth, .readOnly) }

      let w = CVPixelBufferGetWidth(depth)
      let h = CVPixelBufferGetHeight(depth)
      guard let base = CVPixelBufferGetBaseAddress(depth) else { return nil }
      let f = base.assumingMemoryBound(to: Float.self)

      var samples: [Float] = []
      samples.reserveCapacity((w / step) * (h / step))

      for y in Swift.stride(from: 0, to: h, by: step) {
        for x in Swift.stride(from: 0, to: w, by: step) {
          let v = f[y * w + x]
          if v.isFinite, v > 0.05 { samples.append(v) }
        }
      }

      guard samples.count > 50 else { return nil }
      samples.sort()
      let p = max(0, min(1, percentile))
      return samples[Int(Float(samples.count - 1) * p)]
    }

    private func gradientCIImage() -> CIImage {
      let colors: [UIColor] =
        (gradientMode == .blueGreenRed)
        ? [.blue, .green, .red]
        : [.red, .blue, .green]

      UIGraphicsBeginImageContextWithOptions(CGSize(width: 256, height: 1), false, 1)
      let ctx = UIGraphicsGetCurrentContext()!

      let grad = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors.map(\.cgColor) as CFArray,
        locations: [0, 0.5, 1]
      )!

      ctx.drawLinearGradient(grad,
                             start: CGPoint(x: 0, y: 0),
                             end: CGPoint(x: 256, y: 0),
                             options: [])

      let img = UIGraphicsGetImageFromCurrentImageContext()!
      UIGraphicsEndImageContext()
      return CIImage(image: img)!
    }

    // ✅ Explicit rotation fix: rotate depth image -90° (counter-clockwise)
    private func rotate90CCW(_ ci: CIImage) -> CIImage {
      // For an image with extent (0,0,w,h):
      // rotate -90 around origin then translate up by w to keep coordinates positive.
      let w = ci.extent.width
      let t = CGAffineTransform(translationX: 0, y: w).rotated(by: -.pi / 2)
      return ci.transformed(by: t)
    }

    private func renderHeatmap(_ depth: CVPixelBuffer,
                               effectiveMaxDepth: Float) -> UIImage? {

      var ci = CIImage(cvPixelBuffer: depth)

      // ✅ Fix the 90° rotation
      ci = rotate90CCW(ci)

      // Normalize to [0,1]
      let maxD = max(effectiveMaxDepth, minDepth + 0.001)
      let scale = 1.0 / Double(maxD - minDepth)
      let bias  = -Double(minDepth) * scale

      ci = ci.applyingFilter("CIColorMatrix", parameters: [
        "inputRVector": CIVector(x: scale, y: 0, z: 0, w: 0),
        "inputGVector": CIVector(x: scale, y: 0, z: 0, w: 0),
        "inputBVector": CIVector(x: scale, y: 0, z: 0, w: 0),
        "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
      ])

      ci = ci.applyingFilter("CIColorClamp", parameters: [
        "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
        "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
      ])

      // Colormap
      ci = ci.applyingFilter("CIColorMap", parameters: [
        "inputGradientImage": gradientCIImage()
      ])

      // Opacity inside CI
      let a = max(0.0, min(1.0, Double(overlayAlpha)))
      ci = ci.applyingFilter("CIColorMatrix", parameters: [
        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)
      ])

      guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return nil }
      return UIImage(cgImage: cg)
    }
  }
}
