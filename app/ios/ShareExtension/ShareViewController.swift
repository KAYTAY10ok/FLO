import UIKit

/// « Partager › FLŌ » depuis TikTok (ou YouTube, Safari…) : le lien partagé
/// est envoyé à FLŌ, qui s'ouvre et l'ajoute tout seul (son TikTok jouable,
/// avec son nom et son image).
@objc(ShareViewController)
final class ShareViewController: UIViewController {
  private let card = UIView()
  private let message = UILabel()
  private var started = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor.black.withAlphaComponent(0.3)
    card.backgroundColor = .secondarySystemBackground
    card.layer.cornerRadius = 14
    card.translatesAutoresizingMaskIntoConstraints = false
    message.text = "Ajout à FLŌ…"
    message.numberOfLines = 0
    message.textAlignment = .center
    message.font = .preferredFont(forTextStyle: .headline)
    message.adjustsFontForContentSizeCategory = true
    message.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(card)
    card.addSubview(message)
    NSLayoutConstraint.activate([
      card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      card.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
      card.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
      card.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
      message.topAnchor.constraint(equalTo: card.topAnchor, constant: 22),
      message.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -22),
      message.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
      message.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
    ])
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !started else { return }
    started = true
    sharedText { [weak self] text in self?.send(text) }
  }

  /// Texte et liens partagés (TikTok envoie un texte + le lien du son ou de la vidéo).
  private func sharedText(_ completion: @escaping (String?) -> Void) {
    let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
    var parts: [String] = []
    let lock = NSLock()
    let group = DispatchGroup()
    for item in items {
      if let text = item.attributedContentText?.string, !text.isEmpty {
        lock.lock()
        parts.append(text)
        lock.unlock()
      }
      for provider in item.attachments ?? [] {
        for type in ["public.url", "public.plain-text"] where provider.hasItemConformingToTypeIdentifier(type) {
          group.enter()
          provider.loadItem(forTypeIdentifier: type, options: nil) { value, _ in
            var found: String?
            if let url = value as? URL {
              found = url.absoluteString
            } else if let text = value as? String {
              found = text
            } else if let data = value as? Data {
              found = String(data: data, encoding: .utf8)
            }
            if let found = found, !found.isEmpty {
              lock.lock()
              parts.append(found)
              lock.unlock()
            }
            group.leave()
          }
        }
      }
    }
    group.notify(queue: .main) {
      var seen = Set<String>()
      let unique = parts.filter { seen.insert($0).inserted }
      completion(unique.isEmpty ? nil : String(unique.joined(separator: "\n").prefix(4000)))
    }
  }

  private func send(_ text: String?) {
    guard let text = text else {
      finish("Aucun lien trouvé dans ce partage.", after: 1.8)
      return
    }
    // Tout encodé sauf a-z, 0-9 et « -._~ » (accents, « + », « & » compris) :
    // FLŌ relit le texte à l'identique.
    let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    let encoded = text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    guard let url = URL(string: "flo://add?text=\(encoded)") else {
      fallback(text)
      return
    }
    openApp(url) { [weak self] opened in
      if opened {
        self?.finish("Ouverture de FLŌ…", after: 0.4)
      } else {
        self?.fallback(text)
      }
    }
  }

  /// FLŌ n'a pas pu s'ouvrir : le lien est copié, à coller dans FLŌ.
  private func fallback(_ text: String) {
    UIPasteboard.general.string = text
    finish("Lien copié : ouvre FLŌ et touche « Coller un lien ».", after: 2.6)
  }

  /// Ouvre FLŌ. Une extension n'a pas le droit d'appeler
  /// `UIApplication.open` (refusé à la compilation) : on retrouve
  /// l'application dans la chaîne des répondeurs et on l'appelle par le
  /// runtime Objective-C.
  private func openApp(_ url: URL, completion: @escaping (Bool) -> Void) {
    let modern = NSSelectorFromString("openURL:options:completionHandler:")
    let legacy = NSSelectorFromString("openURL:")
    var responder: UIResponder? = self
    while let current = responder {
      if let application = current as? UIApplication {
        if application.responds(to: modern) {
          typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?) -> Void
          let open = unsafeBitCast(application.method(for: modern), to: OpenURL.self)
          let done: @convention(block) (Bool) -> Void = { opened in
            DispatchQueue.main.async { completion(opened) }
          }
          open(application, modern, url as NSURL, NSDictionary(), done)
          return
        }
        // Anciennes versions d'iOS.
        if application.responds(to: legacy) {
          application.perform(legacy, with: url)
          completion(true)
          return
        }
      }
      responder = current.next
    }
    completion(false)
  }

  private func finish(_ text: String, after delay: TimeInterval) {
    message.text = text
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
  }
}
