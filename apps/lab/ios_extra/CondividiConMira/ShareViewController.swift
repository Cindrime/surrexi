import UIKit
import UniformTypeIdentifiers

/// «Condividi con Mira» (6/12/2026): estensione del menu Condividi di iOS.
/// Raccoglie testo, link, foto e un documento e apre Surrexi con il contenuto
/// pronto da mandare. Testo e link viaggiano nell'indirizzo surrexi://condividi;
/// foto e file passano dagli Appunti (iOS chiede una volta il permesso di incollare),
/// perché senza App Group l'estensione non può scrivere nei file dell'app.
@objc(ShareViewController)
class ShareViewController: UIViewController {
  private var testi: [String] = []
  private var foto: [String] = []
  private var file: [String: String]? = nil
  private let gruppo = DispatchGroup()
  private let coda = DispatchQueue(label: "condividi.mira")

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    let elementi = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
    for elemento in elementi {
      if let t = elemento.attributedContentText?.string, !t.isEmpty { aggiungiTesto(t) }
      for p in elemento.attachments ?? [] { leggi(p) }
    }
    gruppo.notify(queue: .main) { [weak self] in self?.apriSurrexi() }
  }

  private func aggiungiTesto(_ t: String) {
    coda.sync { if !testi.contains(t) { testi.append(t) } }
  }

  private func leggi(_ p: NSItemProvider) {
    let immagine = UTType.image.identifier
    let pdf = UTType.pdf.identifier
    let url = UTType.url.identifier
    let testo = UTType.plainText.identifier
    if p.hasItemConformingToTypeIdentifier(immagine) {
      gruppo.enter()
      p.loadItem(forTypeIdentifier: immagine, options: nil) { [weak self] dato, _ in
        defer { self?.gruppo.leave() }
        var img: UIImage? = nil
        if let u = dato as? URL, let d = try? Data(contentsOf: u) { img = UIImage(data: d) }
        else if let d = dato as? Data { img = UIImage(data: d) }
        else if let i = dato as? UIImage { img = i }
        guard let pronta = img.flatMap({ ShareViewController.jpeg($0) }) else { return }
        self?.coda.sync { if (self?.foto.count ?? 0) < 10 { self?.foto.append(pronta) } }
      }
    } else if p.hasItemConformingToTypeIdentifier(pdf) || p.hasItemConformingToTypeIdentifier(UTType.data.identifier) && !p.hasItemConformingToTypeIdentifier(url) && !p.hasItemConformingToTypeIdentifier(testo) {
      let tipo = p.hasItemConformingToTypeIdentifier(pdf) ? pdf : UTType.data.identifier
      gruppo.enter()
      p.loadItem(forTypeIdentifier: tipo, options: nil) { [weak self] dato, _ in
        defer { self?.gruppo.leave() }
        var nome = p.suggestedName ?? "documento"
        var d: Data? = nil
        if let u = dato as? URL { d = try? Data(contentsOf: u); nome = u.lastPathComponent }
        else if let x = dato as? Data { d = x }
        guard let dati = d, dati.count <= 5 * 1024 * 1024 else { return }
        if tipo == pdf && !nome.lowercased().hasSuffix(".pdf") { nome += ".pdf" }
        self?.coda.sync { self?.file = ["nome": nome, "dati": dati.base64EncodedString()] }
      }
    } else if p.hasItemConformingToTypeIdentifier(url) {
      gruppo.enter()
      p.loadItem(forTypeIdentifier: url, options: nil) { [weak self] dato, _ in
        defer { self?.gruppo.leave() }
        if let u = dato as? URL, !u.isFileURL { self?.aggiungiTesto(u.absoluteString) }
      }
    } else if p.hasItemConformingToTypeIdentifier(testo) {
      gruppo.enter()
      p.loadItem(forTypeIdentifier: testo, options: nil) { [weak self] dato, _ in
        defer { self?.gruppo.leave() }
        if let t = dato as? String { self?.aggiungiTesto(t) }
        else if let d = dato as? Data, let t = String(data: d, encoding: .utf8) { self?.aggiungiTesto(t) }
      }
    }
  }

  /// Foto ridotta (lato lungo 1600 px) e compressa in JPEG, in base64.
  static func jpeg(_ img: UIImage) -> String? {
    let lato: CGFloat = 1600
    let s = img.size
    let k = min(1, lato / max(s.width, s.height, 1))
    let nuova = CGSize(width: max(1, floor(s.width * k)), height: max(1, floor(s.height * k)))
    let formato = UIGraphicsImageRendererFormat.default()
    formato.scale = 1
    let r = UIGraphicsImageRenderer(size: nuova, format: formato).image { _ in img.draw(in: CGRect(origin: .zero, size: nuova)) }
    return r.jpegData(compressionQuality: 0.8)?.base64EncodedString()
  }

  private func apriSurrexi() {
    let testo = coda.sync { testi.joined(separator: "\n") }
    let (immagini, documento) = coda.sync { (foto, file) }
    var c = URLComponents()
    c.scheme = "surrexi"
    c.host = "condividi"
    if immagini.isEmpty && documento == nil {
      c.queryItems = [URLQueryItem(name: "testo", value: String(testo.prefix(8000)))]
    } else {
      var pacco: [String: Any] = ["surrexi-condividi": 1, "testo": testo, "foto": immagini]
      if let f = documento { pacco["file"] = f }
      if let d = try? JSONSerialization.data(withJSONObject: pacco), let s = String(data: d, encoding: .utf8) {
        UIPasteboard.general.string = s
      }
      c.queryItems = [URLQueryItem(name: "appunti", value: "1"), URLQueryItem(name: "testo", value: String(testo.prefix(2000)))]
    }
    if let indirizzo = c.url { apri(indirizzo) }
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }

  /// Un'estensione non può usare UIApplication.shared né chiamare open(_:): si risale la
  /// catena dei responder e si chiama openURL:options:completionHandler: tramite il runtime,
  /// così l'estensione si compila con APPLICATION_EXTENSION_API_ONLY = YES (obbligatorio con Xcode 16+).
  private func apri(_ url: URL) {
    let sel = NSSelectorFromString("openURL:options:completionHandler:")
    typealias Apri = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?) -> Void
    var r: UIResponder? = self
    while let x = r {
      if x.responds(to: sel), let imp = x.method(for: sel) {
        unsafeBitCast(imp, to: Apri.self)(x, sel, url as NSURL, NSDictionary(), nil)
        return
      }
      r = x.next
    }
  }
}
