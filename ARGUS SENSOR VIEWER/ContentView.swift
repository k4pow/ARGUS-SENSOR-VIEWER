import SwiftUI

struct ContentView: View {
  @StateObject private var sensors = SensorHub()

  @State private var centerDepth: Float? = nil
  @State private var lidarAvailable: Bool = false

  private let minDepth: Float = 0.0
  @State private var maxDepth: Float = 6.0

  private let overlayOpacity: CGFloat = 0.95
  @State private var gradientMode: HeatmapGradientMode = .blueGreenRed

  var body: some View {
    ZStack {

      LidarCameraHeatmapView(
        minDepthMeters: minDepth,
        maxDepthMeters: maxDepth,
        overlayOpacity: overlayOpacity,
        heatmapFPS: 15,
        gradientMode: gradientMode,
        autoRangeToSceneMax: true,
        centerDepthMeters: $centerDepth,
        lidarAvailable: $lidarAvailable
      )
      .ignoresSafeArea()

      // Gradient toggle
      VStack {
        HStack {
          Button {
            gradientMode =
              (gradientMode == .blueGreenRed)
              ? .redBlueGreen
              : .blueGreenRed
          } label: {
            Text(gradientMode.label)
              .font(.caption)
              .padding(.vertical, 8)
              .padding(.horizontal, 12)
              .background(.black.opacity(0.35))
              .foregroundColor(.white)
              .clipShape(Capsule())
          }
          Spacer()
        }
        .padding(.top, 16)
        .padding(.leading, 16)

        Spacer()
      }

      // HUD
      VStack(alignment: .leading, spacing: 4) {
        Text("Argus LiDAR").font(.headline)
        Divider().opacity(0.4)

        Text("Lat: \(sensors.latitude.map { String(format: "%.7f", $0) } ?? "—")")
          .font(.caption).monospacedDigit()

        Text("Lon: \(sensors.longitude.map { String(format: "%.7f", $0) } ?? "—")")
          .font(.caption).monospacedDigit()

        Text("Heading: \(sensors.headingDeg.map { String(format: "%.1f°", $0) } ?? "—")")
          .font(.caption).monospacedDigit()

        Text("Depth: \(centerDepth.map { String(format: "%.3f m", $0) } ?? "—")")
          .font(.caption).monospacedDigit()
      }
      .foregroundColor(.white)
      .shadow(radius: 2)
      .rotationEffect(.degrees(-90))
      .position(x: 80, y: 550)
    }
  }
}
