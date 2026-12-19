import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var mediaHandler: NullPeerMedia?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NullPeerMedia") else { return }
    let media = NullPeerMedia()
    mediaHandler = media
    FlutterMethodChannel(name: "nullpeer/media", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in media.handle(call, result: result) }
  }
}

final class NullPeerMedia {
  private var sessions: [String: AVAssetExportSession] = [:]

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "probe":
      let path = arguments["path"] as? String ?? ""
      let side = arguments["side"] as? Int ?? 320
      let limit = arguments["limit"] as? Int ?? 24000
      DispatchQueue.global(qos: .userInitiated).async {
        let info = path.isEmpty ? nil : NullPeerMedia.probe(path: path, side: side, limit: limit)
        DispatchQueue.main.async { result(info) }
      }
    case "encodeJpeg":
      guard let pixels = arguments["rgba"] as? FlutterStandardTypedData,
        let width = arguments["width"] as? Int,
        let height = arguments["height"] as? Int,
        width > 0, height > 0, pixels.data.count >= width * height * 4
      else {
        result(nil)
        return
      }
      let quality = Double(min(max(arguments["quality"] as? Int ?? 80, 1), 100)) / 100
      DispatchQueue.global(qos: .userInitiated).async {
        let encoded = NullPeerMedia.encode(rgba: pixels.data, width: width, height: height, quality: quality)
        DispatchQueue.main.async { result(encoded.map { FlutterStandardTypedData(bytes: $0) }) }
      }
    case "compress":
      compress(arguments, result: result)
    case "compressProgress":
      let session = sessions[arguments["id"] as? String ?? ""]
      result(session.map { Double($0.progress) })
    case "compressCancel":
      sessions[arguments["id"] as? String ?? ""]?.cancelExport()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func compress(_ arguments: [String: Any], result: @escaping FlutterResult) {
    let id = arguments["id"] as? String ?? ""
    let input = arguments["input"] as? String ?? ""
    let output = arguments["output"] as? String ?? ""
    guard !id.isEmpty, !input.isEmpty, !output.isEmpty, sessions[id] == nil else {
      result(false)
      return
    }
    let asset = AVURLAsset(url: URL(fileURLWithPath: input))
    guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
      result(false)
      return
    }
    let target = URL(fileURLWithPath: output)
    try? FileManager.default.removeItem(at: target)
    session.outputURL = target
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    session.metadata = []
    sessions[id] = session
    session.exportAsynchronously { [weak self] in
      DispatchQueue.main.async {
        self?.sessions[id] = nil
        let done = session.status == .completed
        if !done { try? FileManager.default.removeItem(at: target) }
        result(done)
      }
    }
  }

  private static func probe(path: String, side: Int, limit: Int) -> [String: Any]? {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let seconds = CMTimeGetSeconds(asset.duration)
    guard let track = asset.tracks(withMediaType: .video).first else { return nil }
    let size = track.naturalSize.applying(track.preferredTransform)
    var info: [String: Any] = [
      "durationMs": seconds.isFinite ? Int(seconds * 1000) : 0,
      "width": Int(abs(size.width)),
      "height": Int(abs(size.height)),
    ]
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: side, height: side)
    let at = CMTime(seconds: min(seconds.isFinite ? seconds / 10 : 0, 1), preferredTimescale: 600)
    if let image = try? generator.copyCGImage(at: at, actualTime: nil) {
      for quality in [0.75, 0.6, 0.45, 0.3] {
        if let jpeg = jpeg(image, quality: quality), jpeg.count <= limit {
          info["jpeg"] = FlutterStandardTypedData(bytes: jpeg)
          break
        }
      }
    }
    return info
  }

  private static func encode(rgba: Data, width: Int, height: Int, quality: Double) -> Data? {
    guard let provider = CGDataProvider(data: rgba as CFData),
      let image = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
      )
    else { return nil }
    return jpeg(image, quality: quality)
  }

  private static func jpeg(_ image: CGImage, quality: Double) -> Data? {
    UIImage(cgImage: image).jpegData(compressionQuality: quality)
  }
}
