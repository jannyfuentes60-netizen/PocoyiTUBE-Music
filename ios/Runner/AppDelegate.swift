import AVFoundation
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var remoteChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Audio en segundo plano / pantalla bloqueada (UIBackgroundModes
    // audio en Info.plist): categoría playback, como toda app de música.
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    try? AVAudioSession.sharedInstance().setActive(true)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Liquid Glass nativo de Apple para las barras/botones clave.
    engineBridge.applicationRegistrar.register(
      NativeGlassFactory(messenger: engineBridge.applicationRegistrar.messenger()),
      withId: "djfaraon.pocoyitube.music/native-glass")
    // Controles remotos (pantalla bloqueada, AirPods) <-> motor Dart.
    let channel = FlutterMethodChannel(
      name: "djfaraon.pocoyitube.music/ios-remote",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    remoteChannel = channel
    channel.setMethodCallHandler { call, result in
      if call.method == "nowPlaying", let args = call.arguments as? [String: Any] {
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = args["title"] as? String ?? ""
        info[MPMediaItemPropertyArtist] = args["artist"] as? String ?? ""
        info[MPMediaItemPropertyPlaybackDuration] =
          Double(args["durationMs"] as? Int ?? 0) / 1000.0
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] =
          Double(args["positionMs"] as? Int ?? 0) / 1000.0
        info[MPNowPlayingInfoPropertyPlaybackRate] =
          (args["isPlaying"] as? Bool ?? false) ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
      }
      result(nil)
    }
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.addTarget { [weak self] _ in
      self?.remoteChannel?.invokeMethod("togglePlay", arguments: nil)
      return .success
    }
    center.pauseCommand.addTarget { [weak self] _ in
      self?.remoteChannel?.invokeMethod("togglePlay", arguments: nil)
      return .success
    }
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.remoteChannel?.invokeMethod("togglePlay", arguments: nil)
      return .success
    }
    center.nextTrackCommand.addTarget { [weak self] _ in
      self?.remoteChannel?.invokeMethod("next", arguments: nil)
      return .success
    }
    center.previousTrackCommand.addTarget { [weak self] _ in
      self?.remoteChannel?.invokeMethod("previous", arguments: nil)
      return .success
    }
    center.changePlaybackPositionCommand.addTarget { [weak self] event in
      if let event = event as? MPChangePlaybackPositionCommandEvent {
        self?.remoteChannel?.invokeMethod(
          "seekTo", arguments: Int(event.positionTime * 1000))
      }
      return .success
    }
  }
}

/// Vista de Liquid Glass nativo: `UIGlassEffect` en iOS 26+ (el
/// material real de Apple), material del sistema en iOS anterior.
class NativeGlassFactory: NSObject, FlutterPlatformViewFactory {
  init(messenger: FlutterBinaryMessenger) {
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let params = args as? [String: Any] ?? [:]
    let radius = params["radius"] as? Double ?? 32
    return NativeGlassView(frame: frame, radius: radius)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class NativeGlassView: NSObject, FlutterPlatformView {
  private let container: UIView
  private let effectView: UIVisualEffectView
  private let radius: CGFloat

  init(frame: CGRect, radius: Double) {
    self.radius = CGFloat(radius)
    container = UIView(frame: frame)
    container.backgroundColor = .clear
    container.isUserInteractionEnabled = false
    if #available(iOS 26.0, *) {
      let glass = UIGlassEffect()
      glass.isInteractive = true
      effectView = UIVisualEffectView(effect: glass)
    } else {
      effectView = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemUltraThinMaterial))
    }
    effectView.isUserInteractionEnabled = false
    effectView.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(effectView)
    NSLayoutConstraint.activate([
      effectView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      effectView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      effectView.topAnchor.constraint(equalTo: container.topAnchor),
      effectView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    super.init()
    applyCorner()
  }

  private func applyCorner() {
    if #available(iOS 26.0, *) {
      effectView.cornerConfiguration = .corners(radius: .fixed(radius))
    } else {
      effectView.layer.cornerRadius = radius
      effectView.clipsToBounds = true
    }
  }

  func view() -> UIView {
    return container
  }
}
