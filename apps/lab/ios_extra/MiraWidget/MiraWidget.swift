// Widget «Mira» per la Home (15/12/2026): tre tasti che aprono Surrexi con
// surrexi://mira/<azione> (nuova chat, parla, foto). Statico: niente dati
// condivisi con l'app, quindi niente App Group né firma particolare.
import SwiftUI
import WidgetKit

struct VoceMira: TimelineEntry {
  let date: Date
}

struct FornitoreMira: TimelineProvider {
  func placeholder(in context: Context) -> VoceMira { VoceMira(date: Date()) }
  func getSnapshot(in context: Context, completion: @escaping (VoceMira) -> Void) {
    completion(VoceMira(date: Date()))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<VoceMira>) -> Void) {
    completion(Timeline(entries: [VoceMira(date: Date())], policy: .never))
  }
}

private let violaMira = Color(red: 0.42, green: 0.30, blue: 0.85)

struct TastoMira: View {
  let simbolo: String
  let titolo: String
  let azione: String

  var body: some View {
    Link(destination: URL(string: "surrexi://mira/\(azione)")!) {
      VStack(spacing: 4) {
        Image(systemName: simbolo).font(.system(size: 20, weight: .semibold))
        Text(titolo).font(.system(size: 11, weight: .medium)).lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.white.opacity(0.18))
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
  }
}

struct VistaMira: View {
  @Environment(\.widgetFamily) var famiglia
  let voce: VoceMira

  var body: some View {
    sfondo(contenuto)
  }

  // Il widget piccolo ha un solo punto da toccare (regola di iOS): apre una chat nuova.
  // Il medio ha tre tasti; quello della schermata bloccata accende subito il microfono.
  @ViewBuilder private var contenuto: some View {
    switch famiglia {
    case .systemSmall:
      VStack(alignment: .leading, spacing: 6) {
        Image(systemName: "sparkles").font(.system(size: 22, weight: .semibold))
        Spacer(minLength: 0)
        Text("Mira").font(.system(size: 20, weight: .bold))
        Text("Chiedimi qualcosa").font(.system(size: 12)).opacity(0.85)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .widgetURL(URL(string: "surrexi://mira/nuova"))
    case .systemMedium:
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 6) {
          Image(systemName: "sparkles")
          Text("Mira").font(.system(size: 15, weight: .bold))
        }
        HStack(spacing: 8) {
          TastoMira(simbolo: "plus.bubble", titolo: "Nuova chat", azione: "nuova")
          TastoMira(simbolo: "mic.fill", titolo: "Parla", azione: "voce")
          TastoMira(simbolo: "camera.fill", titolo: "Foto", azione: "foto")
        }
      }
      .widgetURL(URL(string: "surrexi://mira/nuova"))
    default:
      ZStack {
        Circle().fill(Color.white.opacity(0.2))
        Image(systemName: "mic.fill").font(.system(size: 18, weight: .semibold))
      }
      .widgetURL(URL(string: "surrexi://mira/voce"))
    }
  }

  @ViewBuilder private func sfondo<V: View>(_ v: V) -> some View {
    let tinto = v.foregroundColor(.white)
    if #available(iOSApplicationExtension 17.0, *) {
      tinto.containerBackground(for: .widget) {
        if isAccessorio { Color.clear } else { violaMira }
      }
    } else if isAccessorio {
      tinto
    } else {
      tinto.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).background(violaMira)
    }
  }

  private var isAccessorio: Bool {
    famiglia != .systemSmall && famiglia != .systemMedium
  }
}

private func famiglieMira() -> [WidgetFamily] {
  if #available(iOSApplicationExtension 16.0, *) {
    return [.systemSmall, .systemMedium, .accessoryCircular]
  }
  return [.systemSmall, .systemMedium]
}

@main
struct MiraWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "MiraWidget", provider: FornitoreMira()) { voce in
      VistaMira(voce: voce)
    }
    .configurationDisplayName("Mira")
    .description("Nuova chat, parla o fai una foto a Mira con un tocco.")
    .supportedFamilies(famiglieMira())
  }
}
