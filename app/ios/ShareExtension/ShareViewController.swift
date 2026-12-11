import UIKit

/// « Partager › FLŌ » depuis TikTok (ou YouTube, Safari…) : le lien est
/// déposé dans la boîte d'envoi de FLŌ et on reste sur TikTok, avec un
/// message « Envoyé à FLŌ ». FLŌ ajoute le son en arrière-plan (son jouable
/// rangé dans « Envoyés à FLŌ », téléchargé) dès qu'il tourne.
/// Si la boîte n'est pas joignable, FLŌ est ouvert sur un écran « Envoyé ».
@objc(ShareViewController)
final class ShareViewController: UIViewController {
  private let card = UIView()
  private let icon = UIImageView()
  private let spinner = UIActivityIndicatorView(style: .medium)
  private let message = UILabel()
  private let detail = UILabel()
  private var started = false

  // Par-dessus TikTok, sans feuille : seul le petit message apparaît.
  override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
    super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
    modalPresentationStyle = .overFullScreen
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    modalPresentationStyle = .overFullScreen
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    // Fond transparent : TikTok reste visible derrière le message.
    view.backgroundColor = .clear
    card.backgroundColor = .secondarySystemBackground
    card.layer.cornerRadius = 18
    card.layer.shadowColor = UIColor.black.cgColor
    card.layer.shadowOpacity = 0.25
    card.layer.shadowRadius = 16
    card.layer.shadowOffset = CGSize(width: 0, height: 6)
    card.translatesAutoresizingMaskIntoConstraints = false

    icon.tintColor = UIColor(red: 0.55, green: 0.36, blue: 1.0, alpha: 1)
    icon.contentMode = .scaleAspectFit
    icon.isHidden = true
    spinner.startAnimating()
    message.text = "Envoi à FLŌ…"
    message.font = .preferredFont(forTextStyle: .headline)
    message.adjustsFontForContentSizeCategory = true
    message.numberOfLines = 0
    detail.font = .preferredFont(forTextStyle: .subheadline)
    detail.adjustsFontForContentSizeCategory = true
    detail.textColor = .secondaryLabel
    detail.numberOfLines = 0
    detail.isHidden = true

    let texts = UIStackView(arrangedSubviews: [message, detail])
    texts.axis = .vertical
    texts.spacing = 2
    let row = UIStackView(arrangedSubviews: [spinner, icon, texts])
    row.axis = .horizontal
    row.alignment = .center
    row.spacing = 12
    row.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(card)
    card.addSubview(row)
    NSLayoutConstraint.activate([
      card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      card.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -40),
      card.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
      card.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 20),
      card.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20),
      icon.widthAnchor.constraint(equalToConstant: 34),
      icon.heightAnchor.constraint(equalToConstant: 34),
      row.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
      row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
      row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
      row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
    ])
  }

  /// Affiche le résultat (coche ou erreur) dans le message.
  private func show(_ title: String, detail text: String?, ok: Bool) {
    spinner.stopAnimating()
    spinner.isHidden = true
    icon.image = UIImage(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
    if !ok { icon.tintColor = .systemOrange }
    icon.isHidden = false
    message.text = title
    detail.text = text
    detail.isHidden = text == nil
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
      show("Aucun lien trouvé", detail: "Ce partage ne contient pas de lien.", ok: false)
      finish(after: 1.6)
      return
    }
    // Chemin normal : déposé dans la boîte de FLŌ, on reste sur TikTok.
    if FloInbox.add(text) {
      FloInbox.post()
      show("Envoyé à FLŌ", detail: "Ajouté tout seul à « Envoyés à FLŌ »", ok: true)
      finish(after: 1.0)
      return
    }
    // Secours (FLŌ jamais ouvert depuis l'installation, boîte inaccessible) :
    // FLŌ s'ouvre sur l'écran « Envoyé », avec un bouton pour revenir.
    // Tout encodé sauf a-z, 0-9 et « -._~ » (accents, « + », « & » compris) :
    // FLŌ relit le texte à l'identique.
    let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    let encoded = text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    guard let url = URL(string: "flo://add?text=\(encoded)&via=open") else {
      fallback(text)
      return
    }
    openApp(url) { [weak self] opened in
      if opened {
        self?.show("Envoyé à FLŌ", detail: nil, ok: true)
        self?.finish(after: 0.4)
      } else {
        self?.fallback(text)
      }
    }
  }

  /// FLŌ n'a pas pu s'ouvrir : le lien est copié, à coller dans FLŌ.
  private func fallback(_ text: String) {
    UIPasteboard.general.string = text
    show("Lien copié", detail: "Ouvre FLŌ et touche « Coller un lien ».", ok: false)
    finish(after: 2.6)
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

  private func finish(after delay: TimeInterval) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
  }
}
