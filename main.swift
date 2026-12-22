// Jasność monitora: monitor zewnętrzny podąża za jasnością ekranu Maca (DDC/CI).
import AppKit
import IOKit
import ColorSync

@_silgen_name("IOAVServiceCreateWithService") func AVCreate(_ a: CFAllocator?, _ s: io_service_t) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOAVServiceReadI2C") func AVRead(_ s: CFTypeRef, _ chip: UInt32, _ off: UInt32, _ b: UnsafeMutableRawPointer, _ n: UInt32) -> IOReturn
@_silgen_name("IOAVServiceWriteI2C") func AVWrite(_ s: CFTypeRef, _ chip: UInt32, _ off: UInt32, _ b: UnsafeMutableRawPointer, _ n: UInt32) -> IOReturn
@_silgen_name("DisplayServicesGetLinearBrightness") func DSLinear(_ d: UInt32, _ b: UnsafeMutablePointer<Float>) -> Int32

struct Monitor: Equatable { let id: CGDirectDisplayID, vendor: UInt32, model: UInt32
  /// Presety kolorów i profile są zmierzone dla Lenovo T24i-10. Inne modele mają inne kody, więc tam ich nie ruszamy.
  var znany: Bool { vendor == 0x30AE && model == 0x61CE }
  var klucz: String { "poczatkowe-\(vendor)-\(model)" }
}

enum VCP { static let jasnosc: UInt8 = 0x10, kontrast: UInt8 = 0x12, preset: UInt8 = 0x14, r: UInt8 = 0x16, g: UInt8 = 0x18, b: UInt8 = 0x1A }

struct Kolor { let nazwa: String; let preset: Int; let rgb: [Int]? }
// Preset 1 (sRGB) blokuje w tym monitorze jasność, dlatego go tu nie ma.
let kolory = [
  Kolor(nazwa: "Neutralne (6500 K)", preset: 5, rgb: nil),
  Kolor(nazwa: "Cieplejsze (jak True Tone)", preset: 11, rgb: [100, 93, 82]),
  Kolor(nazwa: "Bardzo ciepłe (wieczór)", preset: 11, rgb: [100, 86, 68]),
]

func ekrany() -> [CGDirectDisplayID] {
  var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
  CGGetOnlineDisplayList(16, &ids, &n)
  return Array(ids[0..<Int(n)])
}

/// Komunikacja z monitorem. Używać tylko z jednej kolejki.
final class DDC {
  private var av: CFTypeRef?
  private var maks = 100 // zakres jasności monitora, nie każdy ma 0–100
  func rozlacz() { av = nil }

  func polacz(_ m: Monitor) -> Bool {
    if av != nil { return true }
    var it: io_iterator_t = 0
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &it)
    defer { IOObjectRelease(it) }
    while case let s = IOIteratorNext(it), s != 0 {
      defer { IOObjectRelease(s) }
      guard IORegistryEntryCreateCFProperty(s, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String == "External",
            let a = AVCreate(nil, s)?.takeRetainedValue() else { continue }
      var e = [UInt8](repeating: 0, count: 128)
      guard AVRead(a, 0x50, 0, &e, 128) == 0 else { continue }
      if UInt32(e[8]) << 8 | UInt32(e[9]) == m.vendor, UInt32(e[11]) << 8 | UInt32(e[10]) == m.model { av = a; maks = 100; return true }
    }
    return false
  }

  private func wyslij(_ tresc: [UInt8]) -> Bool {
    guard let av else { return false }
    var p = [UInt8(0x80 | tresc.count)] + tresc
    p.append(p.reduce(0x6E ^ 0x51, ^))
    let ok = AVWrite(av, 0x37, 0x51, &p, UInt32(p.count)) == 0
    usleep(55_000) // DDC/CI wymaga przerwy między komendami
    return ok
  }

  func czytaj(_ c: UInt8) -> Int? {
    for _ in 0..<5 {
      guard wyslij([0x01, c]), let av else { return nil }
      var b = [UInt8](repeating: 0, count: 11)
      _ = AVRead(av, 0x37, 0, &b, 11)
      usleep(55_000)
      if b[2] == 2, b[4] == c, b[0..<10].reduce(0x50, ^) == b[10] {
        if c == VCP.jasnosc { maks = max(1, Int(b[6]) << 8 | Int(b[7])) }
        return b[3] == 0 ? Int(b[8]) << 8 | Int(b[9]) : nil
      }
    }
    return nil
  }

  @discardableResult func zapisz(_ c: UInt8, _ v: Int) -> Bool { wyslij([0x03, c, UInt8(v >> 8), UInt8(v & 255)]) }

  /// Zapis z odczytem kontrolnym; pomija komendę, gdy wartość już się zgadza.
  @discardableResult func ustaw(_ c: UInt8, _ v: Int, czekaj: UInt32 = 100_000) -> Bool {
    for _ in 0..<3 { if czytaj(c) == v { return true }; zapisz(c, v); usleep(czekaj) }
    return czytaj(c) == v
  }

  // Jasność w procentach
  func jasnosc() -> Int? { czytaj(VCP.jasnosc).map { Int((Double($0) * 100 / Double(maks)).rounded()) } }
  private func surowa(_ p: Int) -> Int { Int((Double(p) * Double(maks) / 100).rounded()) }
  func zapiszJasnosc(_ p: Int) -> Bool { zapisz(VCP.jasnosc, surowa(p)) }
  @discardableResult func ustawJasnosc(_ p: Int) -> Bool { ustaw(VCP.jasnosc, surowa(p)) }

  func ustawKolor(_ k: Kolor) {
    ustaw(VCP.preset, k.preset, czekaj: 700_000)
    if let rgb = k.rgb { for (c, v) in zip([VCP.r, VCP.g, VCP.b], rgb) { ustaw(c, v) } }
  }
}

extension DDC {
  /// Zapamiętuje ustawienia monitora sprzed pierwszej zmiany (osobno dla każdego modelu).
  func zapamietaj(_ m: Monitor) {
    let u = UserDefaults.standard
    guard u.dictionary(forKey: m.klucz) == nil, let j = jasnosc() else { return }
    var d = ["jasnosc": j]
    if m.znany { for (k, c) in [("kontrast", VCP.kontrast), ("preset", VCP.preset)] { d[k] = czytaj(c) } }
    u.set(d, forKey: m.klucz)
  }
  /// Najpierw wartości, na końcu preset, bo sRGB blokuje dalsze zmiany.
  func przywroc(_ m: Monitor) {
    guard let d = UserDefaults.standard.dictionary(forKey: m.klucz) as? [String: Int] else { return }
    if m.znany { ustawKolor(Kolor(nazwa: "", preset: 11, rgb: [100, 100, 100])) }
    if let j = d["jasnosc"] { ustawJasnosc(j) }
    if m.znany, let k = d["kontrast"] { ustaw(VCP.kontrast, k) }
    if m.znany, let p = d["preset"] { ustaw(VCP.preset, p, czekaj: 700_000) }
  }
}

/// Podświetlenie Maca w nitach. True Tone przyciemnia biel, więc system podbija podświetlenie (IOMFBBrightnessLevel).
/// Na Lenovo macOS nakłada tę samą korektę bieli, dlatego porównujemy podświetlenia, a nie samą biel.
/// Górny limit 1,3x: przy filmach HDR podświetlenie Maca rośnie, choć zwykła biel nie.
func nityMaca() -> Double? {
  guard let d = ekrany().first(where: { CGDisplayIsBuiltin($0) != 0 }), CGDisplayIsAsleep(d) == 0 else { return nil }
  var l: Float = -1
  guard DSLinear(d, &l) == 0, l >= 0 else { return nil }
  let biel = Double(l) * 500
  var it: io_iterator_t = 0, podsw = biel
  IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"), &it)
  defer { IOObjectRelease(it) }
  while case let s = IOIteratorNext(it), s != 0 {
    defer { IOObjectRelease(s) }
    func w(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, nil, 0)?.takeRetainedValue() }
    if w("external") as? Bool != true, let n = w("IOMFBBrightnessLevel") as? NSNumber { podsw = n.doubleValue / 65536 }
  }
  return min(max(podsw, biel), biel * 1.3)
}

/// Monitor: 250 nitów przy 100% (typowy biurowy), ok. 45 przy 0% (szacunek). Poniżej resztę przyciemnia tabela gamma.
/// Inny monitor: `defaults write io.github.hruszka.jasnoscmonitora monMax -float 350` i restart apki.
let monMin = nity("monMin", 45), monMax = max(monMin + 1, nity("monMax", 250))
func nity(_ k: String, _ d: Double) -> Double { let v = UserDefaults.standard.double(forKey: k); return v > 0 ? v : d }
func podzial(_ nity: Double) -> (procent: Int, sciemnienie: Double) {
  (max(0, min(100, Int(((nity - monMin) / (monMax - monMin) * 100).rounded()))), max(0.15, min(1, nity / monMin)))
}

struct Obraz { let nazwa: String; let profil: String; let glebia: Double }
let obrazy = [
  Obraz(nazwa: "OLED (głębsza czerń, żywszy obraz)", profil: "T24i-10-OLED", glebia: 0.25),
  Obraz(nazwa: "Wierny (do montażu i kolorów)", profil: "T24i-10-jak-Mac", glebia: 0),
]

/// Zewnętrzne monitory, znany model pierwszy.
func monitory() -> [Monitor] {
  let m = ekrany().filter { CGDisplayIsBuiltin($0) == 0 }.map { Monitor(id: $0, vendor: CGDisplayVendorNumber($0), model: CGDisplayModelNumber($0)) }
  return m.filter(\.znany) + m.filter { !$0.znany }
}

/// Krzywa S w tabeli gamma ekranu. Znika sama po zamknięciu apki.
func tabela(glebia: Double, sciemnienie: Double) -> [Float] {
  (0..<256).map { let x = Double($0) / 255; return Float(pow(sciemnienie, 1 / 2.2) * (x - glebia * sin(2 * .pi * x) / (2 * .pi))) }
}
func ustawTabele(_ d: CGDirectDisplayID, _ t: [Float]) {
  var r = [Float](repeating: 0, count: 256), g = r, b = r, n: UInt32 = 0
  CGGetDisplayTransferByTable(d, 256, &r, &g, &b, &n)
  if n == 256, zip(r, t).allSatisfy({ abs($0 - $1) < 0.004 }), zip(b, t).allSatisfy({ abs($0 - $1) < 0.004 }) { return }
  CGSetDisplayTransferByTable(d, 256, t, t, t)
}

/// nil = profil systemowy
@discardableResult func ustawProfil(_ nazwa: String?) -> Bool {
  guard let d = monitory().first, d.znany, let u = CGDisplayCreateUUIDFromDisplayID(d.id)?.takeRetainedValue() else { return false }
  var v: Any = NSNull()
  if let nazwa { v = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/ColorSync/Profiles/\(nazwa).icc") as NSURL }
  let k = kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String, z = kColorSyncProfileUserScope.takeUnretainedValue() as String
  return ColorSyncDeviceSetCustomProfiles(kColorSyncDisplayDeviceClass.takeUnretainedValue(), u, [k: v, z: kCFPreferencesCurrentUser] as CFDictionary)
}

final class Sterownik {
  private let q = DispatchQueue(label: "ddc", qos: .utility)
  private let ddc = DDC()
  private var timer: DispatchSourceTimer?
  private var biezaca: Int?      // co teraz ma monitor
  private var zMaca = 130.0      // ostatnie podświetlenie Maca w nitach
  private var spi = false
  private var lista: [Monitor] = [], ekran: Monitor?, wbudowany: CGDirectDisplayID?
  private var porazki = 0, czekaj = 0 // monitor bez DDC: próbuj coraz rzadziej
  private var ostLin: Float = -2, tik = 0, zywo = 4   // zywo: ile kroków liczyć w pełni po zmianie
  private var auto: Bool, korekta: Int, reczna: Int, kolor: Int, obraz: Int
  var stan: (String, Int?) -> Void = { _, _ in }
  var podlaczony: (Monitor?) -> Void = { _ in }

  init() {
    let u = UserDefaults.standard
    u.register(defaults: ["auto": true, "korekta": 0, "reczna": 40, "kolor": 0, "obraz": 0])
    auto = u.bool(forKey: "auto"); korekta = u.integer(forKey: "korekta"); reczna = u.integer(forKey: "reczna")
    kolor = max(-1, min(kolory.count - 1, u.integer(forKey: "kolor")))
    obraz = max(-1, min(obrazy.count - 1, u.integer(forKey: "obraz")))
  }

  /// Wołać przy starcie i po każdej zmianie ekranów. Bez monitora zegar nie chodzi, apka śpi.
  func sprawdzEkrany() {
    q.async {
      let nowa = monitory()
      self.wbudowany = ekrany().first { CGDisplayIsBuiltin($0) != 0 }
      if nowa != self.lista { self.lista = nowa; self.ekran = nowa.first; self.zapomnij() }
      self.porazki = 0; self.czekaj = 0; self.zywo = 4; self.przelaczZegar()
      if self.ekran == nil { self.stan("Monitor niepodłączony", nil) }
      let e = self.ekran
      DispatchQueue.main.async { self.podlaczony(e) }
    }
  }
  /// Kilka monitorów: gdy ten nie odpowiada, spróbuj następnego.
  private func nieOdpowiada() {
    zapomnij(); porazki += 1; czekaj = min(20, porazki)
    stan("Monitor nie odpowiada (DDC/CI)", nil)
    if porazki % 3 == 0, lista.count > 1, let e = ekran, let i = lista.firstIndex(of: e) {
      let n = lista[(i + 1) % lista.count]; ekran = n
      DispatchQueue.main.async { self.podlaczony(n) }
    }
  }
  private func przelaczZegar() {
    if spi || ekran == nil { timer?.cancel(); timer = nil; return }
    if timer != nil { return }
    let t = DispatchSource.makeTimerSource(queue: q)
    t.schedule(deadline: .now(), repeating: .milliseconds(500), leeway: .milliseconds(200))
    t.setEventHandler { [weak self] in self?.krok() }
    t.resume(); timer = t
  }

  func ustaw(auto a: Bool? = nil, korekta k: Int? = nil, reczna r: Int? = nil) {
    q.async { if let a { self.auto = a }; if let k { self.korekta = k }; if let r { self.reczna = r }; self.zywo = 4 }
  }
  func ustaw(kolor k: Int) { q.async { self.kolor = k; self.zywo = 4; if self.biezaca != nil, k >= 0, self.ekran?.znany == true { self.ddc.ustawKolor(kolory[k]); self.biezaca = self.ddc.jasnosc() } } }
  func ustaw(obraz o: Int) { q.async { self.obraz = o; self.zywo = 4; ustawProfil(obrazy[o].profil) } }
  func uspij(_ s: Bool) { q.async { self.spi = s; self.zapomnij(); self.przelaczZegar() } }
  func przywroc() {
    q.async {
      self.auto = false; self.kolor = -1; self.obraz = -1
      CGDisplayRestoreColorSyncSettings(); ustawProfil(nil)
      guard let e = self.ekran, self.ddc.polacz(e) else { return }
      self.ddc.przywroc(e)
      self.biezaca = self.ddc.jasnosc()
      if let b = self.biezaca { self.reczna = b; UserDefaults.standard.set(b, forKey: "reczna") }
    }
  }

  private func zapomnij() { ddc.rozlacz(); biezaca = nil }

  private func krok() {
    guard !spi, let ekran else { return }
    if czekaj > 0 { czekaj -= 1; return }
    // Tani krok: jeden odczyt jasności. Pełny po zmianie i kontrolnie co 5 s.
    var l: Float = -1
    if let w = wbudowany { _ = DSLinear(w, &l) }
    tik += 1
    if l != ostLin { ostLin = l; zywo = 4 }
    if biezaca != nil, zywo == 0, tik % 10 != 0 { return }
    zywo = max(0, zywo - 1)
    if biezaca == nil {
      guard ddc.polacz(ekran), ddc.jasnosc() != nil else { nieOdpowiada(); return }
      ddc.zapamietaj(ekran)
      if kolor >= 0, ekran.znany { ddc.ustawKolor(kolory[kolor]) }
      if obraz >= 0, ekran.znany { ustawProfil(obrazy[obraz].profil) }
      biezaca = ddc.jasnosc()
      if biezaca == nil { nieOdpowiada(); return }
      porazki = 0
    }
    // Klapa zamknięta: nityMaca() == nil, zostaje ostatnia wartość.
    if auto, let m = nityMaca(), abs(m / zMaca - 1) > 0.025 { zMaca = m }
    // Suwak: +/-50 = dwa razy jaśniej/ciemniej niż Mac.
    let p = auto ? podzial(zMaca * pow(2, Double(korekta) / 50)) : (procent: reczna, sciemnienie: 1)
    let cel = p.procent
    if obraz >= 0 || auto { ustawTabele(ekran.id, tabela(glebia: obraz >= 0 ? obrazy[obraz].glebia : 0, sciemnienie: p.sciemnienie)) }
    if let b = biezaca, b != cel { przejdz(z: b, do: cel) }
    stan("Jasność monitora: \(biezaca.map(String.init) ?? "?")%" + (auto ? "" : " (ręcznie)"), biezaca)
  }

  /// Płynne przejście w kilku krokach, na końcu odczyt kontrolny.
  private func przejdz(z: Int, do cel: Int) {
    var b = z
    while b != cel {
      let d = cel - b, k = max(3, abs(d) / 4)
      b = abs(d) <= k ? cel : b + (d > 0 ? k : -k)
      if !ddc.zapiszJasnosc(b) { zapomnij(); return }
    }
    if ddc.ustawJasnosc(cel) { biezaca = cel } else { zapomnij() }
  }
}

final class Apka: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let ster = Sterownik(), u = UserDefaults.standard
  private let ikona = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let info = NSMenuItem(title: "Łączę…", action: nil, keyEquivalent: "")
  private let autoPoz = NSMenuItem(title: "Automatycznie jak Mac", action: #selector(przelaczAuto), keyEquivalent: "")
  private let opis = NSTextField(labelWithString: ""), suwak = NSSlider(value: 0, minValue: -50, maxValue: 50, target: nil, action: nil)
  private var kolorPoz: [NSMenuItem] = [], obrazPoz: [NSMenuItem] = []
  private var ostatnia: Int?
  private let ramka = Ramka(), ramkaPoz = NSMenuItem(title: "Włączona", action: #selector(przelaczRamke), keyEquivalent: "")

  func applicationDidFinishLaunching(_ n: Notification) {
    ikona.button?.image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: "Jasność monitora")
    let m = NSMenu(); m.autoenablesItems = false; info.isEnabled = false
    m.addItem(info); m.addItem(.separator())
    autoPoz.target = self; m.addItem(autoPoz)
    let w = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 48))
    opis.frame = NSRect(x: 14, y: 27, width: 222, height: 16); opis.font = .menuFont(ofSize: 11); opis.textColor = .secondaryLabelColor
    suwak.frame = NSRect(x: 14, y: 4, width: 222, height: 22); suwak.target = self; suwak.action = #selector(przesun)
    w.addSubview(opis); w.addSubview(suwak)
    let sp = NSMenuItem(); sp.view = w; m.addItem(sp); m.addItem(.separator())
    for (i, o) in obrazy.enumerated() {
      let p = NSMenuItem(title: o.nazwa, action: #selector(wybierzObraz(_:)), keyEquivalent: ""); p.target = self; p.tag = i
      m.addItem(p); obrazPoz.append(p)
    }
    let nag = NSMenuItem(title: "Kolory", action: nil, keyEquivalent: ""); let pod = NSMenu()
    for (i, k) in kolory.enumerated() {
      let p = NSMenuItem(title: k.nazwa, action: #selector(wybierzKolor(_:)), keyEquivalent: ""); p.target = self; p.tag = i
      pod.addItem(p); kolorPoz.append(p)
    }
    nag.submenu = pod; m.addItem(nag); let kolorMenu = nag; m.addItem(.separator())
    let rn = NSMenuItem(title: "Ramka Claude", action: nil, keyEquivalent: ""), rm = NSMenu(); rm.autoenablesItems = false
    ramkaPoz.target = self; rm.addItem(ramkaPoz); rm.addItem(.separator())
    for (i, x) in sygnaly.enumerated() { let p = NSMenuItem(title: x.nazwa, action: #selector(probaRamki(_:)), keyEquivalent: ""); p.target = self; p.tag = i; rm.addItem(p) }
    rm.addItem(.separator()); let zg = NSMenuItem(title: "Zgaś teraz", action: #selector(zgasRamke), keyEquivalent: ""); zg.target = self; rm.addItem(zg)
    rn.submenu = rm; m.addItem(rn); m.addItem(.separator())
    u.register(defaults: ["ramka": true]); ramka.wlaczona = u.bool(forKey: "ramka"); ramka.start()
    let r = NSMenuItem(title: "Przywróć ustawienia monitora", action: #selector(przywroc), keyEquivalent: ""); r.target = self; m.addItem(r)
    m.addItem(NSMenuItem(title: "Zakończ", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    ikona.menu = m; odswiez()

    ster.stan = { [weak self] s, j in DispatchQueue.main.async { if let j { self?.ostatnia = j }; if self?.info.title != s { self?.info.title = s } } }
    let c = NSWorkspace.shared.notificationCenter
    for x in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] { c.addObserver(forName: x, object: nil, queue: .main) { [ster] _ in ster.uspij(true) } }
    for x in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] { c.addObserver(forName: x, object: nil, queue: .main) { [ster] _ in ster.uspij(false); ster.sprawdzEkrany() } }
    NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [ster] _ in ster.sprawdzEkrany() }
    ster.podlaczony = { [ikona] e in ikona.isVisible = e != nil; kolorMenu.isHidden = e?.znany != true }
    ster.sprawdzEkrany()
  }

  @objc private func przelaczRamke() { let w = !u.bool(forKey: "ramka"); u.set(w, forKey: "ramka"); ramka.wlaczona = w; odswiez() }
  @objc private func probaRamki(_ p: NSMenuItem) { ramka.pokaz(sygnaly[p.tag]) }
  @objc private func zgasRamke() { ramka.wyczysc(); ramka.zgas() }

  private func odswiez() {
    ramkaPoz.state = u.bool(forKey: "ramka") ? .on : .off
    let a = u.bool(forKey: "auto"); autoPoz.state = a ? .on : .off
    suwak.minValue = a ? -50 : 0; suwak.maxValue = a ? 50 : 100
    suwak.integerValue = u.integer(forKey: a ? "korekta" : "reczna")
    opis.stringValue = a ? "Ciemniej  ←  względem Maca  →  jaśniej" : "Jasność monitora"
    for p in obrazPoz { p.state = p.tag == u.integer(forKey: "obraz") ? .on : .off }
    for p in kolorPoz { p.state = p.tag == u.integer(forKey: "kolor") ? .on : .off }
  }
  @objc private func przelaczAuto() { let a = !u.bool(forKey: "auto"); u.set(a, forKey: "auto")
    if a { odblokuj() } else if let o = ostatnia { u.set(o, forKey: "reczna") } // ręcznie zaczyna od obecnej jasności
    ster.ustaw(auto: a, reczna: u.integer(forKey: "reczna")); odswiez() }
  /// Tryb sRGB (po „Przywróć”) blokuje jasność, więc przed regulacją wróć do sterowalnego presetu.
  private func odblokuj() { if u.integer(forKey: "kolor") < 0 { u.set(0, forKey: "kolor"); ster.ustaw(kolor: 0); odswiez() } }
  @objc private func przesun() {
    let v = suwak.integerValue; odblokuj()
    if u.bool(forKey: "auto") { u.set(v, forKey: "korekta"); ster.ustaw(korekta: v) } else { u.set(v, forKey: "reczna"); ster.ustaw(reczna: v) }
  }
  @objc private func wybierzKolor(_ p: NSMenuItem) { u.set(p.tag, forKey: "kolor"); ster.ustaw(kolor: p.tag); odswiez() }
  @objc private func wybierzObraz(_ p: NSMenuItem) { u.set(p.tag, forKey: "obraz"); ster.ustaw(obraz: p.tag); odswiez() }
  @objc private func przywroc() { u.set(-1, forKey: "obraz");  u.set(false, forKey: "auto"); u.set(-1, forKey: "kolor"); ster.przywroc(); odswiez() }
}

// Diagnostyka z terminala: --stan | --ustaw <kod hex> <wartość> | --przywroc | --profil <nazwa|systemowy>
let arg = CommandLine.arguments
if arg.count > 1, arg[1].hasPrefix("--") {
  let d = DDC(); guard let mon = monitory().first(where: { d.rozlacz(); return d.polacz($0) && d.jasnosc() != nil }) else { print("Monitor nie odpowiada"); exit(1) }
  switch arg[1] {
  case "--stan":
    let n = nityMaca() ?? -1; print("podświetlenie Maca: \(Int(n)) nitów, cel:", podzial(n))
    for (n, c) in [("jasność", VCP.jasnosc), ("kontrast", VCP.kontrast), ("preset", VCP.preset), ("R", VCP.r), ("G", VCP.g), ("B", VCP.b)] { print(n, d.czytaj(c) ?? -1, terminator: "  ") }
    print()
  case "--ustaw" where arg.count == 4: print(d.ustaw(UInt8(arg[2], radix: 16)!, Int(arg[3])!, czekaj: 300_000) ? "OK" : "nie przyjęto")
  case "--przywroc": d.przywroc(mon); print("OK")
  case "--profil" where arg.count == 3: print(ustawProfil(arg[2] == "systemowy" ? nil : arg[2]) ? "OK" : "błąd")
  default: print("nieznana opcja"); exit(2)
  }
  exit(0)
}
let apka = Apka()
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = apka
NSApplication.shared.run()
