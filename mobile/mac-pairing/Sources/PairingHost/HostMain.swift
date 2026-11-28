import AppKit
import CoreImage
import Foundation
import PairingCore
import PlocRuntime
import SwiftUI

@MainActor final class HostSession: ObservableObject {
    @Published var qrImage: NSImage?
    private(set) var qrModuleCount = 1
    @Published var pending: [DeviceGrant] = []
    @Published var grants: [DeviceGrant] = []
    @Published var error: String?
    @Published var expires: Date = .distantPast
    let root: URL
    let endpoint: String
    let certificate: Data
    let authority: PairingAuthority
    let runtime: InProcessRuntimeHost
    let server: TLSServer
    private var signals: [DispatchSourceSignal] = []
    private let processLock: Int32

    init(root: URL, bind: String, advertise: String, port: UInt16) async throws {
        self.root = root
        try PrivateFiles.validateDirectory(root)
        processLock = open(root.appendingPathComponent("pairing.lock").path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard processLock >= 0, flock(processLock, LOCK_EX | LOCK_NB) == 0 else { throw PairingError.storage }
        let identity = try TLSIdentity(directory: root, advertisedHost: advertise)
        certificate = identity.certificate
        authority = try PairingAuthority(directory: root, hostID: PairingAuthority.digest(identity.certificate))
        let launcher = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("PlocPTYLauncher")
        let execution = try SyntheticPairingExecution(root: root, launcher: launcher)
        runtime = try InProcessRuntimeHost(syntheticDirectory: root, execution: execution)
        server = try TLSServer(bind: bind, port: port, identity: identity, router: PairingRouter(authority: authority, host: runtime))
        let actualPort = try await server.start()
        endpoint = "https://\(advertise):\(actualPort)"
        try await renewOffer()
        for code in [SIGINT, SIGTERM] {
            signal(code, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: code, queue: .main)
            source.setEventHandler { [weak self] in Task { await self?.shutdown(); exit(0) } }
            source.resume(); signals.append(source)
        }
    }
    func renewOffer() async throws {
        let token = try await authority.offer()
        expires = Date().addingTimeInterval(120)
        let bytes = try JSONSerialization.data(withJSONObject: ["version": 1, "endpoint": endpoint,
            "certificate": certificate.base64EncodedString(), "token": token, "expiresAt": Int(expires.timeIntervalSince1970)])
        let text = "ploc-pair:v1:" + bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data(text.utf8), forKey: "inputMessage"); filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { throw PairingError.storage }
        let padded = output.composited(over: CIImage(color: .white).cropped(to: output.extent.insetBy(dx: -4, dy: -4)))
        let scaled = padded.transformed(by: CGAffineTransform(scaleX: 6, y: 6))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { throw PairingError.storage }
        let bitmap = NSBitmapImageRep(cgImage: cg)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw PairingError.storage }
        try PrivateFiles.write(Data(text.utf8), to: root.appendingPathComponent("pairing-qr.txt"))
        try PrivateFiles.write(png, to: root.appendingPathComponent("pairing-qr.png"))
        qrModuleCount = Int(padded.extent.width)
        qrImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
    func refresh() async {
        pending = await authority.pendingDevices(); grants = await authority.grants()
    }
    func approve(_ id: String) async { do { try await authority.approve(id); error = nil } catch { self.error = "기기 승인을 저장하지 못했습니다. 새 QR로 다시 연결하세요." }; await refresh() }
    func revoke(_ id: String) async { do { try await authority.revoke(id); error = nil } catch { self.error = "권한 회수를 저장하지 못했습니다. 호스트를 종료하고 저장소 권한을 확인하세요." }; await refresh() }
    func shutdown() async { server.stop(); await runtime.shutdown() }
}

@main enum HostMain {
    @MainActor static var session: HostSession?
    @MainActor static func main() {
        umask(0o077)
        if CommandLine.arguments.contains("--ui") { PairingApp.main() }
        else { Task { await run(); exit(0) }; dispatchMain() }
    }
    @MainActor static func run() async {
        umask(0o077)
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            if arguments.contains("--connected-synthetic") || arguments.contains("--physical-device-synthetic") {
                try await ConnectedSyntheticHarness.run(arguments: arguments)
                return
            }
            func option(_ name: String, fallback: String? = nil) throws -> String {
                if let i = arguments.firstIndex(of: name), arguments.indices.contains(i + 1) { return arguments[i + 1] }
                if let fallback { return fallback }; throw PairingError.malformed
            }
            let path = try option("--storage-directory")
            guard path.hasPrefix("/private/tmp/"), let port = UInt16(try option("--port", fallback: "0")) else { throw PairingError.malformed }
            let host = try await HostSession(root: URL(fileURLWithPath: path), bind: option("--bind", fallback: "127.0.0.1"),
                advertise: option("--advertise", fallback: "127.0.0.1"), port: port)
            session = host
            if arguments.contains("--ui") { return }
            print("READY \(host.endpoint) QR \(host.root.appendingPathComponent("pairing-qr.png").path)"); fflush(stdout)
            print("Commands: pending, approve <full device ID>, reject <ID>, devices, revoke <ID>, qr, quit"); fflush(stdout)
            while let line = await Task.detached(operation: { readLine() }).value {
                let parts = line.split(separator: " ").map(String.init)
                do {
                    switch parts.first {
                    case "pending":
                        for device in await host.authority.pendingDevices() { print("PENDING \(device.id) \(device.name)") }
                    case "devices":
                        for device in await host.authority.grants() { print("DEVICE \(device.id) \(device.name)") }
                    case "approve" where parts.count == 2: try await host.authority.approve(parts[1]); print("APPROVED \(parts[1])")
                    case "reject" where parts.count == 2: await host.authority.reject(parts[1]); print("REJECTED")
                    case "revoke" where parts.count == 2: try await host.authority.revoke(parts[1]); print("REVOKED \(parts[1])")
                    case "qr": try await host.renewOffer(); print("QR_RENEWED")
                    case "quit": await host.shutdown(); return
                    default: print("INVALID_COMMAND")
                    }
                } catch { print("COMMAND_FAILED") }
                fflush(stdout)
            }
            await host.shutdown()
        } catch {
            fputs("Pairing host failed: \(error). Use a private /private/tmp directory and private IPv4 bind/advertise addresses.\n", stderr)
            exit(1)
        }
    }
}
private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task { await HostMain.session?.shutdown(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
private struct PairingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State private var session: HostSession?
    var body: some Scene {
        Window("Ploc · Android 연결", id: "pairing") {
            Group {
                if let session { PairingView(model: session) }
                else { ProgressView("페어링 호스트 준비 중").padding(40) }
            }.task { if session == nil { await HostMain.run(); session = HostMain.session } }
        }
    }
}
private struct PairingView: View {
    @ObservedObject var model: HostSession
    @Environment(\.displayScale) private var displayScale
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Android 연결").font(.largeTitle.bold())
                Text("Android Ploc 앱의 ‘Mac QR 스캔’으로 이 QR을 읽으세요. 두 기기는 같은 Wi-Fi에 연결해야 합니다. 아래 기기 지문을 대조한 뒤 승인하세요. 실제 모델을 호출하지 않는 합성 작업 전용입니다.")
                if let image = model.qrImage {
                    let side = PairingQRLayout.side(moduleCount: model.qrModuleCount, displayScale: displayScale)
                    Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                        .frame(width: side, height: side).padding(16).background(.white)
                }
                Text(model.endpoint).textSelection(.enabled)
                Text(model.expires > Date() ? "QR은 2분 동안 한 번 사용할 수 있습니다." : "QR이 만료됐습니다. 새 QR을 만드세요.")
                Button("새 QR 만들기") { Task { do { try await model.renewOffer() } catch { model.error = "QR을 만들지 못했습니다." } } }
                if let error = model.error { Text(error).foregroundStyle(.red) }
                Text("승인 대기").font(.title2)
                if model.pending.isEmpty { Text("Android Ploc 앱에서 QR을 스캔하면 여기에 표시됩니다.").foregroundStyle(.secondary) }
                ForEach(model.pending) { device in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(device.name).bold(); Text(device.id).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        HStack {
                            Button("이 기기 승인") { Task { await model.approve(device.id) } }
                            Button("거절") { Task { await model.authority.reject(device.id); await model.refresh() } }
                        }
                    }
                }
                Divider(); Text("연결 허용 기기").font(.title2)
                ForEach(model.grants) { device in
                    VStack(alignment: .leading) {
                        Text(device.name); Text(device.id).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Button("기기 권한 회수", role: .destructive) { Task { await model.revoke(device.id) } }
                    }
                }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(minWidth: 520, minHeight: 700)
        .task { while !Task.isCancelled { await model.refresh(); try? await Task.sleep(for: .seconds(1)) } }
    }
}
