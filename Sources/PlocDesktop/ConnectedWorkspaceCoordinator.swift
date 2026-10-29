import AppKit
import CoreImage
import Darwin
import Foundation
import PairingCore
import PlocCore
import PlocRuntime
import PlocRuntimeProtocol
import SwiftUI

@MainActor final class ConnectedWorkspaceCoordinator: ObservableObject {
    typealias EngineFactory = @MainActor (RuntimeLocalWorkspace) async throws -> RuntimeWorkspaceEngine
    typealias SharingFactory = @MainActor (ConnectedSharingContext, String) async throws -> any ConnectedWorkspaceSharing
    typealias Drain = @MainActor (RuntimeWorkspaceEngine) async -> Bool
    @Published private(set) var model: AgentWorkspaceModel?
    @Published private(set) var isBusy = false
    @Published private(set) var isSharing = false
    @Published private(set) var connectionError: String?
    @Published private(set) var alias = "연결 작업 공간"
    @Published private(set) var endpoint: String?
    @Published private(set) var hostFingerprint: String?
    @Published private(set) var qrImage: NSImage?
    @Published private(set) var qrModules = 1
    @Published private(set) var qrExpiresAt: Date?
    @Published private(set) var pendingDevices: [DeviceGrant] = []
    @Published private(set) var devices: [DeviceGrant] = []
    @Published private(set) var devicePermissions: [String: Set<WorkspacePermission>] = [:]
    @Published private(set) var lastReads: [String: Date] = [:]
    private var access: WorkspaceAccessController?
    private var authority: PairingAuthority?
    private(set) var accessGate: WorkspaceAccessGate?
    private var sharingSession: (any ConnectedWorkspaceSharing)?
    private let sharingFactory: SharingFactory
    @Published private(set) var errorMessage: String?
    var ownsEngine: Bool { engine != nil }
    private var engine: RuntimeWorkspaceEngine?
    private var facade: RuntimeOperationsHost?
    private var repositoryID: UUID?
    private(set) var configuration: RuntimeLocalWorkspace?
    private var policyPersistenceFailed = false
    private var quitting = false
    var isClosing: Bool { quitting }
    let launchRestriction: String?
    private var restored = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []
    let storageDirectory: URL
    let lockDirectory: URL
    private let launcher: URL
    private let factory: EngineFactory
    private let drain: Drain
    init(storageDirectory: URL = AgentWorkspaceModel.storageDirectory(), lockDirectory: URL? = nil,
         launcher: URL? = nil, launchRestriction: String? = nil, engineFactory: @escaping EngineFactory = { try await $0.open() },
         drain: @escaping Drain = { await $0.shutdown() },
         sharingFactory: @escaping SharingFactory = { context, bind in
             if #available(macOS 15.0, *) { return try ConnectedLANSharing(context: context, bind: bind) }
             throw RuntimeFailure.unsupported
         }) {
        self.storageDirectory = URL(fileURLWithPath: RuntimePath.canonical(storageDirectory)).appendingPathComponent("ConnectedWorkspace/v1")
        self.lockDirectory = lockDirectory ?? FileManager.default.temporaryDirectory.appendingPathComponent("PlocDesktopWorkspaceLocks")
        self.launchRestriction = launchRestriction
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/PlocPTYLauncher")
        let sibling = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("PlocPTYLauncher")
        self.launcher = URL(fileURLWithPath: RuntimePath.canonical(launcher ?? (FileManager.default.isExecutableFile(atPath: bundled.path) ? bundled : sibling)))
        factory = engineFactory; self.drain = drain; self.sharingFactory = sharingFactory
        errorMessage = launchRestriction
    }
    func register(repository: URL, codex: URL, alias: String = "연결 작업 공간", toolPaths: [String: String] = [:]) async throws {
        guard launchRestriction == nil else { throw RuntimeFailure.notReady }
        guard engine == nil else { throw RuntimeFailure.workspaceBusy }
        try beginOperation(); defer { endOperation() }
        do {
            guard (1...80).contains(alias.utf8.count), !alias.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw RuntimeFailure.malformed }
            self.alias = alias
            try prepareStorageParent()
            let local = RuntimeLocalWorkspace(storageDirectory: storageDirectory,
                repository: URL(fileURLWithPath: RuntimePath.canonical(repository)), launcher: launcher,
                codex: URL(fileURLWithPath: RuntimePath.canonical(codex)), lockDirectory: lockDirectory, toolPaths: toolPaths)
            try await install(local)
            errorMessage = nil
        } catch { errorMessage = "연결 작업 공간을 열지 못했습니다. 기존 파일을 보존했습니다. " + error.localizedDescription; throw error }
    }
    func restoreIfPresent() async {
        guard launchRestriction == nil, !restored, !isBusy, !quitting else { return }
        restored = true
        guard engine == nil, FileManager.default.fileExists(atPath: storageDirectory.path) else { return }
        do {
            try beginOperation(); defer { endOperation() }
            let local = try RuntimeLocalWorkspace.restore(storageDirectory: storageDirectory, lockDirectory: lockDirectory)
            try await install(local)
        } catch { errorMessage = "연결 작업 공간 복구를 확인하지 못했습니다. 새 실행과 공유를 시작하지 않았습니다. " + error.localizedDescription }
    }
    private func install(_ local: RuntimeLocalWorkspace) async throws {
        let opened = try await factory(local)
        do {
            guard !quitting else { throw CancellationError() }
            let facade = RuntimeOperationsHost(workspace: opened, repositories: [:])
            let id = try await facade.registerRepository(local.repository)
            guard !quitting else { throw CancellationError() }
            self.engine = opened; self.facade = facade; repositoryID = id; configuration = local
            model = try await makeProjection()
            guard !quitting else { throw CancellationError() }
            do { try await configureAccess() }
            catch {
                if quitting { throw error }
                policyPersistenceFailed = true; connectionFailed(error)
            }
        } catch {
            await model?.detachRuntimeProjection()
            _ = await opened.shutdown()
            self.engine = nil; self.facade = nil; repositoryID = nil; model = nil
            throw error
        }
    }
    func client() throws -> RuntimeWorkspaceClient {
        guard let facade, !quitting else { throw RuntimeFailure.notReady }
        return RuntimeWorkspaceClient(host: facade)
    }
    func makeProjection() async throws -> AgentWorkspaceModel {
        guard let configuration, let repositoryID else { throw RuntimeFailure.notReady }
        let projection = AgentWorkspaceModel(directory: storageDirectory.appendingPathComponent("runtime"), lockDirectory: lockDirectory,
            runtimeClient: try client(), runtimeRepositoryID: repositoryID,
            supportedActions: WorkspaceAction.connected, pinnedWorkspace: configuration.repository.path)
        await projection.load()
        projection.workspacePath = configuration.repository.path
        return projection
    }
    func prepareToQuit() async -> Bool {
        quitting = true
        accessGate?.invalidateForShutdown()
        closeTransport()
        if isBusy { await withCheckedContinuation { operationWaiters.append($0) } }
        accessGate?.invalidateForShutdown()
        closeTransport()
        let sharingSafe = !policyPersistenceFailed && accessGate?.hasStorageFailure != true
        guard let engine else { return sharingSafe }
        await model?.detachRuntimeProjection()
        let safe = await drain(engine) && sharingSafe
        if safe { self.engine = nil; facade = nil; model = nil }
        else {
            quitting = false
            errorMessage = "실행 종료 또는 기록 저장을 확인하지 못했습니다. 원격 공유는 계속 차단합니다. 앱에서 상태를 확인하고 종료를 재시도하세요."
            do { try await model?.reconnectRuntimeProjection() }
            catch { errorMessage = "실행 종료와 엔진 상태 조회를 확인하지 못했습니다. 원격 공유를 차단한 채 종료를 재시도하세요. " + error.localizedDescription }
        }
        return safe
    }
    private func configureAccess() async throws {
        guard !quitting, let facade else { throw RuntimeFailure.notReady }
        let scope = try await facade.workspaceScope()
        guard !quitting else { throw CancellationError() }
        let gate = WorkspaceAccessGate(storageID: scope.storageID, workspaceID: scope.workspaceID)
        accessGate = gate
        defer { if quitting { gate.invalidateForShutdown() } }
        let controller = try WorkspaceAccessController(directory: storageDirectory, storageID: scope.storageID,
            workspaceID: scope.workspaceID, alias: alias, gate: gate, onFailure: { [weak self] in
                Task { @MainActor in self?.policyPersistenceFailed = true; self?.connectionFailed(RuntimeFailure.storageBlocked) }
            })
        access = controller; alias = controller.alias
        try await controller.saveConfiguration()
        guard !quitting else { throw CancellationError() }
        policyPersistenceFailed = false
        try loadStoredAuthority()
        await refreshDevices()
        guard !quitting else { throw CancellationError() }
    }
    private var gatewayDirectory: URL { storageDirectory.appendingPathComponent("gateway") }
    private func loadStoredAuthority() throws {
        guard authority == nil, let gate = accessGate else { return }
        var info = stat()
        if lstat(gatewayDirectory.path, &info) != 0 {
            guard errno == ENOENT else { throw RuntimeFailure.storageBlocked }; return
        }
        try PrivateFiles.validateDirectory(gatewayDirectory)
        guard let pem = try PrivateFiles.read(gatewayDirectory.appendingPathComponent("tls-cert.pem"), maximum: 8192) else {
            guard try PrivateFiles.read(gatewayDirectory.appendingPathComponent("devices.json"), maximum: 32_768) == nil else { throw RuntimeFailure.storageBlocked }
            return
        }
        let text = String(decoding: pem, as: UTF8.self)
        guard text.contains("-----BEGIN CERTIFICATE-----"), text.contains("-----END CERTIFICATE-----"),
              let der = Data(base64Encoded: text.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-----") }.joined()), !der.isEmpty else { throw RuntimeFailure.storageBlocked }
        let fingerprint = PairingAuthority.digest(der)
        hostFingerprint = fingerprint
        authority = try PairingAuthority(directory: gatewayDirectory, hostID: fingerprint, accessGate: gate)
    }
    func startSharing(bind: String) async {
        guard !isSharing else { return }
        await connectionOperation {
            guard let engine = self.engine, let facade = self.facade, let gate = self.accessGate,
                  let access = self.access, !gate.isBlocked else { throw RuntimeFailure.notReady }
            if #available(macOS 15.0, *) {
                guard TLSIdentity.isPrivateIPv4(bind) else { throw RuntimeFailure.malformed }
            } else { throw RuntimeFailure.unsupported }
            if !FileManager.default.fileExists(atPath: self.gatewayDirectory.path) {
                try FileManager.default.createDirectory(at: self.gatewayDirectory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            try PrivateFiles.validateDirectory(self.gatewayDirectory)
            let session = try await self.sharingFactory(.init(workspace: engine, facade: facade, gate: gate,
                access: access, directory: self.gatewayDirectory, authority: self.authority), bind)
            self.sharingSession = session
            let fingerprint = PairingAuthority.digest(session.certificate)
            guard self.hostFingerprint == nil || self.hostFingerprint == fingerprint else { throw RuntimeFailure.invalidScope }
            let endpoint = try await session.start()
            guard !self.quitting else { throw CancellationError() }
            self.authority = session.authority; self.hostFingerprint = fingerprint; self.endpoint = endpoint
            try await access.setSharing(true)
            guard !self.quitting else { throw CancellationError() }
            self.isSharing = true
            try await self.makeQR()
            await self.refreshDevices()
        }
    }
    @discardableResult func stopSharing() async -> Bool {
        guard !isBusy, !quitting else { return false }
        do { try beginOperation() } catch { return false }
        defer { endOperation() }
        closeTransport()
        do { try await access?.setSharing(false); return true }
        catch {
            if quitting, accessGate?.hasStorageFailure != true { return true }
            policyPersistenceFailed = true; connectionFailed(error); return false
        }
    }
    private func closeTransport() {
        accessGate?.close(); sharingSession?.stopTransport(); sharingSession = nil
        isSharing = false; endpoint = nil; qrImage = nil; qrExpiresAt = nil
    }
    private func connectionFailed(_ error: Error) {
        closeTransport()
        connectionError = "공유 설정·연결을 확인하지 못해 공유를 닫았습니다. Mac 실행은 유지합니다. 저장 상태를 확인하세요. 저장 오류로 차단된 경우 앱을 다시 시작해야 합니다. " + String(describing: error)
    }
    private func connectionOperation(_ body: () async throws -> Void) async {
        guard !isBusy, !quitting else { return }
        do { try beginOperation() } catch { return }
        defer { endOperation() }
        do {
            try await body(); connectionError = nil
        } catch {
            closeTransport()
            guard !quitting else { return }
            if let failure = error as? PairingError, case .storage = failure { policyPersistenceFailed = true }
            do { try await access?.setSharing(false) }
            catch { if !quitting || accessGate?.hasStorageFailure == true { policyPersistenceFailed = true } }
            guard !quitting else { return }
            connectionFailed(error)
        }
    }
    func renewQR() async { await connectionOperation { try await self.makeQR() } }
    private func makeQR() async throws {
        guard isSharing, let endpoint, let authority, let session = sharingSession else { throw RuntimeFailure.notReady }
        let expires = Date().addingTimeInterval(120), token = try await authority.offer()
        let payload = try JSONSerialization.data(withJSONObject: ["version": 1, "endpoint": endpoint,
            "certificate": session.certificate.base64EncodedString(), "token": token, "expiresAt": Int(expires.timeIntervalSince1970)])
        let text = "ploc-pair:v1:" + payload.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { throw RuntimeFailure.notReady }
        filter.setValue(Data(text.utf8), forKey: "inputMessage"); filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let raw = filter.outputImage else { throw RuntimeFailure.notReady }
        let padded = raw.composited(over: CIImage(color: .white).cropped(to: raw.extent.insetBy(dx: -4, dy: -4)))
        let scaled = padded.transformed(by: CGAffineTransform(scaleX: 6, y: 6))
        guard let image = CIContext().createCGImage(scaled, from: scaled.extent) else { throw RuntimeFailure.notReady }
        qrImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        qrModules = Int(padded.extent.width); qrExpiresAt = expires
    }
    func refreshDevices() async {
        if let expiry = qrExpiresAt, expiry <= Date() { qrImage = nil }
        guard let authority else { return }
        pendingDevices = await authority.pendingDevices(); devices = await authority.grants()
        let policies = await access?.policies() ?? []
        devicePermissions = Dictionary(uniqueKeysWithValues: policies.map { ($0.deviceID, $0.permissions) })
        lastReads = Dictionary(uniqueKeysWithValues: devices.compactMap { device in accessGate?.lastRead(for: device.id).map { (device.id, $0) } })
    }
    func approveDevice(_ id: String) async {
        await connectionOperation {
            guard let authority = self.authority else { throw RuntimeFailure.notReady }
            try await authority.approve(id); await self.refreshDevices()
        }
    }
    func rejectDevice(_ id: String) async { await authority?.reject(id); await refreshDevices() }
    func savePermissions(_ permissions: Set<WorkspacePermission>, for id: String) async {
        await connectionOperation {
            guard let access = self.access, await self.authority?.grants().contains(where: { $0.id == id }) == true else { throw RuntimeFailure.invalidScope }
            try await access.setPermissions(permissions, for: id); await self.refreshDevices()
        }
    }
    func revokeDevice(_ id: String) async {
        await connectionOperation {
            guard let access = self.access, let authority = self.authority else { throw RuntimeFailure.notReady }
            try await access.revokeAccess(id)
            try await authority.revoke(id)
            await self.refreshDevices()
        }
    }
    func resetConnectionIdentity() async {
        guard !isSharing else { return }
        await connectionOperation {
            self.closeTransport()
            for device in await self.authority?.grants() ?? [] {
                try await self.access?.revokeAccess(device.id); try await self.authority?.revoke(device.id)
            }
            var info = stat()
            if lstat(self.gatewayDirectory.path, &info) == 0 {
                try PrivateFiles.validateDirectory(self.gatewayDirectory)
                let allowed = Set(["tls-key.pem", "tls-cert.pem", "tls-host", "devices.json"])
                for file in try FileManager.default.contentsOfDirectory(at: self.gatewayDirectory, includingPropertiesForKeys: nil) {
                    guard allowed.contains(file.lastPathComponent) else { throw RuntimeFailure.storageBlocked }
                    _ = try PrivateFiles.read(file, maximum: 32_768)
                }
                try FileManager.default.moveItem(at: self.gatewayDirectory,
                    to: self.storageDirectory.appendingPathComponent("retired-gateway-" + UUID().uuidString))
            } else if errno != ENOENT { throw RuntimeFailure.storageBlocked }
            self.authority = nil; self.hostFingerprint = nil; self.pendingDevices = []; self.devices = []
            try await self.configureAccess()
        }
    }
    private func beginOperation() throws {
        guard !isBusy, !quitting else { throw RuntimeFailure.workspaceBusy }; isBusy = true
    }
    private func endOperation() {
        isBusy = false
        let waiters = operationWaiters; operationWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }
    private func prepareStorageParent() throws {
        let parent = storageDirectory.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        var info = stat()
        guard parent.path == RuntimePath.canonical(parent), lstat(parent.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else { throw RuntimeFailure.storageBlocked }
    }
}
