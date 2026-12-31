// Babá de Olho — monitor de bebê local (Mac com o bebê, iPhone com você).
// Vídeo (JPEG) e áudio (PCM 16 kHz) vão direto pelo Wi-Fi via WebSocket. Nada sai da rede local.
import AppKit
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreAudio
import IOKit.ps
import IOKit.pwr_mgt
import Network
import Security
import SwiftUI
import SystemConfiguration

let httpPort: UInt16 = 8420
let wsPort: UInt16 = 8421
/// `--teste` usa imagem e som simulados, sem tocar na câmera. A imagem mostra "TESTE".
let testMode = CommandLine.arguments.contains("--teste")

func log(_ s: String) {
    FileHandle.standardError.write("\(Date().formatted(.iso8601)) \(s)\n".data(using: .utf8)!)
}

// MARK: - Código de acesso

/// Código aleatório e fixo, para o iPhone continuar pareado entre um uso e outro.
func loadAccessCode() -> String {
    if let c = UserDefaults.standard.string(forKey: "codigo"), c.count == 10 { return c }
    let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") // 32 símbolos
    var bytes = [UInt8](repeating: 0, count: 10)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
        fatalError("sem gerador de números aleatórios")
    }
    let code = String(bytes.map { alphabet[Int($0) % 32] })
    UserDefaults.standard.set(code, forKey: "codigo")
    return code
}

// MARK: - Servidor

final class Client {
    let conn: NWConnection
    var authed = false
    var pendingVideo = 0
    var pendingAudio = 0
    var lastSeen = Date()
    init(_ c: NWConnection) { conn = c }
}

final class Server {
    let queue = DispatchQueue(label: "servidor")
    let code: String
    let page: Data
    private var http: NWListener?
    private var ws: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]
    var onClients: ((Int) -> Void)?
    var onProblem: ((String?) -> Void)?

    init(code: String, page: Data) { self.code = code; self.page = page }

    func start() { queue.async { self.startHTTP(); self.startWS() } }

    private func listen(_ params: NWParameters, _ port: UInt16, retry: @escaping () -> Void,
                        accept: @escaping (NWConnection) -> Void) -> NWListener? {
        params.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            l.newConnectionHandler = accept
            l.stateUpdateHandler = { [weak self, weak l] st in
                switch st {
                case .ready: self?.onProblem?(nil)
                case .failed(let e):
                    log("porta \(port) falhou: \(e)")
                    self?.onProblem?("A porta \(port) falhou. Tentando de novo…")
                    l?.cancel()
                    self?.queue.asyncAfter(deadline: .now() + 2, execute: retry)
                default: break
                }
            }
            l.start(queue: queue)
            return l
        } catch {
            log("porta \(port): \(error)")
            onProblem?("Não consegui abrir a porta \(port). Tentando de novo…")
            queue.asyncAfter(deadline: .now() + 2, execute: retry)
            return nil
        }
    }

    // Página do iPhone
    private func startHTTP() {
        http = listen(.tcp, httpPort, retry: { [weak self] in self?.startHTTP() }) { [weak self] c in
            guard let self else { return }
            c.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + 10) { c.cancel() }
            self.readRequest(c, Data())
        }
    }

    private func readRequest(_ c: NWConnection, _ sofar: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] d, _, done, err in
            guard let self, let d, err == nil else { c.cancel(); return }
            let all = sofar + d
            guard all.range(of: Data("\r\n\r\n".utf8)) != nil else {
                if done || all.count > 16384 { c.cancel() } else { self.readRequest(c, all) }
                return
            }
            let line = String(decoding: all.prefix(200), as: UTF8.self).split(separator: "\r\n").first ?? ""
            let ok = line.hasPrefix("GET / ") || line.hasPrefix("GET /?")
            let body = ok ? self.page : Data("Nao encontrado".utf8)
            let head = "HTTP/1.1 \(ok ? "200 OK" : "404 Not Found")\r\n"
                + "Content-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\n"
                + "Cache-Control: no-store\r\nX-Frame-Options: DENY\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
            c.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true,
                   completion: .contentProcessed { _ in c.cancel() })
        }
    }

    // Vídeo, áudio e estado
    private func startWS() {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        let p = NWParameters(tls: nil, tcp: tcp)
        let o = NWProtocolWebSocket.Options()
        o.autoReplyPing = true
        o.maximumMessageSize = 4096
        p.defaultProtocolStack.applicationProtocols.insert(o, at: 0)
        ws = listen(p, wsPort, retry: { [weak self] in self?.startWS() }) { [weak self] c in
            guard let self else { return }
            let cl = Client(c)
            self.clients[ObjectIdentifier(cl)] = cl
            c.stateUpdateHandler = { [weak self, weak cl] st in
                guard let self, let cl else { return }
                switch st {
                case .failed, .cancelled: self.drop(cl)
                default: break
                }
            }
            c.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + 5) { [weak cl] in
                if let cl, !cl.authed { self.drop(cl) }
            }
            self.receive(cl)
        }
    }

    private func receive(_ cl: Client) {
        cl.conn.receiveMessage { [weak self, weak cl] d, ctx, _, err in
            guard let self, let cl else { return }
            let meta = ctx?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if err != nil || meta == nil || meta?.opcode == .close { self.drop(cl); return }
            cl.lastSeen = Date()
            if !cl.authed, let d {
                if String(decoding: d, as: UTF8.self) == self.code {
                    cl.authed = true
                    self.notify()
                    log("iPhone conectado")
                } else {
                    self.send(cl, Data(#"{"erro":"codigo"}"#.utf8), .text) { _ in
                        self.queue.asyncAfter(deadline: .now() + 0.5) { self.drop(cl) }
                    }
                    return
                }
            }
            self.receive(cl)
        }
    }

    private func drop(_ cl: Client) {
        guard clients.removeValue(forKey: ObjectIdentifier(cl)) != nil else { return }
        cl.conn.cancel()
        if cl.authed { log("iPhone desconectado"); notify() }
    }

    private func notify() { onClients?(clients.values.filter(\.authed).count) }

    private func send(_ cl: Client, _ d: Data, _ op: NWProtocolWebSocket.Opcode, done: @escaping (NWError?) -> Void) {
        let ctx = NWConnection.ContentContext(identifier: "m", metadata: [NWProtocolWebSocket.Metadata(opcode: op)])
        cl.conn.send(content: d, contentContext: ctx, isComplete: true, completion: .contentProcessed(done))
    }

    /// Descarta quadros quando o Wi-Fi está lento, para a imagem nunca ficar atrasada.
    func video(_ jpeg: Data) {
        queue.async {
            let msg = Data([1]) + jpeg
            for cl in self.clients.values where cl.authed && cl.pendingVideo < 2 {
                cl.pendingVideo += 1
                self.send(cl, msg, .binary) { [weak cl] _ in cl?.pendingVideo -= 1 }
            }
        }
    }

    func audio(_ pcm: Data) {
        queue.async {
            let msg = Data([2]) + pcm
            for cl in self.clients.values where cl.authed && cl.pendingAudio < 10 {
                cl.pendingAudio += 1
                self.send(cl, msg, .binary) { [weak cl] _ in cl?.pendingAudio -= 1 }
            }
        }
    }

    func status(_ obj: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: obj) else { return }
        queue.async {
            for cl in self.clients.values where cl.authed {
                // A página manda um "oi" a cada 2 s; sem isso, a conexão está morta.
                if Date().timeIntervalSince(cl.lastSeen) > 15 { self.drop(cl); continue }
                self.send(cl, d, .text) { _ in }
            }
        }
    }
}

// MARK: - Câmera e microfone

final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    private(set) var session = AVCaptureSession()
    private let control = DispatchQueue(label: "captura.controle")
    private let videoQ = DispatchQueue(label: "captura.video")
    private let audioQ = DispatchQueue(label: "captura.audio")
    private let ci = CIContext()
    private let lock = NSLock()
    private var _lastVideo = Date.distantPast, _lastAudio = Date.distantPast, _lastSound = Date.distantPast
    private var lastSent = 0.0
    private var pcm = Data()
    private var lastRestart = Date.distantPast
    private var testTimer: DispatchSourceTimer?
    var started = false // só na thread principal
    var onJPEG: ((Data) -> Void)?
    var onPCM: ((Data) -> Void)?
    var onSession: ((AVCaptureSession) -> Void)?

    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    var videoOK: Bool { locked { Date().timeIntervalSince(_lastVideo) < 3 } }
    var audioOK: Bool { locked { Date().timeIntervalSince(_lastAudio) < 3 } }
    /// Falso quando o microfone só entrega zeros (mudo ou sem permissão).
    var soundOK: Bool { locked { Date().timeIntervalSince(_lastSound) < 10 } }

    func start() { control.async { testMode ? self.startTest() : self.build() } }

    /// Chamado a cada segundo: se a câmera ou o microfone pararem, remonta tudo.
    func watchdog() {
        guard !testMode else { return }
        control.async {
            guard !(self.videoOK && self.audioOK), Date().timeIntervalSince(self.lastRestart) > 8 else { return }
            log("captura parada (vídeo \(self.videoOK), áudio \(self.audioOK)); reiniciando")
            self.build()
        }
    }

    private static func camera() -> AVCaptureDevice? {
        // Só a câmera do próprio Mac: a do iPhone (Continuidade) poderia ser escolhida e sumir.
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified)
            .devices.first
    }

    private static func microphone() -> AVCaptureDevice? {
        let all = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
        return all.first { $0.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn) } ?? AVCaptureDevice.default(for: .audio)
    }

    private func build() {
        lastRestart = Date()
        if session.isRunning { session.stopRunning() }
        let s = AVCaptureSession()
        s.beginConfiguration()
        if s.canSetSessionPreset(.hd1280x720) { s.sessionPreset = .hd1280x720 }
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized, let d = Self.camera(),
           let i = try? AVCaptureDeviceInput(device: d), s.canAddInput(i) {
            s.addInput(i)
            let o = AVCaptureVideoDataOutput()
            o.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            o.alwaysDiscardsLateVideoFrames = true
            o.setSampleBufferDelegate(self, queue: videoQ)
            if s.canAddOutput(o) { s.addOutput(o) }
        }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, let d = Self.microphone(),
           let i = try? AVCaptureDeviceInput(device: d), s.canAddInput(i) {
            s.addInput(i)
            let o = AVCaptureAudioDataOutput()
            o.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
                               AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                               AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
            o.setSampleBufferDelegate(self, queue: audioQ)
            if s.canAddOutput(o) { s.addOutput(o) }
        }
        s.commitConfiguration()
        session = s
        s.startRunning()
        onSession?(s)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output is AVCaptureVideoDataOutput {
            guard let px = CMSampleBufferGetImageBuffer(sb) else { return }
            emitVideo(CIImage(cvPixelBuffer: px))
        } else {
            guard let b = CMSampleBufferGetDataBuffer(sb) else { return }
            var d = Data(count: CMBlockBufferGetDataLength(b))
            let n = d.count
            guard n > 0 else { return }
            let st = d.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }
            if st == kCMBlockBufferNoErr { emitAudio(d) }
        }
    }

    private func emitVideo(_ img: CIImage) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSent >= 0.095 else { return } // ~10 quadros por segundo
        lastSent = now
        let q = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let j = ci.jpegRepresentation(of: img, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [q: 0.6]) else { return }
        locked { _lastVideo = Date() }
        onJPEG?(j)
    }

    private func emitAudio(_ d: Data) {
        locked {
            _lastAudio = Date()
            if d.contains(where: { $0 != 0 }) { _lastSound = Date() }
        }
        pcm.append(d)
        while pcm.count >= 3200 { // 100 ms
            onPCM?(Data(pcm.prefix(3200)))
            pcm = Data(pcm.dropFirst(3200))
        }
    }

    private func startTest() {
        let t = DispatchSource.makeTimerSource(queue: videoQ)
        t.schedule(deadline: .now(), repeating: 0.1)
        var n = 0, phase = 0.0
        t.setEventHandler { [weak self] in
            guard let self else { return }
            n += 1
            let f = CIFilter.textImageGenerator()
            f.text = "TESTE \(n)"; f.fontSize = 120
            let bg = CIImage(color: CIColor(red: 0.1, green: 0.2, blue: 0.35)).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 720))
            self.emitVideo(f.outputImage!.transformed(by: .init(translationX: 300, y: 300)).composited(over: bg))
            var a = Data(capacity: 3200)
            for _ in 0..<1600 {
                phase += 2 * .pi * 300 / 16000
                withUnsafeBytes(of: Int16(sin(phase) * 1500).littleEndian) { a.append(contentsOf: $0) }
            }
            self.emitAudio(a)
        }
        t.resume()
        testTimer = t
    }
}

// MARK: - Energia

final class Power {
    private var ids: [IOPMAssertionID] = []
    private var activity: NSObjectProtocol?
    private(set) var held = false

    func hold() {
        // Impede repouso do sistema e da tela, e o "App Nap", enquanto o app estiver aberto.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .idleDisplaySleepDisabled, .suddenTerminationDisabled,
                      .automaticTerminationDisabled, .latencyCritical], reason: "Monitorando o bebê")
        held = true
        for t in [kIOPMAssertPreventUserIdleSystemSleep, kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertionTypePreventSystemSleep] {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(t as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "Babá de Olho monitorando" as CFString, &id) == kIOReturnSuccess {
                ids.append(id)
            } else { held = false }
        }
    }

    /// (na tomada, porcentagem)
    static func battery() -> (Bool, Int) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (true, 100) }
        for s in list {
            if let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any],
               d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType {
                return (d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, d[kIOPSCurrentCapacityKey] as? Int ?? 0)
            }
        }
        return (true, 100)
    }
}

// MARK: - Estado e janela

final class Model: ObservableObject {
    @Published var clients = 0
    @Published var videoOK = false
    @Published var audioOK = false
    @Published var plugged = true
    @Published var battery = 100
    @Published var problem: String?
    @Published var denied = false
    @Published var awake = false
    @Published var session: AVCaptureSession?
    let code = loadAccessCode()
    let power = Power()
    let capture = Capture()
    let server: Server
    private var timer: Timer?

    init() {
        guard let u = Bundle.main.url(forResource: "pagina", withExtension: "html"), let page = try? Data(contentsOf: u) else {
            fatalError("pagina.html não encontrada no app")
        }
        server = Server(code: code, page: page)
        server.onClients = { n in DispatchQueue.main.async { self.clients = n } }
        server.onProblem = { p in DispatchQueue.main.async { self.problem = p } }
        capture.onJPEG = { [server] in server.video($0) }
        capture.onPCM = { [server] in server.audio($0) }
        capture.onSession = { s in DispatchQueue.main.async { self.session = s } }
    }

    static var host: String {
        ((SCDynamicStoreCopyLocalHostName(nil) as String?) ?? "localhost") + ".local"
    }
    static var ip: String? {
        var p: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&p) == 0 else { return nil }
        defer { freeifaddrs(p) }
        for i in sequence(first: p!, next: { $0.pointee.ifa_next }) {
            guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET),
                  String(cString: i.pointee.ifa_name).hasPrefix("en") else { continue }
            var b = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(a, socklen_t(a.pointee.sa_len), &b, socklen_t(b.count), nil, 0, NI_NUMERICHOST)
            let s = String(cString: b)
            if !s.hasPrefix("169.254") { return s }
        }
        return nil
    }
    // O código vai depois do "#": o navegador não o envia no pedido HTTP.
    var url: String { "http://\(Self.host):\(httpPort)/#\(code)" }

    func start() {
        power.hold()
        awake = power.held
        server.start()
        if testMode { capture.start() } else {
            AVCaptureDevice.requestAccess(for: .video) { v in
                AVCaptureDevice.requestAccess(for: .audio) { a in
                    DispatchQueue.main.async {
                        self.denied = !(v && a)
                        self.capture.start()
                        self.capture.started = true
                    }
                }
            }
        }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            self.server.status(["dormindo": true]) // o iPhone alarma na hora
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            if self.capture.started { self.capture.start() }
        }
        let t = Timer(timeInterval: 1, repeats: true) { _ in self.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        if capture.started { capture.watchdog() }
        videoOK = capture.videoOK
        audioOK = capture.audioOK && capture.soundOK
        (plugged, battery) = Power.battery()
        server.status(["video": videoOK, "audio": audioOK, "tomada": plugged, "bateria": battery, "teste": testMode])
    }
}

struct Preview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        let l = AVCaptureVideoPreviewLayer(session: session)
        l.videoGravity = .resizeAspect
        v.layer = l
        v.wantsLayer = true
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        if let l = v.layer as? AVCaptureVideoPreviewLayer, l.session !== session { l.session = session }
    }
}

struct Row: View {
    let ok: Bool, text: String
    var body: some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(ok ? .green : .orange)
    }
}

struct Main: View {
    @ObservedObject var m: Model
    var qr: NSImage {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(m.url.utf8)
        let r = NSCIImageRep(ciImage: f.outputImage!.transformed(by: .init(scaleX: 8, y: 8)))
        let i = NSImage(size: r.size); i.addRepresentation(r); return i
    }
    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    Color.black
                    if let s = m.session { Preview(session: s) } else { Text(testMode ? "Modo de teste" : "Aguardando a câmera…").foregroundStyle(.gray) }
                }
                .frame(width: 400, height: 225).clipShape(RoundedRectangle(cornerRadius: 12))
                Row(ok: m.clients > 0, text: m.clients > 0 ? "\(m.clients) aparelho(s) assistindo" : "Nenhum iPhone assistindo")
                Row(ok: m.videoOK, text: m.videoOK ? "Câmera funcionando" : "Câmera sem imagem")
                Row(ok: m.audioOK, text: m.audioOK ? "Microfone funcionando" : "Microfone sem som")
                Row(ok: m.plugged, text: m.plugged ? "Na tomada (\(m.battery)%)" : "Na bateria (\(m.battery)%): ligue na tomada")
                Row(ok: m.awake, text: m.awake ? "Repouso automático bloqueado" : "Não consegui bloquear o repouso")
                if let p = m.problem { Row(ok: false, text: p) }
                if m.denied {
                    Button("Liberar câmera e microfone nos Ajustes…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                    }
                }
            }
            VStack(spacing: 10) {
                Text("Aponte a câmera do iPhone").font(.headline)
                Image(nsImage: qr).interpolation(.none).resizable().frame(width: 220, height: 220)
                    .padding(8).background(.white).clipShape(RoundedRectangle(cornerRadius: 12))
                Text("http://\(Model.host):\(String(httpPort))").textSelection(.enabled).font(.callout)
                if let ip = Model.ip { Text("ou http://\(ip):\(String(httpPort))").textSelection(.enabled).font(.caption).foregroundStyle(.secondary) }
                Text("Código: \(m.code)").textSelection(.enabled).font(.system(.callout, design: .monospaced))
                Text("Não feche a tampa do Mac: isso desliga a câmera.").font(.caption).foregroundStyle(.orange)
            }.frame(width: 260)
        }
        .padding(24).preferredColorScheme(.dark)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    var window: NSWindow!
    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu()
        sub.addItem(withTitle: "Encerrar Babá de Olho", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = sub; menu.addItem(item); NSApp.mainMenu = menu
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .miniaturizable, .closable], backing: .buffered, defer: false)
        window.title = testMode ? "Babá de Olho (TESTE)" : "Babá de Olho"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Main(m: model))
        window.setContentSize(window.contentView!.fittingSize)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        model.start()
    }
    // Fechar a janela não para o monitoramento.
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil); return true
    }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard model.clients > 0 else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "Parar de monitorar o bebê?"
        a.informativeText = "Há um iPhone assistindo. O alarme dele vai tocar."
        a.addButton(withTitle: "Continuar monitorando")
        a.addButton(withTitle: "Parar")
        return a.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
