import AVFoundation
import CryptoKit
import Flutter
import MediaPlayer
import Security
import UIKit
import WebKit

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
    // Login DENTRO de la app (YouTube y Discord), como Android:
    // WKWebView propio, sesión capturada en nativo y guardada en
    // Keychain. Nada de Safari/Chrome externo ni autorizar un bot.
    engineBridge.applicationRegistrar.register(
      LoginWebViewFactory(kind: .youtube),
      withId: "djfaraon.pocoyitube.music/youtube-login")
    engineBridge.applicationRegistrar.register(
      LoginWebViewFactory(kind: .discord),
      withId: "djfaraon.pocoyitube.music/discord-login")
    IOSSessionStore.shared.register(
      messenger: engineBridge.applicationRegistrar.messenger())
    // DJ Pocoyin IA en iPhone: voz nativa AVSpeechSynthesizer en
    // español por el mismo canal host que Android (speakDj /
    // stopDjVoice). El ducking lo hace Dart bajando el volumen
    // del motor antes de hablar y restaurándolo al terminar.
    DjVoice.shared.register(
      messenger: engineBridge.applicationRegistrar.messenger())
    // Controles remotos (pantalla bloqueada, AirPods) <-> motor Dart.
    let channel = FlutterMethodChannel(
      name: "djfaraon.pocoyitube.music/ios-remote",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    remoteChannel = channel
    channel.setMethodCallHandler { call, result in
      // Audio espacial AirPods (1.0.13+125): sin efecto propio.
      // Se declara contenido multicanal y ruta long-form para
      // que iOS aplique el audio espacial de AirPods compatibles
      // cuando el usuario lo tiene activado; apagado se retira.
      if call.method == "setAirPodsSpatial" {
        let enabled = call.arguments as? Bool ?? false
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
          .playback, mode: .default, policy: .longFormAudio)
        if #available(iOS 15.0, *) {
          try? session.setSupportsMultichannelContent(enabled)
        }
        try? session.setActive(true)
        result(nil)
        return
      }
      if call.method == "getAirPodsSpatialStatus" {
        if #available(iOS 15.0, *) {
          let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
          result(outputs.contains { $0.isSpatialAudioEnabled })
        } else {
          result(false)
        }
        return
      }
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


// MARK: - Sesiones iOS (YouTube + Discord) en Keychain

/// Llaves del Keychain: la cookie de YouTube y el token de Discord
/// viven cifrados por iOS (Keychain), nunca en UserDefaults ni en
/// registros. A Dart solo cruzan los headers ya armados para pedir
/// a YouTube (el motor InnerTube es Dart en iPhone) y el token de
/// Discord que el gateway necesita; nada se persiste en Dart.
enum KeychainStore {
  private static let service = "djfaraon.pocoyitube.music.sessions"

  static func save(_ value: String, account: String) {
    let data = Data(value.utf8)
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
    var add = query
    add[kSecValueData as String] = data
    add[kSecAttrAccessible as String] =
      kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(add as CFDictionary, nil)
  }

  static func load(account: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
      let data = item as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func delete(account: String) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
  }
}

final class IOSSessionStore {
  static let shared = IOSSessionStore()
  private var channel: FlutterMethodChannel?
  private let origin = "https://music.youtube.com"
  private let defaults = UserDefaults.standard

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "djfaraon.pocoyitube.music/ios-session",
      binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "youtubeAccount":
        Task { result(await self.youtubeAccount(refresh: true)) }
      case "youtubeCapture":
        Task { result(await self.captureYouTube()) }
      case "youtubeSaveCookie":
        let cookie = (call.arguments as? [String: Any])?["cookie"] as? String ?? ""
        Task { result(await self.savePastedCookie(cookie)) }
      case "youtubeDisconnect":
        Task { result(await self.disconnectYouTube()) }
      case "youtubeAuthHeaders":
        result(self.youtubeAuthHeaders())
      case "discordCapture":
        LoginWebView.captureDiscord { result($0) }
      case "discordSave":
        let token = (call.arguments as? [String: Any])?["token"] as? String ?? ""
        if !token.isEmpty { KeychainStore.save(token, account: "discord-token") }
        result(nil)
      case "discordLoad":
        result(KeychainStore.load(account: "discord-token"))
      case "discordClear":
        Task { await self.clearDiscord(); result(nil) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // ---- YouTube ----

  private func cachedAccount() -> [String: Any] {
    let connected = KeychainStore.load(account: "youtube-cookie") != nil
    return [
      "connected": connected,
      "name": connected ? (defaults.string(forKey: "yt_name") ?? NSNull()) : NSNull(),
      "photoUrl": connected ? (defaults.string(forKey: "yt_photo") ?? NSNull()) : NSNull(),
      "handle": connected ? (defaults.string(forKey: "yt_handle") ?? NSNull()) : NSNull(),
      "error": NSNull(),
    ]
  }

  func youtubeAccount(refresh: Bool) async -> [String: Any] {
    guard let header = KeychainStore.load(account: "youtube-cookie") else {
      return cachedAccount()
    }
    if !refresh { return cachedAccount() }
    switch await validate(header: header) {
    case .account(let account):
      storeMetadata(account)
      return accountMap(account)
    case .rejected:
      // Sesión muerta: se borra para no envenenar lo anónimo.
      _ = await disconnectYouTube()
      var map = cachedAccount()
      map["error"] = "expired"
      return map
    case .waiting, .failed:
      // Sin red o respuesta rara: se sirve lo cacheado, no se borra.
      return cachedAccount()
    }
  }

  func captureYouTube() async -> [String: Any] {
    let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
    func applicable(_ host: String) -> [String: String] {
      var out: [String: String] = [:]
      for cookie in cookies {
        let domain = cookie.domain.hasPrefix(".")
          ? String(cookie.domain.dropFirst()) : cookie.domain
        if host == domain || host.hasSuffix("." + domain) {
          if out[cookie.name] == nil { out[cookie.name] = cookie.value }
        }
      }
      return out
    }
    let music = applicable("music.youtube.com")
    let www = applicable("www.youtube.com")
    var merged: [String: String] = [:]
    for source in [music, www, applicable("accounts.google.com"),
                   applicable("www.google.com")] {
      for (name, value) in source where merged[name] == nil {
        merged[name] = value
      }
    }
    var lastError: [String: Any] = [
      "connected": false, "name": NSNull(), "photoUrl": NSNull(),
      "handle": NSNull(), "error": "waiting",
    ]
    var seen = Set<String>()
    for candidate in [music, www, merged] {
      guard hasAuth(candidate) else { continue }
      let header = candidate.map { "\($0.key)=\($0.value)" }
        .sorted().joined(separator: "; ")
      guard seen.insert(header).inserted else { continue }
      switch await validate(header: header) {
      case .account(let account):
        KeychainStore.save(header, account: "youtube-cookie")
        storeMetadata(account)
        return accountMap(account)
      case .rejected:
        lastError["error"] = "expired"
      case .failed(let message):
        lastError["error"] = message
      case .waiting:
        lastError["error"] = "waiting"
      }
    }
    return lastError
  }

  func savePastedCookie(_ raw: String) async -> [String: Any] {
    var cookies: [String: String] = [:]
    for part in raw.split(whereSeparator: { $0 == ";" || $0 == "\n" }) {
      var pair = part.trimmingCharacters(in: .whitespaces)
      if pair.hasPrefix("Cookie:") { pair = String(pair.dropFirst(7)) }
      pair = pair.trimmingCharacters(in: .whitespaces)
      guard let eq = pair.firstIndex(of: "=") else { continue }
      let name = String(pair[..<eq]).trimmingCharacters(in: .whitespaces)
      let value = String(pair[pair.index(after: eq)...])
        .trimmingCharacters(in: .whitespaces)
      if !name.isEmpty && !value.isEmpty { cookies[name] = value }
    }
    guard hasAuth(cookies) else {
      return ["connected": false, "name": NSNull(), "photoUrl": NSNull(),
              "handle": NSNull(), "error": "waiting"]
    }
    let header = cookies.map { "\($0.key)=\($0.value)" }
      .sorted().joined(separator: "; ")
    switch await validate(header: header) {
    case .account(let account):
      KeychainStore.save(header, account: "youtube-cookie")
      storeMetadata(account)
      return accountMap(account)
    case .rejected:
      return ["connected": false, "name": NSNull(), "photoUrl": NSNull(),
              "handle": NSNull(), "error": "expired"]
    case .failed(let message):
      return ["connected": false, "name": NSNull(), "photoUrl": NSNull(),
              "handle": NSNull(), "error": message]
    case .waiting:
      return ["connected": false, "name": NSNull(), "photoUrl": NSNull(),
              "handle": NSNull(), "error": "waiting"]
    }
  }

  func disconnectYouTube() async -> [String: Any] {
    KeychainStore.delete(account: "youtube-cookie")
    for key in ["yt_name", "yt_photo", "yt_handle"] {
      defaults.removeObject(forKey: key)
    }
    let store = WKWebsiteDataStore.default().httpCookieStore
    for cookie in await store.allCookies() {
      let domain = cookie.domain.lowercased()
      if domain.contains("youtube.com") || domain.contains("google.com") {
        await store.deleteCookie(cookie)
      }
    }
    return cachedAccount()
  }

  /// Headers InnerTube con la sesión (Cookie + SAPISIDHASH por
  /// variante, como Android/yt-dlp). Nil sin sesión: todo anónimo.
  func youtubeAuthHeaders() -> [String: String]? {
    guard let header = KeychainStore.load(account: "youtube-cookie") else {
      return nil
    }
    return authHeaders(cookieHeader: header)
  }

  private func authHeaders(cookieHeader: String) -> [String: String]? {
    let timestamp = Int(Date().timeIntervalSince1970)
    let schemes = [
      ("SAPISID", "SAPISIDHASH"),
      ("__Secure-1PAPISID", "SAPISID1PHASH"),
      ("__Secure-3PAPISID", "SAPISID3PHASH"),
    ]
    var authorization: [String] = []
    for (cookie, scheme) in schemes {
      guard let value = cookieValue(cookieHeader, name: cookie) else { continue }
      let digest = Insecure.SHA1.hash(
        data: Data("\(timestamp) \(value) \(origin)".utf8))
      let hex = digest.map { String(format: "%02x", $0) }.joined()
      authorization.append("\(scheme) \(timestamp)_\(hex)")
    }
    if authorization.isEmpty { return nil }
    return [
      "Cookie": cookieHeader,
      "Authorization": authorization.joined(separator: " "),
      "X-Origin": origin,
      "X-Goog-AuthUser": "0",
    ]
  }

  private func cookieValue(_ header: String, name: String) -> String? {
    for part in header.split(separator: ";") {
      let pair = part.trimmingCharacters(in: .whitespaces)
      guard let eq = pair.firstIndex(of: "=") else { continue }
      if String(pair[..<eq]).trimmingCharacters(in: .whitespaces) == name {
        let value = String(pair[pair.index(after: eq)...])
          .trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
      }
    }
    return nil
  }

  private func hasAuth(_ cookies: [String: String]) -> Bool {
    cookies.keys.contains {
      $0 == "SAPISID" || $0 == "__Secure-3PAPISID" || $0 == "__Secure-1PAPISID"
    }
  }

  private struct Account {
    var name: String?
    var photoUrl: String?
    var handle: String?
  }

  private enum Validation {
    case account(Account)
    case waiting
    case rejected
    case failed(String)
  }

  private func accountMap(_ account: Account) -> [String: Any] {
    ["connected": true, "name": account.name ?? NSNull(),
     "photoUrl": account.photoUrl ?? NSNull(),
     "handle": account.handle ?? NSNull(), "error": NSNull()]
  }

  private func storeMetadata(_ account: Account) {
    defaults.set(account.name, forKey: "yt_name")
    defaults.set(account.photoUrl, forKey: "yt_photo")
    defaults.set(account.handle, forKey: "yt_handle")
  }

  /// Valida contra account_menu ANTES de guardar (lección Android:
  /// una sesión muerta guardada envenena cada petición).
  private func validate(header: String) async -> Validation {
    guard let auth = authHeaders(cookieHeader: header) else { return .waiting }
    var request = URLRequest(
      url: URL(string:
        "https://music.youtube.com/youtubei/v1/account/account_menu?prettyPrint=false")!)
    request.httpMethod = "POST"
    request.timeoutInterval = 15
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
        + "(KHTML, like Gecko) Chrome/120.0 Safari/537.36",
      forHTTPHeaderField: "User-Agent")
    request.setValue(origin, forHTTPHeaderField: "Origin")
    request.setValue(origin + "/", forHTTPHeaderField: "Referer")
    for (key, value) in auth { request.setValue(value, forHTTPHeaderField: key) }
    let body: [String: Any] = ["context": ["client": [
      "clientName": "WEB_REMIX", "clientVersion": "1.20240122.01.00",
      "hl": "es", "gl": "MX",
    ]]]
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    do {
      let (data, response) = try await URLSession(configuration: config)
        .data(for: request)
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      if code == 400 || code == 401 || code == 403 { return .rejected }
      guard code == 200,
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      else { return .failed("HTTP \(code)") }
      guard let account = parseAccount(root) else { return .waiting }
      return .account(account)
    } catch {
      return .failed(error.localizedDescription)
    }
  }

  private func parseAccount(_ root: [String: Any]) -> Account? {
    guard let header = findObject(root, key: "activeAccountHeaderRenderer")
    else { return nil }
    var name = runsText(header["accountName"] as? [String: Any])
    if name.isEmpty { name = runsText(header["accountByline"] as? [String: Any]) }
    let handle = runsText(header["channelHandle"] as? [String: Any])
    var photo: String?
    var bestWidth = -1
    if let thumbs = (header["accountPhoto"] as? [String: Any])?["thumbnails"]
      as? [[String: Any]] {
      for thumb in thumbs {
        let width = thumb["width"] as? Int ?? 0
        guard let url = thumb["url"] as? String, !url.isEmpty else { continue }
        if width >= bestWidth { bestWidth = width; photo = url }
      }
    }
    if name.isEmpty && photo == nil { return nil }
    return Account(
      name: name.isEmpty ? nil : name,
      photoUrl: photo,
      handle: handle.isEmpty ? nil : handle)
  }

  private func findObject(_ node: Any, key: String) -> [String: Any]? {
    if let dict = node as? [String: Any] {
      if let found = dict[key] as? [String: Any] { return found }
      for value in dict.values {
        if let found = findObject(value, key: key) { return found }
      }
    } else if let list = node as? [Any] {
      for value in list {
        if let found = findObject(value, key: key) { return found }
      }
    }
    return nil
  }

  private func runsText(_ obj: [String: Any]?) -> String {
    guard let obj else { return "" }
    if let simple = obj["simpleText"] as? String, !simple.isEmpty {
      return simple
    }
    let runs = obj["runs"] as? [[String: Any]] ?? []
    return runs.compactMap { $0["text"] as? String }.joined()
      .trimmingCharacters(in: .whitespaces)
  }

  // ---- Discord ----

  func clearDiscord() async {
    KeychainStore.delete(account: "discord-token")
    let store = WKWebsiteDataStore.default()
    let records = await store.dataRecords(
      ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
    let discord = records.filter { $0.displayName.contains("discord") }
    await store.removeData(
      ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: discord)
  }
}

// MARK: - WKWebView de login dentro de la app

enum LoginKind { case youtube, discord }

class LoginWebViewFactory: NSObject, FlutterPlatformViewFactory {
  private let kind: LoginKind
  init(kind: LoginKind) { self.kind = kind }
  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    LoginWebView(frame: frame, kind: kind)
  }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

// 1.0.9+108: el login de Discord salía en BLANCO mudo en el
// iPhone real (captura 2026-12-18): sin delegate de errores, sin
// WKUIDelegate (ventanas/JS de Discord y su captcha quedaban sin
// respuesta) y con UA de Safari móvil, que Discord trata como
// "abre la app". Ahora: contenedor con constraints (el frame de
// Flutter puede nacer en cero), UA Safari de escritorio como el
// login web normal, JS explícito, WKUIDelegate completo, y
// overlay nativo de cargando / error real / Reintentar. Nunca
// blanco mudo, ni en Discord ni en YouTube (mismo patrón).
class LoginWebView: NSObject, FlutterPlatformView, WKNavigationDelegate,
  WKUIDelegate
{
  private static weak var currentDiscord: LoginWebView?
  private let container = UIView()
  private let webView: WKWebView
  private let kind: LoginKind
  private var pollTimer: Timer?
  private var savedDiscord = false
  private var finishedOnce = false
  private var blankCheck: DispatchWorkItem?
  private var loadTimeout: DispatchWorkItem?
  private let overlay = UIView()
  private let spinner = UIActivityIndicatorView(style: .large)
  private let overlayLabel = UILabel()
  private let retryButton = UIButton(type: .system)
  private var initialURL: URL {
    kind == .discord
      ? URL(string: "https://discord.com/login")!
      : URL(string:
          "https://accounts.google.com/ServiceLogin?ltmpl=music"
          + "&service=youtube&passive=true"
          + "&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin"
          + "%3Faction_handle_signin%3Dtrue%26next%3Dhttps%253A"
          + "%252F%252Fmusic.youtube.com%252F")!
  }

  init(frame: CGRect, kind: LoginKind) {
    self.kind = kind
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    config.preferences.javaScriptCanOpenWindowsAutomatically = true
    config.defaultWebpagePreferences.allowsContentJavaScript = true
    config.mediaTypesRequiringUserActionForPlayback = []
    if kind == .discord {
      // Gancho antes de que el cliente web haga su primera llamada:
      // observa Authorization y la respuesta de /auth/login|mfa,
      // igual que Android. La contraseña nunca pasa por la app.
      let script = WKUserScript(
        source: Self.discordHookJS,
        injectionTime: .atDocumentStart,
        forMainFrameOnly: true)
      config.userContentController.addUserScript(script)
    }
    webView = WKWebView(frame: .zero, configuration: config)
    super.init()
    container.frame = frame
    container.backgroundColor = .black
    webView.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(webView)
    NSLayoutConstraint.activate([
      webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      webView.topAnchor.constraint(equalTo: container.topAnchor),
      webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.allowsBackForwardNavigationGestures = true
    webView.scrollView.contentInsetAdjustmentBehavior = .never
    buildOverlay()
    if kind == .youtube {
      // UA Firefox de escritorio, la ruta InnerTune/Metrolist que
      // en Android evita el bloqueo de "navegador no seguro".
      webView.customUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) "
        + "Gecko/20100101 Firefox/140.0"
    } else {
      // UA Safari de ESCRITORIO: con UA móvil Discord sirve la
      // página de "abre la app" y el WKWebView quedaba en blanco;
      // el login web normal es el de escritorio (como Android,
      // que usa UA Chrome sin marca de WebView).
      webView.customUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/17.4 Safari/605.1.15"
      Self.currentDiscord = self
      pollTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) {
        [weak self] _ in self?.pollDiscord()
      }
    }
    loadInitial()
  }

  private func buildOverlay() {
    overlay.backgroundColor = UIColor.black.withAlphaComponent(0.92)
    overlay.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(overlay)
    NSLayoutConstraint.activate([
      overlay.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      overlay.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      overlay.topAnchor.constraint(equalTo: container.topAnchor),
      overlay.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    spinner.color = .white
    spinner.translatesAutoresizingMaskIntoConstraints = false
    overlayLabel.textColor = .white
    overlayLabel.numberOfLines = 0
    overlayLabel.textAlignment = .center
    overlayLabel.font = .preferredFont(forTextStyle: .body)
    overlayLabel.translatesAutoresizingMaskIntoConstraints = false
    retryButton.setTitle("Reintentar", for: .normal)
    retryButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
    retryButton.isHidden = true
    retryButton.translatesAutoresizingMaskIntoConstraints = false
    retryButton.addTarget(
      self, action: #selector(retryLoad), for: .touchUpInside)
    overlay.addSubview(spinner)
    overlay.addSubview(overlayLabel)
    overlay.addSubview(retryButton)
    NSLayoutConstraint.activate([
      spinner.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
      spinner.centerYAnchor.constraint(
        equalTo: overlay.centerYAnchor, constant: -70),
      overlayLabel.topAnchor.constraint(
        equalTo: spinner.bottomAnchor, constant: 18),
      overlayLabel.leadingAnchor.constraint(
        equalTo: overlay.leadingAnchor, constant: 32),
      overlayLabel.trailingAnchor.constraint(
        equalTo: overlay.trailingAnchor, constant: -32),
      retryButton.topAnchor.constraint(
        equalTo: overlayLabel.bottomAnchor, constant: 20),
      retryButton.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
    ])
    showLoading()
  }

  private func showLoading() {
    overlay.isHidden = false
    spinner.startAnimating()
    spinner.isHidden = false
    retryButton.isHidden = true
    overlayLabel.text =
      kind == .discord ? "Cargando Discord…" : "Cargando YouTube…"
  }

  private func showError(_ message: String) {
    overlay.isHidden = false
    spinner.stopAnimating()
    spinner.isHidden = true
    retryButton.isHidden = false
    overlayLabel.text = message
  }

  private func hideOverlay() {
    overlay.isHidden = true
    spinner.stopAnimating()
  }

  private func loadInitial() {
    showLoading()
    loadTimeout?.cancel()
    let timeout = DispatchWorkItem { [weak self] in
      guard let self, !self.finishedOnce else { return }
      self.showError(
        "La página de inicio de sesión tardó demasiado en cargar. "
          + "Revisa tu conexión y toca Reintentar.")
    }
    loadTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: timeout)
    webView.load(
      URLRequest(
        url: initialURL, cachePolicy: .reloadIgnoringLocalCacheData,
        timeoutInterval: 30))
  }

  @objc private func retryLoad() {
    finishedOnce = false
    loadInitial()
  }

  func view() -> UIView { container }

  deinit {
    pollTimer?.invalidate()
    blankCheck?.cancel()
    loadTimeout?.cancel()
    if Self.currentDiscord === self { Self.currentDiscord = nil }
  }

  // Todo se queda dentro de la app: ventanas nuevas y esquemas
  // externos no abren Safari ni la app de Discord/Google.
  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = navigationAction.request.url else {
      decisionHandler(.cancel); return
    }
    if url.scheme != "http" && url.scheme != "https" && url.scheme != "about" {
      decisionHandler(.cancel); return
    }
    if navigationAction.targetFrame == nil {
      webView.load(navigationAction.request)
      decisionHandler(.cancel); return
    }
    decisionHandler(.allow)
  }


  // MARK: Carga visible: nunca blanco mudo

  func webView(
    _ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!
  ) {
    if !finishedOnce { showLoading() }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    finishedOnce = true
    loadTimeout?.cancel()
    // ¿Terminó pero en blanco? Se revisa el contenido real; si no
    // hay texto ni campos, error visible con Reintentar en vez de
    // la pantalla blanca de la captura.
    blankCheck?.cancel()
    let check = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.webView.evaluateJavaScript(
        "(document.body ? document.body.innerText.trim().length : 0)"
          + " + document.querySelectorAll('input,button').length"
      ) { raw, _ in
        let count = (raw as? NSNumber)?.intValue ?? 0
        if count > 0 {
          self.hideOverlay()
        } else {
          self.showError(
            "La página de inicio de sesión cargó en blanco "
              + "(\(self.webView.url?.absoluteString ?? "sin dirección")). "
              + "Toca Reintentar.")
        }
      }
    }
    blankCheck = check
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: check)
  }

  func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation!,
    withError error: Error
  ) {
    reportLoadError(error)
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    reportLoadError(error)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    finishedOnce = false
    showError(
      "El navegador interno se cerró por falta de memoria. "
        + "Toca Reintentar.")
  }

  private func reportLoadError(_ error: Error) {
    let ns = error as NSError
    // -999 cancelada (redirect interno): no es error del usuario.
    if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
      return
    }
    loadTimeout?.cancel()
    showError(
      "No se pudo cargar el inicio de sesión: "
        + "\(error.localizedDescription) Toca Reintentar.")
  }

  // MARK: WKUIDelegate (ventanas y diálogos JS dentro de la app)

  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    // Discord/Google abren ventanas (captcha, ayuda): se cargan en
    // el mismo WKWebView, nunca Safari ni otra app. Sin esto la
    // ventana quedaba en blanco.
    if navigationAction.targetFrame == nil {
      webView.load(navigationAction.request)
    }
    return nil
  }

  func webView(
    _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping () -> Void
  ) {
    completionHandler()
  }

  func webView(
    _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping (Bool) -> Void
  ) {
    completionHandler(true)
  }

  func webView(
    _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
    defaultText: String?, initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping (String?) -> Void
  ) {
    completionHandler(defaultText)
  }

  private func pollDiscord() {
    guard !savedDiscord, finishedOnce else { return }
    captureDiscordToken { [weak self] ok in
      if ok {
        self?.savedDiscord = true
        self?.pollTimer?.invalidate()
      }
    }
  }

  private func captureDiscordToken(done: @escaping (Bool) -> Void) {
    webView.evaluateJavaScript(Self.discordHookJS) { _, _ in }
    webView.evaluateJavaScript(Self.discordReadJS) { raw, _ in
      guard let token = Self.parseDiscordToken(raw) else {
        done(false); return
      }
      let json = "{\"access\":\(Self.jsonString(token)),\"kind\":\"user\"}"
      KeychainStore.save(json, account: "discord-token")
      done(true)
    }
  }

  static func captureDiscord(done: @escaping (Bool) -> Void) {
    guard let view = currentDiscord else {
      done(KeychainStore.load(account: "discord-token") != nil)
      return
    }
    view.captureDiscordToken(done: done)
  }

  private static func jsonString(_ value: String) -> String {
    let data = try? JSONSerialization.data(withJSONObject: [value])
    let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
    return String(text.dropFirst().dropLast())
  }

  private static func parseDiscordToken(_ raw: Any?) -> String? {
    guard var value = raw as? String else { return nil }
    value = value.trimmingCharacters(in: .whitespaces)
      .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    let looks = value.count >= 40 && value.filter { $0 == "." }.count >= 2
      && !value.contains(" ")
    return looks ? value : nil
  }

  private static let discordHookJS = """
    (function() {
      if (window.__pocoyiHook) return;
      window.__pocoyiHook = true;
      function save(t) {
        if (t && typeof t === 'string' && t.length >= 40 &&
            t.indexOf('.') > 0) {
          window.__pocoyiDiscordToken = t.replace(/^"|"$/g, '');
        }
      }
      function fromHeaders(h) {
        try {
          if (!h) return;
          if (typeof h.get === 'function') {
            save(h.get('Authorization') || h.get('authorization'));
          } else if (Array.isArray(h)) {
            h.forEach(function(p) {
              if (p && String(p[0]).toLowerCase() === 'authorization') save(p[1]);
            });
          } else {
            save(h.Authorization || h.authorization);
          }
        } catch (e) {}
      }
      var origFetch = window.fetch;
      if (origFetch) {
        window.fetch = function(input, init) {
          try {
            if (init) fromHeaders(init.headers);
            if (input && input.headers) fromHeaders(input.headers);
          } catch (e) {}
          var result = origFetch.apply(this, arguments);
          try {
            var url = String((input && input.url) || input || '');
            if (url.indexOf('/auth/login') >= 0 ||
                url.indexOf('/auth/mfa') >= 0) {
              result.then(function(r) {
                r.clone().json().then(function(j) {
                  if (j) save(j.token);
                }).catch(function() {});
              }).catch(function() {});
            }
          } catch (e) {}
          return result;
        };
      }
      var origOpen = XMLHttpRequest.prototype.open;
      var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
      XMLHttpRequest.prototype.open = function(method, url) {
        this.__pocoyiUrl = String(url || '');
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
        if (String(name).toLowerCase() === 'authorization') save(value);
        return origSetHeader.apply(this, arguments);
      };
      var origSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function() {
        var xhr = this;
        if (xhr.__pocoyiUrl &&
            (xhr.__pocoyiUrl.indexOf('/auth/login') >= 0 ||
             xhr.__pocoyiUrl.indexOf('/auth/mfa') >= 0)) {
          xhr.addEventListener('load', function() {
            try { save(JSON.parse(xhr.responseText).token); } catch (e) {}
          });
        }
        return origSend.apply(this, arguments);
      };
    })();
    """

  private static let discordReadJS = """
    (function() {
      try {
        if (window.__pocoyiDiscordToken) return window.__pocoyiDiscordToken;
        var t = localStorage.getItem('token');
        if (t) return t;
        var f = document.createElement('iframe');
        document.body.appendChild(f);
        t = f.contentWindow.localStorage.getItem('token');
        f.remove();
        return t;
      } catch (e) { return null; }
    })()
    """
}


// MARK: - Voz DJ Pocoyin IA (iOS)

/// Voz local del DJ Pocoyin IA: AVSpeechSynthesizer del sistema
/// en español (es-MX, luego es-US, luego es), sin API ni red.
/// speakDj responde true solo cuando la presentación terminó de
/// sonar (Dart restaura el volumen entonces); false si no hay
/// voz española o se canceló. La música no se pausa: sesión
/// .playback con .mixWithOthers para convivir con el motor Dart.
final class DjVoice: NSObject, AVSpeechSynthesizerDelegate {
  static let shared = DjVoice()
  private let synthesizer = AVSpeechSynthesizer()
  private var channel: FlutterMethodChannel?
  private var pending: FlutterResult?
  private var audioPlayer: AVAudioPlayer?
  private var playerPending: FlutterResult?

  func register(messenger: FlutterBinaryMessenger) {
    synthesizer.delegate = self
    let channel = FlutterMethodChannel(
      name: "djfaraon.pocoyitube.music/host", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(false); return }
      switch call.method {
      case "speakDj":
        let text = (call.arguments as? [String: Any])?["text"] as? String ?? ""
        self.speak(text, result: result)
      case "playDjVoice":
        let asset = (call.arguments as? [String: Any])?["asset"] as? String ?? ""
        self.playAsset(asset, result: result)
      case "stopDjVoice":
        self.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func spanishVoice() -> AVSpeechSynthesisVoice? {
    for language in ["es-MX", "es-US", "es-ES", "es"] {
      if let voice = AVSpeechSynthesisVoice(language: language) {
        return voice
      }
    }
    return AVSpeechSynthesisVoice.speechVoices().first {
      $0.language.hasPrefix("es")
    }
  }

  /// Responde false de inmediato si no se puede hablar; si la
  /// presentación arranca, responde true al terminar de sonar.
  private func speak(_ text: String, result: @escaping FlutterResult) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let voice = spanishVoice() else {
      result(false); return
    }
    stop()
    pending = result
    try? AVAudioSession.sharedInstance().setCategory(
      .playback, mode: .spokenAudio, options: [.mixWithOthers])
    try? AVAudioSession.sharedInstance().setActive(true)
    let utterance = AVSpeechUtterance(string: trimmed)
    utterance.voice = voice
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate
    utterance.pitchMultiplier = 1.0
    utterance.volume = 1.0
    synthesizer.speak(utterance)
  }

  /// +112: MP3 grabado del asset Flutter (voz Jorge/Guy).
  private func playAsset(_ asset: String, result: @escaping FlutterResult) {
    stop()
    let path = "flutter_assets/\(asset)"
    guard let url = Bundle.main.url(forResource: path, withExtension: nil)
      ?? Bundle.main.url(
        forResource: (path as NSString).deletingPathExtension,
        withExtension: (path as NSString).pathExtension)
    else { result(false); return }
    try? AVAudioSession.sharedInstance().setCategory(
      .playback, mode: .spokenAudio, options: [.mixWithOthers])
    try? AVAudioSession.sharedInstance().setActive(true)
    do {
      let player = try AVAudioPlayer(contentsOf: url)
      player.delegate = self
      audioPlayer = player
      playerPending = result
      if !player.play() { finishPlayer(false) }
    } catch {
      result(false)
    }
  }

  private func finishPlayer(_ ok: Bool) {
    audioPlayer?.stop()
    audioPlayer = nil
    let result = playerPending
    playerPending = nil
    result?(ok)
  }

  private func stop() {
    finishPlayer(false)
    if synthesizer.isSpeaking {
      synthesizer.stopSpeaking(at: .immediate)
    }
    finish(false)
  }

  private func finish(_ spoken: Bool) {
    let result = pending
    pending = nil
    result?(spoken)
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didFinish utterance: AVSpeechUtterance
  ) {
    finish(true)
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didCancel utterance: AVSpeechUtterance
  ) {
    finish(false)
  }
}


extension DjVoice: AVAudioPlayerDelegate {
  func audioPlayerDidFinishPlaying(
    _ player: AVAudioPlayer, successfully flag: Bool
  ) {
    finishPlayer(flag)
  }

  func audioPlayerDecodeErrorDidOccur(
    _ player: AVAudioPlayer, error: Error?
  ) {
    finishPlayer(false)
  }
}
