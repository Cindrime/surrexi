// «Ehi Siri, chiedi a Mira» (15/12/2026): comando rapido dell'app (iOS 16+).
// Siri chiede la domanda, poi apre Surrexi con surrexi://mira/chiedi?d=...
// e Mira la manda subito in una chat nuova. Sta nel target Runner.
import AppIntents
import UIKit

@available(iOS 16.0, *)
struct ChiediAMira: AppIntent {
  static var title: LocalizedStringResource = "Chiedi a Mira"
  static var description = IntentDescription("Fai una domanda a Mira: apre Surrexi e la manda subito.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Domanda", requestValueDialog: IntentDialog("Cosa vuoi chiedere a Mira?"))
  var domanda: String

  @MainActor
  func perform() async throws -> some IntentResult {
    var c = URLComponents()
    c.scheme = "surrexi"
    c.host = "mira"
    c.path = "/chiedi"
    c.queryItems = [URLQueryItem(name: "d", value: domanda)]
    if let url = c.url {
      await UIApplication.shared.open(url)
    }
    return .result()
  }
}

@available(iOS 16.0, *)
struct ParlaConMira: AppIntent {
  static var title: LocalizedStringResource = "Parla con Mira"
  static var description = IntentDescription("Apre Surrexi con il microfono già acceso.")
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    if let url = URL(string: "surrexi://mira/voce") {
      await UIApplication.shared.open(url)
    }
    return .result()
  }
}

@available(iOS 16.0, *)
struct ComandiRapidiMira: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ChiediAMira(),
      phrases: [
        "Chiedi a Mira con \(.applicationName)",
        "Fai una domanda a Mira con \(.applicationName)",
        "\(.applicationName) chiedi a Mira",
      ],
      shortTitle: "Chiedi a Mira",
      systemImageName: "sparkles"
    )
    AppShortcut(
      intent: ParlaConMira(),
      phrases: [
        "Parla con Mira su \(.applicationName)",
        "\(.applicationName) parla con Mira",
      ],
      shortTitle: "Parla con Mira",
      systemImageName: "mic.fill"
    )
  }
}
