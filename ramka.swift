// Kolorowa ramka wokół ekranów: co robi Claude. Hook (ramka-hook.sh) zapisuje stan sesji do pliku, apka obserwuje folder.
import AppKit

struct Sygnal { let id: String; let nazwa: String; let kolor: NSColor; let zostaje: Bool }
// Kolejność = ważność, gdy kilka sesji naraz czegoś chce.
let sygnaly = [
  Sygnal(id: "zgoda", nazwa: "Pomarańczowa: czeka na zgodę", kolor: NSColor(srgbRed: 1, green: 0.55, blue: 0, alpha: 1), zostaje: true),
  Sygnal(id: "pytanie", nazwa: "Niebieska: ma pytanie", kolor: NSColor(srgbRed: 0.1, green: 0.55, blue: 1, alpha: 1), zostaje: true),
  Sygnal(id: "blad", nazwa: "Czerwona: przerwał przez błąd", kolor: NSColor(srgbRed: 1, green: 0.15, blue: 0.2, alpha: 1), zostaje: false),
  Sygnal(id: "gotowe", nazwa: "Zielona: skończył", kolor: NSColor(srgbRed: 0.15, green: 0.85, blue: 0.4, alpha: 1), zostaje: false),
]

final class Ramka {
  static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/JasnoscMonitora/claude")
  private var okna: [NSWindow] = [], zrodlo: DispatchSourceFileSystemObject?, teraz: String?, koniec: DispatchWorkItem?
  var wlaczona = true { didSet { if !wlaczona { zgas() } } }
  private let limit = 300.0 // ramka „zostaje” najwyżej 5 minut

  func start() {
    let f = FileManager.default
    try? f.createDirectory(at: Ramka.folder, withIntermediateDirectories: true)
    wyczysc()
    let fd = open(Ramka.folder.path, O_EVTONLY); guard fd >= 0 else { return }
    let z = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
    z.setEventHandler { [weak self] in self?.sprawdz() }
    z.resume(); zrodlo = z
  }

  private func pliki() -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: Ramka.folder, includingPropertiesForKeys: nil)) ?? []).filter { !$0.lastPathComponent.hasPrefix(".") } }
  func wyczysc() { for p in pliki() { try? FileManager.default.removeItem(at: p) } }

  /// Nazwa pliku: <sesja>.<stan>
  private func sprawdz() {
    // Porzucone prośby (np. ubita sesja) nie mogą wracać po limicie.
    for x in pliki() { if let d = (try? FileManager.default.attributesOfItem(atPath: x.path))?[.modificationDate] as? Date, -d.timeIntervalSinceNow > limit - 1 { try? FileManager.default.removeItem(at: x) } }
    let p = pliki(), stany = Set(p.map(\.pathExtension))
    // Krótkie sygnały pokazujemy raz, plik od razu znika.
    for x in p where !(sygnaly.first { $0.id == x.pathExtension }?.zostaje ?? false) { try? FileManager.default.removeItem(at: x) }
    guard wlaczona else { return }
    if let s = sygnaly.first(where: { stany.contains($0.id) }) { if teraz != s.id { pokaz(s) } }
    else if let t = teraz, sygnaly.first(where: { $0.id == t })?.zostaje == true { zgas() }
  }

  func pokaz(_ s: Sygnal) {
    zgas(); teraz = s.id
    for e in NSScreen.screens {
      let o = NSWindow(contentRect: e.frame, styleMask: .borderless, backing: .buffered, defer: false)
      o.isReleasedWhenClosed = false; o.isOpaque = false; o.backgroundColor = .clear; o.hasShadow = false
      o.ignoresMouseEvents = true; o.level = .screenSaver
      o.sharingType = .none // nie nagrywa się na filmach z ekranu
      o.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
      let w = NSView(frame: NSRect(origin: .zero, size: e.frame.size)); w.wantsLayer = true
      let r = w.bounds, g: CGFloat = 3, moc: Float = 0.6
      for (i, (gr, a)) in ([(g, 1.0)] + (1...20).map { (g + CGFloat($0) * 1.5, 0.07) }).enumerated() { // pełna krawędź i płynnie gasnąca poświata
        let l = CALayer(); l.frame = r; l.borderWidth = gr; l.borderColor = s.kolor.withAlphaComponent(a).cgColor; l.zPosition = CGFloat(-i)
        w.layer?.addSublayer(l)
      }
      let m = CABasicAnimation(keyPath: "opacity"); m.fromValue = 0; m.toValue = moc; m.duration = 1.5
      m.autoreverses = true; m.repeatCount = s.zostaje ? 1.5 : 1; /* 1.5 = kończy zapalona, bez skoku */ m.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      w.layer?.opacity = s.zostaje ? moc : 0; w.layer?.add(m, forKey: "miganie")
      o.contentView = w; o.setFrame(e.frame, display: true); o.orderFrontRegardless(); okna.append(o)
    }
    let k = DispatchWorkItem { [weak self] in self?.zgas(); self?.sprawdz() }
    koniec = k; DispatchQueue.main.asyncAfter(deadline: .now() + (s.zostaje ? limit : 3.0), execute: k)
  }
  func zgas() { koniec?.cancel(); koniec = nil; teraz = nil; for o in okna { o.close() }; okna = [] }
}
