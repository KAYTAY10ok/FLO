import AVFoundation
import AuthenticationServices
import Flutter
import MediaPlayer
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FloSystemPlugin") {
      FloSystemPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FloLinksPlugin") {
      FloLinksPlugin.register(with: registrar)
    }
  }
}

/// Envois de « Partager › FLŌ » (TikTok, YouTube, Safari…), lus par FLŌ
/// sur le canal « flo/links » (méthode « take ») :
/// - déposés dans la boîte partagée ([FloInbox]) pendant qu'on reste sur
///   TikTok, lus dès que FLŌ tourne (signal immédiat si la musique joue) ;
/// - ou, en secours, liens « flo://add?text=… » qui ouvrent FLŌ, gardés
///   ici jusqu'à ce que FLŌ les lise (rien n'est perdu au démarrage).
/// Aussi : notifications « son ajouté » quand FLŌ est en arrière-plan.
final class FloLinksPlugin: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private static var pending: [String] = []
  private var channel: FlutterMethodChannel?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = FloLinksPlugin()
    let channel = FlutterMethodChannel(name: "flo/links", binaryMessenger: registrar.messenger())
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addSceneDelegate(instance)
    // FLŌ lit la boîte : l'extension peut y déposer sans ouvrir FLŌ.
    FloInbox.markAppSeen()
    instance.listen()
  }

  /// Signal de l'extension : un envoi attend (FLŌ en fond, musique en cours).
  private func listen() {
    CFNotificationCenterAddObserver(
      CFNotificationCenterGetDarwinNotifyCenter(),
      Unmanaged.passUnretained(self).toOpaque(),
      { _, observer, _, _, _ in
        guard let observer = observer else { return }
        let plugin = Unmanaged<FloLinksPlugin>.fromOpaque(observer).takeUnretainedValue()
        DispatchQueue.main.async { plugin.inboxChanged() }
      },
      FloInbox.signal as CFString,
      nil,
      .deliverImmediately)
  }

  private func inboxChanged() {
    if !(FloInbox.read()?.items.isEmpty ?? true) {
      channel?.invokeMethod("available", arguments: nil)
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "take":
      let inbox = FloInbox.take().compactMap(FloLinksPlugin.link)
      result(FloLinksPlugin.pending + inbox)
      FloLinksPlugin.pending.removeAll()
    case "notify":
      notify(title: args["title"] as? String ?? "FLŌ", body: args["body"] as? String ?? "")
      result(nil)
    case "requestNotifications":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
        DispatchQueue.main.async { result(granted) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Texte déposé par l'extension → lien lu par FLŌ (« via=inbox » : sans
  /// écran « Envoyé », on est resté sur TikTok).
  private static func link(_ text: String) -> String? {
    // Tout encodé sauf a-z, 0-9 et « -._~ » (comme l'extension) : relu à l'identique.
    let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    guard let encoded = text.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
    return "flo://add?text=\(encoded)&via=inbox"
  }

  private func notify(title: String, body: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = nil
    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
  }

  private func receive(_ urls: [URL]) -> Bool {
    let ours = urls.filter { $0.scheme?.lowercased() == "flo" }.map { $0.absoluteString }
    // « Ouvrir avec FLŌ » (Fichiers…) : export TikTok, sauvegarde, musique.
    let files = urls.filter { $0.isFileURL }.compactMap(FloLinksPlugin.copyIn)
    guard !ours.isEmpty || !files.isEmpty else { return false }
    FloLinksPlugin.pending.append(contentsOf: ours + files.map { $0.absoluteString })
    channel?.invokeMethod("available", arguments: nil)
    return true
  }

  /// Copie (ou déplace, s'il est dans « Inbox ») un fichier reçu dans un
  /// dossier temporaire de FLŌ, lisible ensuite sans autorisation spéciale.
  private static func copyIn(_ url: URL) -> URL? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Recus", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let dest = dir.appendingPathComponent(url.lastPathComponent)
    try? FileManager.default.removeItem(at: dest)
    do {
      if url.path.contains("/Documents/Inbox/") {
        try FileManager.default.moveItem(at: url, to: dest)
      } else {
        try FileManager.default.copyItem(at: url, to: dest)
      }
      return dest
    } catch {
      return nil
    }
  }

  // App lancée par le lien.
  @objc(scene:willConnectToSession:options:)
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    return receive(connectionOptions?.urlContexts.map { $0.url } ?? [])
  }

  // App déjà ouverte (ou en arrière-plan).
  @objc(scene:openURLContexts:)
  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    return receive(URLContexts.map { $0.url })
  }

  // Retour dans FLŌ : boîte marquée et envois en attente lus.
  @objc(sceneDidBecomeActive:)
  func sceneDidBecomeActive(_ scene: UIScene) {
    FloInbox.markAppSeen()
    inboxChanged()
  }
}

/// Canal « flo/system » : espace disque, bibliothèque Musique de l'iPhone
/// (titres non protégés exportés pour FLŌ) et pilotage de l'app Musique
/// pour les titres Apple Music protégés (lus hors ligne par Musique).
final class FloSystemPlugin: NSObject, FlutterPlugin, ASWebAuthenticationPresentationContextProviding {
  private let player = MPMusicPlayerController.systemMusicPlayer
  private var authSession: ASWebAuthenticationSession?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "flo/system", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(FloSystemPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "freeSpace":
      result(freeSpace(path: args["path"] as? String ?? NSHomeDirectory()))
    case "keepAwake":
      keepAwake(args["on"] as? Bool ?? false)
      result(nil)
    case "mediaAuthorize":
      authorize(result)
    case "mediaSongs":
      result(songs())
    case "mediaExport":
      export(ids: args["ids"] as? [String] ?? [], dir: args["dir"] as? String ?? NSTemporaryDirectory(), result: result)
    case "systemPlay":
      systemPlay(ids: args["ids"] as? [String] ?? [], start: args["start"] as? Int ?? 0)
      result(nil)
    case "systemControl":
      systemControl(args["action"] as? String ?? "")
      result(nil)
    case "systemState":
      result(systemState())
    case "webAuth":
      webAuth(url: args["url"] as? String ?? "", scheme: args["scheme"] as? String ?? "", result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Connexion (Google) dans la fenêtre sécurisée d'Apple

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    return scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? ASPresentationAnchor()
  }

  private func webAuth(url: String, scheme: String, result: @escaping FlutterResult) {
    guard let authUrl = URL(string: url) else {
      result(nil)
      return
    }
    let session = ASWebAuthenticationSession(url: authUrl, callbackURLScheme: scheme) { callback, _ in
      DispatchQueue.main.async {
        result(callback?.absoluteString)
        self.authSession = nil
      }
    }
    session.presentationContextProvider = self
    session.prefersEphemeralWebBrowserSession = false
    authSession = session
    if !session.start() {
      authSession = nil
      result(nil)
    }
  }

  // MARK: Longs téléchargements

  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

  /// Écran gardé allumé ; en arrière-plan, iOS laisse encore un peu de temps
  /// pour finir les sons en cours.
  private func keepAwake(_ on: Bool) {
    UIApplication.shared.isIdleTimerDisabled = on
    if on {
      guard backgroundTask == .invalid else { return }
      backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "FLO téléchargements") { [weak self] in
        self?.endBackgroundWork()
      }
    } else {
      endBackgroundWork()
    }
  }

  private func endBackgroundWork() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }

  // MARK: Espace disque

  private func freeSpace(path: String) -> Int64? {
    let url = URL(fileURLWithPath: path)
    if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
       let capacity = values.volumeAvailableCapacityForImportantUsage {
      return capacity
    }
    if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path),
       let free = attrs[.systemFreeSize] as? NSNumber {
      return free.int64Value
    }
    return nil
  }

  // MARK: Bibliothèque Musique

  private func statusName(_ status: MPMediaLibraryAuthorizationStatus) -> String {
    switch status {
    case .authorized: return "authorized"
    case .denied: return "denied"
    case .restricted: return "restricted"
    case .notDetermined: return "notDetermined"
    @unknown default: return "unknown"
    }
  }

  private func authorize(_ result: @escaping FlutterResult) {
    let status = MPMediaLibrary.authorizationStatus()
    if status == .notDetermined {
      MPMediaLibrary.requestAuthorization { newStatus in
        DispatchQueue.main.async { result(self.statusName(newStatus)) }
      }
    } else {
      result(statusName(status))
    }
  }

  private func allItems() -> [MPMediaItem] {
    guard MPMediaLibrary.authorizationStatus() == .authorized else { return [] }
    return MPMediaQuery.songs().items ?? []
  }

  private func songs() -> [[String: Any]] {
    return allItems().map { item in
      [
        "id": String(item.persistentID),
        "title": item.title ?? "",
        "artist": item.artist ?? "",
        "album": item.albumTitle ?? "",
        "albumArtist": item.albumArtist ?? "",
        "genre": item.genre ?? "",
        "durationMs": item.playbackDuration.isFinite ? Int(item.playbackDuration * 1000) : 0,
        "trackNumber": item.albumTrackNumber,
        // Protégé (Apple Music, DRM) ou pas encore téléchargé : lisible seulement par Musique.
        "protected": item.hasProtectedAsset || item.assetURL == nil,
        "cloud": item.isCloudItem,
        "dateAdded": Int(item.dateAdded.timeIntervalSince1970 * 1000),
      ]
    }
  }

  private func itemsById() -> [String: MPMediaItem] {
    return Dictionary(allItems().map { (String($0.persistentID), $0) }, uniquingKeysWith: { first, _ in first })
  }

  /// Exporte (sans réencodage de qualité) les titres non protégés en .m4a
  /// dans [dir], un par un pour limiter la mémoire.
  private func export(ids: [String], dir: String, result: @escaping FlutterResult) {
    let byId = itemsById()
    var pending = ids
    var out: [[String: Any]] = []
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

    func next() {
      guard !pending.isEmpty else {
        DispatchQueue.main.async { result(out) }
        return
      }
      let id = pending.removeFirst()
      guard let item = byId[id], let url = item.assetURL, !item.hasProtectedAsset else {
        out.append(["id": id, "error": "protected"])
        next()
        return
      }
      let asset = AVURLAsset(url: url)
      guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
        out.append(["id": id, "error": "export"])
        next()
        return
      }
      let base = "\(item.artist ?? "") - \(item.title ?? id)"
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: ":", with: "_")
        .trimmingCharacters(in: .whitespaces)
      var dest = URL(fileURLWithPath: dir).appendingPathComponent("\(base).m4a")
      var n = 1
      while FileManager.default.fileExists(atPath: dest.path) {
        dest = URL(fileURLWithPath: dir).appendingPathComponent("\(base) (\(n)).m4a")
        n += 1
      }
      session.outputURL = dest
      session.outputFileType = .m4a
      session.metadata = asset.metadata // titre, artiste, album, pochette
      session.exportAsynchronously {
        if session.status == .completed {
          out.append(["id": id, "path": dest.path])
        } else {
          out.append(["id": id, "error": session.error?.localizedDescription ?? "export"])
        }
        next()
      }
    }
    next()
  }

  // MARK: App Musique (titres Apple Music protégés)

  private func systemPlay(ids: [String], start: Int) {
    let byId = itemsById()
    let items = ids.compactMap { byId[$0] }
    guard !items.isEmpty else { return }
    player.setQueue(with: MPMediaItemCollection(items: items))
    if start > 0 && start < items.count {
      player.nowPlayingItem = items[start]
    }
    player.play()
  }

  private func systemControl(_ action: String) {
    switch action {
    case "play": player.play()
    case "pause": player.pause()
    case "next": player.skipToNextItem()
    case "previous": player.skipToPreviousItem()
    default: break
    }
  }

  private func systemState() -> [String: Any] {
    let item = player.nowPlayingItem
    let position = player.currentPlaybackTime
    let duration = item?.playbackDuration ?? 0
    return [
      "id": item.map { String($0.persistentID) } ?? "",
      "title": item?.title ?? "",
      "artist": item?.artist ?? "",
      "playing": player.playbackState == .playing,
      "positionMs": position.isFinite ? Int(position * 1000) : 0,
      "durationMs": duration.isFinite ? Int(duration * 1000) : 0,
    ]
  }
}
