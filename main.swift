// Babá de Olho — monitor de bebê local (Mac com o bebê, iPhone, iPad ou outro Mac com você).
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

/// `--teste` usa imagem e som simulados, com portas e código próprios, para não atrapalhar o monitor de verdade.
let testMode = CommandLine.arguments.contains("--teste")
let httpPort: UInt16 = testMode ? 8430 : 8420
let wsPort: UInt16 = httpPort + 1 // a página conta com isso

func log(_ s: String) {
    FileHandle.standardError.write("\(Date().formatted(.iso8601)) \(s)\n".data(using: .utf8)!)
}

// MARK: - Código de acesso

private let codeKey = testMode ? "codigo-teste" : "codigo"

/// O código fica guardado, para o iPhone continuar pareado entre um uso e outro.
func loadAccessCode() -> String {
    if let c = UserDefaults.standard.string(forKey: codeKey), c.count == 10 { return c }
    return newAccessCode()
}

func newAccessCode() -> String {
    let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") // 32 símbolos
    var bytes = [UInt8](repeating: 0, count: 10)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
        fatalError("sem gerador de números aleatórios")
    }
    let code = String(bytes.map { alphabet[Int($0) % 32] })
    UserDefaults.standard.set(code, forKey: codeKey)
    return code
}

// MARK: - Servidor

final class Client {
    let conn: NWConnection
    var authed = false
    var revoked = false
    var pendingVideo = 0
    var pendingAudio = 0
    var lastSeen = Date()
    init(_ c: NWConnection) { conn = c }
}

final class Server {
    let queue = DispatchQueue(label: "servidor")
    private var code: String // só na fila do servidor
    let page: Data
    let icon: Data
    private var http: NWListener?
    private var ws: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]
    var onClients: ((Int) -> Void)?
    var onProblem: ((String?) -> Void)?

    init(code: String, page: Data, icon: Data) { self.code = code; self.page = page; self.icon = icon }

    func start() { queue.async { self.startHTTP(); self.startWS() } }

    /// Troca o código e desconecta todos; cada aparelho avisa que parou de monitorar.
    func change(code new: String) {
        queue.async {
            self.code = new
            for cl in self.clients.values {
                cl.revoked = true
                cl.authed = false // para de receber imagem e som já
                self.send(cl, Data(#"{"erro":"trocado"}"#.utf8), .text) { _ in }
                self.queue.asyncAfter(deadline: .now() + 0.5) { self.drop(cl) }
            }
            self.notify()
            log("código trocado")
        }
    }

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

    // Página de quem assiste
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
            let path = line.split(separator: " ").dropFirst().first?.split(separator: "?").first.map(String.init) ?? ""
            let icon = path == "/icone.png"
            let ok = line.hasPrefix("GET ") && (path == "/" || icon)
            let body = !ok ? Data("Nao encontrado".utf8) : icon ? self.icon : self.page
            let head = "HTTP/1.1 \(ok ? "200 OK" : "404 Not Found")\r\n"
                + "Content-Type: \(icon ? "image/png" : "text/html; charset=utf-8")\r\nContent-Length: \(body.count)\r\n"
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
            if !cl.authed, !cl.revoked, let d {
                if String(decoding: d, as: UTF8.self) == self.code {
                    cl.authed = true
                    self.notify()
                    log("aparelho conectado")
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
        if cl.authed { log("aparelho desconectado"); notify() }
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

// MARK: - Silêncio

/// Deixa o Mac mudo durante o monitoramento e depois devolve o som como estava.
/// (O macOS não permite que um app ligue o Não Perturbe.) Não afeta o microfone. Usar só na thread principal.
final class Silencer {
    /// Saídas que este app silenciou: UID e volume anterior (-1 = usou o botão de mudo).
    /// Fica salvo para devolver o som mesmo se o app for encerrado à força.
    private let key = testMode ? "silenciados-teste" : "silenciados"
    private var changed: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    private func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private func read<T: BitwiseCopyable>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ zero: T,
                         _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> T? {
        var a = address(s, scope), v = zero, n = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr ? v : nil
    }
    private func write<T: BitwiseCopyable>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ value: T) -> Bool {
        var a = address(s, kAudioDevicePropertyScopeOutput), v = value, can = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(id, &a, &can) == noErr, can.boolValue else { return false }
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr
    }
    private func uid(_ id: AudioObjectID) -> String? {
        read(id, kAudioDevicePropertyDeviceUID, Unmanaged<CFString>?.none, kAudioObjectPropertyScopeGlobal)??.takeRetainedValue() as String?
    }

    /// Silencia a saída principal e a dos alertas. Chamado a cada segundo: cobre volume mexido e troca de saída.
    func enforce() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject), global = kAudioObjectPropertyScopeGlobal
        let ids = Set([kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice]
            .compactMap { read(system, $0, AudioObjectID(0), global) }).subtracting([0])
        return ids.map(silence).allSatisfy { $0 }
    }

    private func silence(_ id: AudioObjectID) -> Bool {
        guard let uid = uid(id) else { return false }
        if read(id, kAudioDevicePropertyMute, UInt32(0)) == 1 { return true }
        if write(id, kAudioDevicePropertyMute, UInt32(1)) {
            if changed[uid] == nil { changed[uid] = -1; log("som do Mac silenciado") }
            return true
        }
        // Saída sem botão de mudo: zera o volume.
        guard let volume = read(id, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)) else { return false }
        if volume == 0 { return true }
        guard write(id, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)) else { return false }
        if changed[uid] == nil { changed[uid] = Double(volume); log("som do Mac silenciado") }
        return true
    }

    func restore() {
        guard !changed.isEmpty else { return }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var a = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal), n = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &n) == noErr else { return }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &n, &ids) == noErr else { return }
        for id in ids {
            guard let u = uid(id), let before = changed[u] else { continue }
            let ok = before < 0 ? write(id, kAudioDevicePropertyMute, UInt32(0))
                                : write(id, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(before))
            if ok { changed[u] = nil } // saída desconectada fica guardada para a próxima vez
        }
        log("som do Mac devolvido")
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
    @Published var code: String
    var onCodeChange: (() -> Void)?
    /// Preferência: deixar o Mac mudo enquanto monitora.
    @Published var quiet = UserDefaults.standard.object(forKey: "silenciar") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(quiet, forKey: "silenciar")
            if quiet { silenced = silencer.enforce() } else { silencer.restore(); silenced = false }
        }
    }
    @Published var silenced = false
    let silencer = Silencer()
    let power = Power()
    let capture = Capture()
    let server: Server
    private var timer: Timer?

    init() {
        guard let u = Bundle.main.url(forResource: "pagina", withExtension: "html"), let page = try? Data(contentsOf: u),
              let iu = Bundle.main.url(forResource: "iphone", withExtension: "png"), let icon = try? Data(contentsOf: iu) else {
            fatalError("arquivos da página não encontrados no app")
        }
        let code = loadAccessCode()
        self.code = code
        server = Server(code: code, page: page, icon: icon)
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

    func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }

    func changeCode() {
        let a = NSAlert()
        a.messageText = "Trocar o código de acesso?"
        a.informativeText = "Todos os aparelhos serão desconectados e os links antigos vão parar de funcionar. "
            + "Para voltar a monitorar, abra o link novo em cada um."
            + (clients > 0 ? "\n\nAgora: \(clients) aparelho(s) assistindo." : "")
        a.addButton(withTitle: "Cancelar")
        a.addButton(withTitle: "Trocar código").hasDestructiveAction = true
        guard a.runModal() == .alertSecondButtonReturn else { return }
        code = newAccessCode()
        server.change(code: code)
        onCodeChange?()
    }

    /// Abre a janela do AirDrop; no outro aparelho, o link abre no navegador.
    func sendToPhone() {
        guard let u = URL(string: url), let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: [u]) else {
            let a = NSAlert()
            a.messageText = "O AirDrop não está disponível"
            a.informativeText = "Ligue o Wi-Fi e o Bluetooth do Mac, ou use o QR code."
            a.runModal()
            return
        }
        s.perform(withItems: [u])
    }

    func start() {
        power.hold()
        awake = power.held
        if quiet { silenced = silencer.enforce() } else { silencer.restore() }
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
            self.server.status(["dormindo": true]) // quem assiste ouve o alarme na hora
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
        if quiet { silenced = silencer.enforce() }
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
    let ok: Bool, icon: String, title: String, detail: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.title3).frame(width: 26)
                .foregroundStyle(ok ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(height: 52)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct Main: View {
    @ObservedObject var m: Model

    var qr: NSImage {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(m.url.utf8)
        let r = NSCIImageRep(ciImage: f.outputImage!.transformed(by: .init(scaleX: 8, y: 8)))
        let i = NSImage(size: r.size)
        i.addRepresentation(r)
        return i
    }

    /// (tudo certo, frase do topo)
    var summary: (Bool, String) {
        if m.denied { return (false, "Falta permitir a câmera ou o microfone") }
        if let p = m.problem { return (false, p) }
        if !m.videoOK { return (false, "Câmera sem imagem") }
        if !m.audioOK { return (false, "Microfone sem som") }
        if m.clients == 0 { return (false, "Pronto. Conecte o iPhone ou outro Mac") }
        if !m.plugged { return (false, "Monitorando na bateria") }
        return (true, "Monitorando")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Babá de Olho").font(.title2.bold())
                    Label(summary.1, systemImage: summary.0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.callout).foregroundStyle(summary.0 ? .green : .orange)
                }
                Spacer()
                if m.denied {
                    Button("Abrir Ajustes…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                    }.controlSize(.large)
                }
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 10) {
                    ZStack {
                        Color.black
                        if let s = m.session, !m.denied { Preview(session: s) } else {
                            Text(testMode ? "Modo de teste" : "Aguardando a câmera").foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 480, height: 270).clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Imagem da câmera")
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            Row(ok: m.videoOK, icon: "video.fill", title: "Câmera", detail: m.videoOK ? "Funcionando" : "Sem imagem")
                            Row(ok: m.audioOK, icon: "mic.fill", title: "Microfone", detail: m.audioOK ? "Funcionando" : "Sem som")
                        }
                        GridRow {
                            Row(ok: m.plugged, icon: m.plugged ? "powerplug.fill" : "battery.50percent",
                                title: m.plugged ? "Na tomada" : "Na bateria", detail: m.plugged ? "\(m.battery)%" : "\(m.battery)%. Ligue na tomada")
                            Row(ok: m.awake, icon: "moon.zzz.fill", title: "Repouso", detail: m.awake ? "Bloqueado" : "Não foi bloqueado")
                        }
                        GridRow {
                            Row(ok: m.silenced, icon: m.silenced ? "speaker.slash.fill" : "speaker.wave.2.fill", title: "Som do Mac",
                                detail: m.silenced ? "Silenciado, para não acordar o bebê"
                                    : m.quiet ? "Não foi possível silenciar esta saída de som" : "Ligado: notificações podem acordar o bebê")
                                .overlay(alignment: .trailing) {
                                    Toggle("Silenciar o Mac", isOn: $m.quiet).toggleStyle(.switch).labelsHidden().padding(.trailing, 12)
                                }
                                .gridCellColumns(2)
                        }
                    }.frame(width: 480)
                }
                VStack(spacing: 12) {
                    Text(m.clients == 0 ? "Conectar iPhone, iPad ou Mac" : m.clients == 1 ? "1 aparelho assistindo" : "\(m.clients) aparelhos assistindo")
                        .font(.headline)
                    Image(nsImage: qr).interpolation(.none).resizable().frame(width: 190, height: 190)
                        .padding(10).background(.white, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityLabel("QR code para abrir em outro aparelho")
                    Text("No iPhone, aponte a câmera. Em outro Mac, envie por AirDrop. Use o mesmo Wi-Fi nos dois.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Enviar por AirDrop", systemImage: "dot.radiowaves.left.and.right") { m.sendToPhone() }
                            .buttonStyle(.borderedProminent)
                        Button("Copiar link", systemImage: "doc.on.doc") { m.copyLink() }
                            .labelStyle(.iconOnly).help("Copiar link")
                    }
                    HStack(spacing: 8) {
                        Text("Código \(m.code)").font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        Button("Trocar…") { m.changeCode() }.controlSize(.small).help("Desconecta todos e invalida os links antigos")
                    }
                }
                .padding(16).frame(width: 260, height: 456)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }
            Label("Deixe a tampa aberta: fechá-la desliga a câmera. Este app é um apoio e não substitui ir ver o bebê.", systemImage: "laptopcomputer")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24).padding(.bottom, 20).padding(.top, 8)
        .fixedSize()
        .background(LinearGradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.28), Color(red: 0.05, green: 0.07, blue: 0.15)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    var window: NSWindow!
    /// Handoff: com o app em uso, iPhone, iPad ou Mac da mesma Conta Apple sugere abrir a página.
    private let handoff = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let top = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            bar.addItem(top)
            return m
        }
        func item(_ t: String, _ a: Selector, _ k: String = "", _ target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.target = target
            return i
        }
        let others = item("Ocultar Outros", #selector(NSApplication.hideOtherApplications(_:)), "h")
        others.keyEquivalentModifierMask = [.command, .option]
        _ = menu("Babá de Olho", [
            item("Sobre o Babá de Olho", #selector(about), "", self), .separator(),
            item("Ocultar Babá de Olho", #selector(NSApplication.hide(_:)), "h"), others,
            item("Mostrar Tudo", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
            item("Encerrar Babá de Olho", #selector(NSApplication.terminate(_:)), "q")])
        _ = menu("Monitor", [
            item("Enviar por AirDrop…", #selector(sendToPhone), "e", self),
            item("Copiar Link", #selector(copyLink), "l", self), .separator(),
            item("Trocar Código…", #selector(changeCode), "", self)])
        _ = menu("Editar", [item("Copiar", #selector(NSText.copy(_:)), "c"), item("Selecionar Tudo", #selector(NSText.selectAll(_:)), "a")])
        NSApp.windowsMenu = menu("Janela", [
            item("Fechar", #selector(NSWindow.performClose(_:)), "w"), item("Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Mostrar Babá de Olho", #selector(showWindow), "0", self)])
        NSApp.mainMenu = bar
    }

    @objc func about() {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(
            string: "Imagem e som do bebê no seu iPhone, iPad ou outro Mac, só pelo Wi-Fi de casa.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])])
    }
    @objc func sendToPhone() { model.sendToPhone() }
    @objc func copyLink() { model.copyLink() }
    @objc func changeCode() { model.changeCode() }
    @objc func showWindow() { window.makeKeyAndOrderFront(nil) }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Duas cópias abertas disputariam a câmera e as portas.
        let me = NSRunningApplication.current
        if !testMode, let id = me.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != me }) {
            log("já está aberto; mostrando a janela existente")
            other.activate()
            exit(0)
        }
        buildMenu()
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .miniaturizable, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = testMode ? "Babá de Olho (TESTE)" : "Babá de Olho"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Main(m: model))
        window.setContentSize(window.contentView!.fittingSize)
        window.center()
        window.setFrameAutosaveName("principal")
        window.makeKeyAndOrderFront(nil)
        handoff.title = "Babá de Olho"
        handoff.webpageURL = URL(string: model.url)
        handoff.isEligibleForHandoff = !testMode
        model.onCodeChange = { [unowned self] in
            handoff.webpageURL = URL(string: model.url)
            handoff.becomeCurrent()
        }
        window.userActivity = handoff
        handoff.becomeCurrent()
        NSApp.activate()
        model.start()
    }
    func applicationDidBecomeActive(_ n: Notification) { handoff.becomeCurrent() }
    func applicationWillTerminate(_ n: Notification) { model.silencer.restore() }
    // Fechar a janela não para o monitoramento.
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil); return true
    }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard model.clients > 0 else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "Parar de monitorar o bebê?"
        a.informativeText = "Há alguém assistindo. O alarme vai tocar no aparelho."
        a.addButton(withTitle: "Continuar monitorando")
        a.addButton(withTitle: "Parar")
        return a.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
// Encerrado por comando: devolve o som antes de sair.
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
term.setEventHandler { delegate.model.silencer.restore(); exit(0) }
term.resume()
app.run()
