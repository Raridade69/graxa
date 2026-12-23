// Oficina do Graxa: app para iPhone. O jogo vem dentro do app e funciona sem internet.
import UIKit
import WebKit
import AVFoundation
import CoreHaptics
import CommonCrypto

let site = URL(string: "https://raridade69.github.io/graxa/index.html")!

func deviceFolder() -> URL {
    let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}
let bundled = Bundle.main.url(forResource: "index", withExtension: "html")!
let newer = deviceFolder().appendingPathComponent("novo.html")

/// Entrega o jogo ao WebView a partir de um arquivo local.
final class Local: NSObject, WKURLSchemeHandler {
    func webView(_ w: WKWebView, start t: WKURLSchemeTask) {
        guard let u = t.request.url else { return }
        let ok = u.path == "/" || u.path == "/index.html"
        let file = FileManager.default.fileExists(atPath: newer.path) ? newer : bundled
        guard ok, let d = try? Data(contentsOf: file) else {
            t.didReceive(HTTPURLResponse(url: u, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!)
            t.didFinish(); return
        }
        t.didReceive(HTTPURLResponse(url: u, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/html; charset=utf-8", "Content-Length": "\(d.count)"])!)
        t.didReceive(d); t.didFinish()
    }
    func webView(_ w: WKWebView, stop t: WKURLSchemeTask) {}
}

/// Vibração de verdade: toques curtos e secos na zebra, longos e graves na terra e nas batidas.
final class Buzz {
    private var engine: CHHapticEngine?
    private var last: CHHapticPatternPlayer?
    init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.playsHapticsOnly = true
        engine?.isAutoShutdownEnabled = true
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
    }
    func stop() { try? last?.stop(atTime: 0) }
    func play(_ p: [Double], cut: Bool) {
        guard let e = engine else { return }
        if cut { stop() }
        var ev: [CHHapticEvent] = [], t = 0.0
        for (i, ms) in p.prefix(120).enumerated() {
            let d = max(0, min(ms, 2000)) / 1000
            if i % 2 == 0 && d > 0.002 {
                let short = d <= 0.022
                let I = CHHapticEventParameter(parameterID: .hapticIntensity, value: short ? 0.75 : 1)
                let S = CHHapticEventParameter(parameterID: .hapticSharpness, value: short ? 0.8 : 0.2)
                ev.append(short ? CHHapticEvent(eventType: .hapticTransient, parameters: [I, S], relativeTime: t)
                                : CHHapticEvent(eventType: .hapticContinuous, parameters: [I, S], relativeTime: t, duration: d))
            }
            t += d
        }
        guard !ev.isEmpty, let pat = try? CHHapticPattern(events: ev, parameters: []) else { return }
        do { try e.start(); let q = try e.makePlayer(with: pat); try q.start(atTime: 0); last = q } catch {}
    }
}

final class Game: UIViewController, WKScriptMessageHandler, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private let buzz = Buzz()
    private var web: WKWebView!
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { false }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.114, green: 0.125, blue: 0.137, alpha: 1)
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(Local(), forURLScheme: "graxa")
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.userContentController.add(self, name: "vib")
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "dono")
        web = WKWebView(frame: view.bounds, configuration: c)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.isScrollEnabled = false
        web.isOpaque = false
        web.backgroundColor = view.backgroundColor
        web.navigationDelegate = self
        view.addSubview(web)
        web.load(URLRequest(url: URL(string: "graxa://app/index.html")!))
        update()
    }
    // o app só abre o próprio jogo
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(a.request.url?.scheme == "graxa" ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let b = m.body as? [String: Any] else { return }
        let p = (b["p"] as? [NSNumber])?.map { $0.doubleValue } ?? []
        if p.isEmpty || p == [0] { buzz.stop() } else { buzz.play(p, cut: (b["f"] as? Bool) ?? false) }
    }
    // conta pesada do código do dono (PBKDF2), feita fora da página
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let b = m.body as? [String: String], let c = b["c"], let s = b["s"], c.count <= 32 else { replyHandler(nil, "x"); return }
        DispatchQueue.global(qos: .userInitiated).async {
            var out = [UInt8](repeating: 0, count: 32); let salt = [UInt8](s.utf8)
            _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), c, c.utf8.count, salt, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200000, &out, 32)
            let hex = out.map { String(format: "%02x", $0) }.joined()
            DispatchQueue.main.async { replyHandler(hex, nil) }
        }
    }
    // baixa a versão nova do jogo; ela entra na próxima vez que o app abrir
    private func update() {
        var r = URLRequest(url: site); r.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: r) { d, resp, _ in
            guard let d = d, (resp as? HTTPURLResponse)?.statusCode == 200, resp?.url?.host == site.host, d.count > 400_000,
                  let s = String(data: d, encoding: .utf8), s.contains("<title>Oficina do Graxa</title>"),
                  s.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("</html>") else { return }
            try? d.write(to: newer, options: .atomic)
        }.resume()
    }
}

final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // se instalou um app mais novo, descarta o jogo baixado pelo antigo
        let v = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0", d = UserDefaults.standard
        if d.string(forKey: "build") != v { try? FileManager.default.removeItem(at: newer); d.set(v, forKey: "build") }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        a.isIdleTimerDisabled = true
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = Game()
        window?.makeKeyAndVisible()
        return true
    }
}
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(App.self))
// v2
