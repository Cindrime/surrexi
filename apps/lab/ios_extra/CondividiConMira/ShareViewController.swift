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
  // L'app si apre solo quando i dati sono pronti E la schermata dell'estensione è visibile:
  // prima di viewDidAppear la catena dei responder non arriva ancora all'applicazione.
  private var datiPronti = false
  private var visibile = false
  private var aperta = false

  override func viewDidLoad() {
    super.viewDidLoad()
    // Prima era trasparente e si vedeva solo una schermata nera: ora dice cosa sta facendo.
    view.backgroundColor = .systemBackground
    let attesa = UILabel()
    attesa.text = "Apro Mira…"
    attesa.font = .systemFont(ofSize: 17)
    attesa.textColor = .secondaryLabel
    attesa.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(attesa)
    NSLayoutConstraint.activate([
      attesa.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      attesa.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
    let elementi = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
    for elemento in elementi {
      if let t = elemento.attributedContentText?.string, !t.isEmpty { aggiungiTesto(t) }
      for p in elemento.attachments ?? [] { leggi(p) }
    }
    gruppo.notify(queue: .main) { [weak self] in
      self?.datiPronti = true
      self?.provaAdAprire()
    }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    visibile = true
    provaAdAprire()
  }

  private func provaAdAprire() {
    guard datiPronti, visibile, !aperta else { return }
    aperta = true
    apriSurrexi()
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
    if testo.isEmpty && immagini.isEmpty && documento == nil {
      mostraAvviso("Mira non ha trovato niente da leggere in quello che hai condiviso. Se è un PDF più grande di 5 MB, per ora non passa.")
      return
    }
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
    guard let indirizzo = c.url else { return chiudi() }
    apri(indirizzo) { [weak self] riuscito in
      DispatchQueue.main.async {
        if riuscito { self?.chiudi() }
        else {
          self?.mostraAvviso("iOS non ha lasciato aprire Mira da qui. Il contenuto è pronto: apri Surrexi e riprova a condividere, oppure incollalo in chat.")
        }
      }
    }
  }

  private func chiudi() {
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }

  /// Un'estensione non può usare UIApplication.shared né chiamare open(_:): si prende
  /// l'applicazione tramite il runtime (o risalendo la catena dei responder) e si chiama
  /// openURL:options:completionHandler:, così l'estensione si compila con
  /// APPLICATION_EXTENSION_API_ONLY = YES (obbligatorio con Xcode 16+).
  /// Si chiude l'estensione solo dopo la risposta di iOS: chiuderla subito poteva
  /// annullare l'apertura (6/12/2026, "il tasto condividi non funziona").
  private func apri(_ url: URL, fatto: @escaping (Bool) -> Void) {
    let sel = NSSelectorFromString("openURL:options:completionHandler:")
    var candidati: [NSObject] = []
    let condivisa = NSSelectorFromString("sharedApplication")
    if let classe: AnyObject = NSClassFromString("UIApplication"),
       classe.responds(to: condivisa),
       let app = classe.perform(condivisa)?.takeUnretainedValue() as? NSObject {
      candidati.append(app)
    }
    var r: UIResponder? = self
    while let x = r { if !candidati.contains(x) { candidati.append(x) }; r = x.next }
    typealias Apri = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?) -> Void
    for x in candidati where x.responds(to: sel) {
      guard let imp = x.method(for: sel) else { continue }
      var risposto = false
      let blocco: @convention(block) (Bool) -> Void = { ok in
        DispatchQueue.main.async {
          if risposto { return }
          risposto = true
          fatto(ok)
        }
      }
      unsafeBitCast(imp, to: Apri.self)(x, sel, url as NSURL, NSDictionary(), blocco)
      // Se iOS non risponde entro 2 secondi si considera aperta (l'estensione va in secondo piano).
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { blocco(true) }
      return
    }
    fatto(false)
  }

  /// Piccola scheda visibile quando qualcosa non va, invece di chiudersi senza dire niente.
  private func mostraAvviso(_ testo: String) {
    view.backgroundColor = UIColor.black.withAlphaComponent(0.35)
    let scheda = UIView()
    scheda.backgroundColor = .systemBackground
    scheda.layer.cornerRadius = 16
    scheda.translatesAutoresizingMaskIntoConstraints = false
    let titolo = UILabel()
    titolo.text = "Condividi con Mira"
    titolo.font = .boldSystemFont(ofSize: 17)
    let corpo = UILabel()
    corpo.text = testo
    corpo.numberOfLines = 0
    corpo.font = .systemFont(ofSize: 15)
    let ok = UIButton(type: .system)
    ok.setTitle("Ok", for: .normal)
    ok.titleLabel?.font = .boldSystemFont(ofSize: 17)
    ok.addTarget(self, action: #selector(premiOk), for: .touchUpInside)
    let pila = UIStackView(arrangedSubviews: [titolo, corpo, ok])
    pila.axis = .vertical
    pila.spacing = 12
    pila.translatesAutoresizingMaskIntoConstraints = false
    scheda.addSubview(pila)
    view.addSubview(scheda)
    NSLayoutConstraint.activate([
      scheda.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      scheda.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      scheda.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.85),
      pila.topAnchor.constraint(equalTo: scheda.topAnchor, constant: 20),
      pila.bottomAnchor.constraint(equalTo: scheda.bottomAnchor, constant: -16),
      pila.leadingAnchor.constraint(equalTo: scheda.leadingAnchor, constant: 20),
      pila.trailingAnchor.constraint(equalTo: scheda.trailingAnchor, constant: -20),
    ])
  }

  @objc private func premiOk() { chiudi() }
}
