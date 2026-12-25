import Foundation

/// Runs the packaged face networks on this device. Used by one queue at a time.
final class FaceModels {
  private struct Missing: Error {}
  private var sessions: [String: (compatible: Bool, model: FaceRuntime)] = [:]

  /// The compatible path avoids the optimised XNNPACK kernels.
  func load(_ name: String, compatible: Bool) throws {
    if let current = sessions[name], current.compatible == compatible { return }
    guard let path = FlutterAssets.path("assets/models/\(name).onnx") else { throw Missing() }
    let threads = Int32(min(4, max(1, ProcessInfo.processInfo.activeProcessorCount)))
    let model: FaceRuntime
    do {
      model = try FaceRuntime(path: path, optimised: !compatible, threads: threads)
    } catch {
      if compatible { throw error }
      model = try FaceRuntime(path: path, optimised: false, threads: threads)
    }
    sessions[name] = (compatible, model)
  }

  /// `images` holds RGB bytes for a batch shaped N, height, width, 3. The replies are 32-bit floats.
  func run(_ name: String, images: Data, shape: [NSNumber]) throws -> [String: Data] {
    guard let current = sessions[name] else { throw Missing() }
    return try current.model.run(images, shape: shape)
  }
}
