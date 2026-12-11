import UIKit

/// Boîte d'envoi partagée entre l'extension « Partager › FLŌ » et l'app.
///
/// C'est un presse-papiers nommé, visible seulement des apps signées par la
/// même équipe (l'app et son extension) : pas besoin d'« App Group », que
/// les installations gratuites (Sideloadly, SideStore) ne gèrent pas
/// toujours. L'extension y dépose le lien et prévient FLŌ (notification
/// Darwin) : on reste sur TikTok, FLŌ ajoute le son dès qu'il tourne.
enum FloInbox {
  static let name = UIPasteboard.Name("app.flo.music.inbox")
  static let type = "app.flo.music.inbox.v1"

  /// Prévient FLŌ (s'il tourne) qu'un envoi l'attend.
  static let signal = "app.flo.music.inbox.new"

  struct Item: Codable {
    let id: String
    let text: String
    let at: Double
  }

  struct Box: Codable {
    /// FLŌ a déjà lu cette boîte (elle est donc bien partagée).
    var appSeen: Double?
    var items: [Item]
  }

  private static var board: UIPasteboard? {
    UIPasteboard(name: name, create: true)
  }

  static func read() -> Box? {
    guard let data = board?.data(forPasteboardType: type) else { return nil }
    return try? JSONDecoder().decode(Box.self, from: data)
  }

  @discardableResult
  static func write(_ box: Box) -> Bool {
    guard let board = board, let data = try? JSONEncoder().encode(box) else { return false }
    board.setData(data, forPasteboardType: type)
    return true
  }

  /// Côté app : « FLŌ lit cette boîte ». L'extension n'y dépose un lien que
  /// si FLŌ l'a marquée ; sinon elle ouvre FLŌ (secours).
  static func markAppSeen() {
    var box = read() ?? Box(appSeen: nil, items: [])
    box.appSeen = Date().timeIntervalSince1970
    write(box)
  }

  /// Côté extension : dépose [text] ; faux si FLŌ ne lit pas cette boîte.
  static func add(_ text: String) -> Bool {
    guard var box = read(), box.appSeen != nil else { return false }
    let item = Item(id: UUID().uuidString, text: text, at: Date().timeIntervalSince1970)
    box.items.append(item)
    if box.items.count > 200 { box.items.removeFirst(box.items.count - 200) }
    guard write(box) else { return false }
    // Relu pour vérifier que le dépôt a bien eu lieu.
    return read()?.items.contains { $0.id == item.id } ?? false
  }

  /// Côté app : prend les envois en attente.
  static func take() -> [String] {
    guard var box = read(), !box.items.isEmpty else { return [] }
    let texts = box.items.map { $0.text }
    box.items = []
    write(box)
    return texts
  }

  /// Côté extension : réveille FLŌ s'il tourne (musique en fond…).
  static func post() {
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(signal as CFString), nil, nil, true)
  }
}
