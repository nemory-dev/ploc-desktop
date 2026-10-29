import Foundation
import PlocRuntimeProtocol

public enum WorkspacePermission: String, Codable, CaseIterable, Hashable, Sendable {
    case read, respond, interrupt
}
public struct WorkspaceDeviceAccess: Codable, Sendable, Equatable {
    public let deviceID: String
    public let storageID: UUID
    public let workspaceID: UUID
    public let permissions: Set<WorkspacePermission>
    public let generation: UUID
    public init(deviceID: String, storageID: UUID, workspaceID: UUID,
                permissions: Set<WorkspacePermission>, generation: UUID = UUID()) {
        self.deviceID = deviceID; self.storageID = storageID; self.workspaceID = workspaceID
        self.permissions = permissions; self.generation = generation
    }
}

/// A short synchronous lock spans only the final admission transaction, never an await or provider write.
/// Identity registration and workspace permission are independent requirements.
public final class WorkspaceAccessGate: @unchecked Sendable {
    public let storageID: UUID
    public let workspaceID: UUID
    private let lock = NSLock()
    private var registered: Set<String> = []
    private var policies: [String: WorkspaceDeviceAccess] = [:]
    private var sharing = false
    private var sharingSession = UUID()
    private var blocked = false
    private var storageFailed = false
    private var reads: [String: Date] = [:]
    private var failureHandler: (@Sendable () -> Void)?
    public init(storageID: UUID, workspaceID: UUID) { self.storageID = storageID; self.workspaceID = workspaceID }
    public var isSharing: Bool { lock.withLock { sharing && !blocked } }
    public var isBlocked: Bool { lock.withLock { blocked } }
    public var hasStorageFailure: Bool { lock.withLock { storageFailed } }
    public func lastRead(for deviceID: String) -> Date? { lock.withLock { reads[deviceID] } }
    public func close() { lock.withLock { sharing = false; sharingSession = UUID() } }
    /// Monotonic close for Quit. Queued permission work cannot reopen this gate; no error callback is fired.
    public func invalidateForShutdown() { lock.withLock { sharing = false; sharingSession = UUID(); blocked = true } }
    func setRegisteredDevices(_ ids: Set<String>) { lock.withLock { registered = ids } }
    func addIdentity(_ id: String) { _ = lock.withLock { registered.insert(id) } }
    func revokeIdentity(_ id: String) {
        lock.withLock { registered.remove(id); policies.removeValue(forKey: id) }
    }
    fileprivate func install(_ entries: [WorkspaceDeviceAccess]) {
        lock.withLock { policies = Dictionary(uniqueKeysWithValues: entries.map { ($0.deviceID, $0) }) }
    }
    fileprivate func remove(_ id: String) { _ = lock.withLock { policies.removeValue(forKey: id) } }
    fileprivate func setFailureHandler(_ handler: @escaping @Sendable () -> Void) { lock.withLock { failureHandler = handler } }
    fileprivate func enable() throws {
        try lock.withLock { guard !blocked else { throw PairingError.storage }; if !sharing { sharingSession = UUID() }; sharing = true }
    }
    func failClosed() {
        let callback = lock.withLock { sharing = false; sharingSession = UUID(); blocked = true; storageFailed = true; return failureHandler }
        callback?() // Listener teardown may schedule work; it never runs under the admission lock.
    }
    public func access(for deviceID: String) throws -> WorkspaceDeviceAccess {
        try lock.withLock {
            guard !blocked, sharing, registered.contains(deviceID), let value = policies[deviceID],
                  value.storageID == storageID, value.workspaceID == workspaceID,
                  value.permissions.contains(.read) else { throw RuntimeFailure.accessChanged }
            return value
        }
    }
    public func recordRead(for deviceID: String, generation: UUID, at date: Date = Date()) throws {
        try lock.withLock {
            guard permits(deviceID, generation: generation, permission: .read) else { throw RuntimeFailure.accessChanged }
            reads[deviceID] = date
        }
    }
    public func admission(deviceID: String, generation: UUID, permission: WorkspacePermission) throws -> any RuntimeCommandAdmission {
        try lock.withLock {
            guard permits(deviceID, generation: generation, permission: permission) else { throw RuntimeFailure.accessChanged }
            return Admission(gate: self, deviceID: deviceID, generation: generation, permission: permission, sharingSession: sharingSession)
        }
    }
    private func permits(_ id: String, generation: UUID, permission: WorkspacePermission) -> Bool {
        !blocked && sharing && registered.contains(id) && policies[id].map {
            $0.storageID == storageID && $0.workspaceID == workspaceID && $0.generation == generation &&
            $0.permissions.contains(.read) && $0.permissions.contains(permission)
        } == true
    }
    private struct Admission: RuntimeCommandAdmission {
        let gate: WorkspaceAccessGate
        let deviceID: String
        let generation: UUID
        let permission: WorkspacePermission
        let sharingSession: UUID
        func commit(_ body: () throws -> RuntimeReceipt) throws -> RuntimeReceipt {
            try gate.lock.withLock {
                guard gate.sharingSession == sharingSession, gate.permits(deviceID, generation: generation, permission: permission) else {
                    throw RuntimeAdmissionDenied.accessChanged
                }
                return try body() // Transaction failures retain their original type and acceptance uncertainty.
            }
        }
    }
}

/// Versioned sidecar owned by the Mac. A restart always leaves sharing OFF.
public actor WorkspaceAccessController {
    private struct Policy: Codable {
        let version: Int
        let storageID: UUID
        let workspaceID: UUID
        let alias: String
        let devices: [WorkspaceDeviceAccess]
    }
    public nonisolated let gate: WorkspaceAccessGate
    public nonisolated let alias: String
    private let file: URL
    private var entries: [WorkspaceDeviceAccess]
    public init(directory: URL, storageID: UUID, workspaceID: UUID, alias: String,
                gate: WorkspaceAccessGate, onFailure: @escaping @Sendable () -> Void = {}) throws {
        self.gate = gate; file = directory.appendingPathComponent("access.json")
        gate.close(); gate.setFailureHandler(onFailure)
        do {
            guard gate.storageID == storageID, gate.workspaceID == workspaceID, Self.validAlias(alias) else { throw PairingError.storage }
            try PrivateFiles.validateDirectory(directory)
            if let bytes = try PrivateFiles.read(file, maximum: 65_536) {
                try StrictJSONKeys.validate(bytes)
                let policy = try JSONDecoder().decode(Policy.self, from: bytes)
                guard policy.version == 1, policy.storageID == storageID, policy.workspaceID == workspaceID,
                      Self.validAlias(policy.alias), policy.devices.count <= 16,
                      Set(policy.devices.map(\.deviceID)).count == policy.devices.count,
                      policy.devices.allSatisfy({ Self.valid($0, storageID: storageID, workspaceID: workspaceID) }) else { throw PairingError.storage }
                self.alias = policy.alias; entries = policy.devices
            } else { self.alias = alias; entries = [] }
        } catch { gate.failClosed(); throw PairingError.storage }
        gate.install(entries)
    }
    /// Persist alias/scope even when no device has been granted access yet.
    public func saveConfiguration() throws {
        guard !gate.isBlocked else { throw PairingError.storage }
        try persist(entries)
    }
    public func policies() -> [WorkspaceDeviceAccess] { entries.sorted { $0.deviceID < $1.deviceID } }
    public func access(for deviceID: String) -> WorkspaceDeviceAccess? { entries.first { $0.deviceID == deviceID } }
    public func setSharing(_ enabled: Bool) throws {
        if enabled { try gate.enable(); return }
        gate.close()
        guard !gate.isBlocked else { throw PairingError.storage }
        guard !entries.isEmpty else { return }
        let updated = entries.map { WorkspaceDeviceAccess(deviceID: $0.deviceID, storageID: $0.storageID,
            workspaceID: $0.workspaceID, permissions: $0.permissions) }
        try persist(updated)
        entries = updated; gate.install(updated)
    }
    public func setPermissions(_ permissions: Set<WorkspacePermission>, for deviceID: String) throws {
        guard !gate.isBlocked else { throw PairingError.storage }
        guard Self.validDeviceID(deviceID), permissions.isEmpty || permissions.contains(.read) else { throw PairingError.denied }
        let value = WorkspaceDeviceAccess(deviceID: deviceID, storageID: gate.storageID, workspaceID: gate.workspaceID, permissions: permissions)
        var updated = entries.filter { $0.deviceID != deviceID }
        guard updated.count < 16 else { throw PairingError.capacity }
        updated.append(value)
        // Invalidate all old tickets before either a reduction or a generation replacement is persisted.
        gate.remove(deviceID)
        try persist(updated)
        entries = updated; gate.install(updated)
    }
    public func revokeAccess(_ deviceID: String) throws {
        gate.remove(deviceID)
        guard !gate.isBlocked else { throw PairingError.storage }
        let updated = entries.filter { $0.deviceID != deviceID }
        try persist(updated)
        entries = updated; gate.install(updated)
    }
    private func persist(_ updated: [WorkspaceDeviceAccess]) throws {
        do {
            try PrivateFiles.write(JSONEncoder().encode(Policy(version: 1, storageID: gate.storageID,
                workspaceID: gate.workspaceID, alias: alias, devices: updated.sorted { $0.deviceID < $1.deviceID })), to: file)
        } catch { gate.failClosed(); throw PairingError.storage }
    }
    private static func validAlias(_ value: String) -> Bool {
        (1...80).contains(value.utf8.count) && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    static func validDeviceID(_ value: String) -> Bool { value.count == 64 && value.allSatisfy { "0123456789abcdef".contains($0) } }
    private static func valid(_ value: WorkspaceDeviceAccess, storageID: UUID, workspaceID: UUID) -> Bool {
        validDeviceID(value.deviceID) && value.storageID == storageID && value.workspaceID == workspaceID &&
        (value.permissions.isEmpty || value.permissions.contains(.read))
    }
}
