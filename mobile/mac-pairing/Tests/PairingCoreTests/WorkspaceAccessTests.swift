import Foundation
import PlocRuntimeProtocol
import Testing
@testable import PairingCore

private final class AccessCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
private func waitForAccessBarrier(_ value: DispatchSemaphore) { value.wait() }
struct WorkspaceAccessTests {
    let helpers = PairingAuthorityTests()
    let deviceID = String(repeating: "a", count: 64)
    func setup(_ root: URL, failure: @escaping @Sendable () -> Void = {}) throws -> (WorkspaceAccessGate, WorkspaceAccessController) {
        let gate = WorkspaceAccessGate(storageID: UUID(), workspaceID: UUID())
        gate.setRegisteredDevices([deviceID])
        return (gate, try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID,
            alias: "공개 별칭", gate: gate, onFailure: failure))
    }
    @Test func permissionMatrixRequiresReadIdentityAndSharing() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root)
        #expect(!gate.isSharing); #expect(throws: RuntimeFailure.self) { try gate.access(for: deviceID) }
        await #expect(throws: PairingError.self) { try await controller.setPermissions([.respond], for: deviceID) }
        for permissions: Set<WorkspacePermission> in [[.read], [.read, .respond], [.read, .interrupt], [.read, .respond, .interrupt]] {
            try await controller.setPermissions(permissions, for: deviceID); try await controller.setSharing(true)
            let value = try gate.access(for: deviceID)
            for permission in WorkspacePermission.allCases {
                if permissions.contains(permission) { _ = try gate.admission(deviceID: deviceID, generation: value.generation, permission: permission) }
                else { #expect(throws: RuntimeFailure.self) { try gate.admission(deviceID: deviceID, generation: value.generation, permission: permission) } }
            }
            #expect(throws: RuntimeFailure.self) { try gate.admission(deviceID: deviceID, generation: UUID(), permission: .read) }
            #expect(throws: RuntimeFailure.self) { try gate.access(for: String(repeating: "b", count: 64)) }
        }
        let current = try gate.access(for: deviceID)
        let date = Date(timeIntervalSince1970: 42)
        try gate.recordRead(for: deviceID, generation: current.generation, at: date)
        #expect(gate.lastRead(for: deviceID) == date)
        gate.revokeIdentity(deviceID)
        #expect(throws: RuntimeFailure.self) { try gate.access(for: deviceID) }
    }
    @Test func issuedTicketCannotCommitAfterReductionOffOrIdentityRevoke() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root)
        let count = AccessCounter()
        for change in 0..<3 {
            gate.setRegisteredDevices([deviceID]); try await controller.setPermissions([.read, .respond], for: deviceID)
            try await controller.setSharing(true)
            let access = try gate.access(for: deviceID)
            let ticket = try gate.admission(deviceID: deviceID, generation: access.generation, permission: .respond)
            if change == 0 { try await controller.setPermissions([.read], for: deviceID) }
            if change == 1 { try await controller.setSharing(false) }
            if change == 2 { gate.revokeIdentity(deviceID) }
            #expect(throws: RuntimeAdmissionDenied.self) {
                try ticket.commit { count.increment(); return .init(commandID: UUID(), payloadHash: "", acceptedRevision: 1, runID: UUID()) }
            }
        }
        #expect(count.value == 0)
    }
    @Test func completedTransactionSurvivesLaterRevokeAndBodyFailureIsUnchanged() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root)
        try await controller.setPermissions([.read, .respond], for: deviceID); try await controller.setSharing(true)
        let ticket = try gate.admission(deviceID: deviceID, generation: gate.access(for: deviceID).generation, permission: .respond)
        let receipt = RuntimeReceipt(commandID: UUID(), payloadHash: "test", acceptedRevision: 1, runID: UUID())
        let result = try ticket.commit { receipt }
        gate.revokeIdentity(deviceID)
        #expect(result == receipt)
        gate.addIdentity(deviceID)
        try await controller.setPermissions([.read, .respond], for: deviceID)
        let freshTicket = try gate.admission(deviceID: deviceID, generation: gate.access(for: deviceID).generation, permission: .respond)
        #expect(throws: RuntimeFailure.storageBlocked) { try freshTicket.commit { throw RuntimeFailure.storageBlocked } }
    }
    @Test func revocationWaitsForInProgressSynchronousTransaction() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root)
        try await controller.setPermissions([.read, .interrupt], for: deviceID); try await controller.setSharing(true)
        let ticket = try gate.admission(deviceID: deviceID, generation: gate.access(for: deviceID).generation, permission: .interrupt)
        let entered = DispatchSemaphore(value: 0), finish = DispatchSemaphore(value: 0), count = AccessCounter()
        let transaction = Task.detached {
            try ticket.commit {
                entered.signal(); finish.wait(); count.increment()
                return RuntimeReceipt(commandID: UUID(), payloadHash: "test", acceptedRevision: 1, runID: UUID())
            }
        }
        await Task.detached { waitForAccessBarrier(entered) }.value
        let revoke = Task.detached { gate.revokeIdentity(self.deviceID) }
        finish.signal()
        _ = try await transaction.value; await revoke.value
        #expect(count.value == 1)
        #expect(throws: RuntimeAdmissionDenied.self) { try ticket.commit { Issue.record("Body after revoke"); throw RuntimeFailure.conflict } }
    }
    @Test func persistedPolicyRestoresAliasButNeverSharingAndRejectsWrongWorkspace() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root)
        try await controller.setPermissions([.read, .respond], for: deviceID); try await controller.setSharing(true)
        let restartedGate = WorkspaceAccessGate(storageID: gate.storageID, workspaceID: gate.workspaceID)
        let restored = try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID,
            alias: "ignored", gate: restartedGate)
        #expect(restored.alias == "공개 별칭"); #expect(!restartedGate.isSharing)
        #expect(await restored.policies().count == 1)
        let wrong = WorkspaceAccessGate(storageID: gate.storageID, workspaceID: UUID())
        #expect(throws: (any Error).self) { try WorkspaceAccessController(directory: root, storageID: wrong.storageID, workspaceID: wrong.workspaceID, alias: "test", gate: wrong) }
    }
    @Test func unsafeVersionDuplicateKeysAndDeviceCapacityFailClosed() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root)
        for i in 0..<16 { try await controller.setPermissions([.read], for: String(format: "%064x", i)) }
        await #expect(throws: PairingError.capacity) { try await controller.setPermissions([.read], for: deviceID) }
        let file = root.appendingPathComponent("access.json"), original = try Data(contentsOf: file)
        var object = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        object["version"] = 99
        try PrivateFiles.write(JSONSerialization.data(withJSONObject: object), to: file)
        #expect(throws: (any Error).self) { try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID, alias: "test", gate: gate) }
        let duplicate = Data(("{\"version\":1," + String(decoding: original, as: UTF8.self).dropFirst()).utf8)
        try PrivateFiles.write(duplicate, to: file)
        #expect(throws: (any Error).self) { try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID, alias: "test", gate: gate) }
        #expect(throws: (any Error).self) { try StrictJSONKeys.validate(Data(#"{"read":1,"\u0072ead":2}"#.utf8)) }
    }
    @Test func failedPolicySaveClosesAllTicketsAndStopsListenerBeforeReportingFailure() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let stopped = AccessCounter(), (gate, controller) = try setup(root, failure: { stopped.increment() })
        try await controller.setPermissions([.read, .respond], for: deviceID); try await controller.setSharing(true)
        let ticket = try gate.admission(deviceID: deviceID, generation: gate.access(for: deviceID).generation, permission: .respond)
        let file = root.appendingPathComponent("access.json")
        try FileManager.default.removeItem(at: file); try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        await #expect(throws: PairingError.storage) { try await controller.setPermissions([.read], for: deviceID) }
        #expect(stopped.value == 1); #expect(gate.isBlocked); #expect(!gate.isSharing)
        #expect(throws: RuntimeAdmissionDenied.self) { try ticket.commit { throw RuntimeFailure.conflict } }
        await #expect(throws: PairingError.storage) { try await controller.setSharing(true) }
    }
    @Test func corruptPolicyReloadImmediatelyClosesPreviouslyEnabledGate() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root), stopped = AccessCounter()
        try await controller.setPermissions([.read], for: deviceID); try await controller.setSharing(true)
        try PrivateFiles.write(Data("invalid".utf8), to: root.appendingPathComponent("access.json"))
        #expect(throws: (any Error).self) {
            try WorkspaceAccessController(directory: root, storageID: gate.storageID, workspaceID: gate.workspaceID,
                alias: "test", gate: gate, onFailure: { stopped.increment() })
        }
        #expect(!gate.isSharing); #expect(gate.isBlocked); #expect(stopped.value == 1)
    }

    @Test func offThenOnNeverRevivesOldAdmissionOrSignedEnvelopeGeneration() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let (gate, controller) = try setup(root)
        try await controller.setPermissions([.read, .respond], for: deviceID); try await controller.setSharing(true)
        let old = try gate.access(for: deviceID)
        let ticket = try gate.admission(deviceID: deviceID, generation: old.generation, permission: .respond)
        try await controller.setSharing(false); try await controller.setSharing(true)
        #expect(try gate.access(for: deviceID).generation != old.generation)
        #expect(throws: RuntimeAdmissionDenied.self) {
            try ticket.commit { RuntimeReceipt(commandID: UUID(), payloadHash: "test", acceptedRevision: 1, runID: UUID()) }
        }
        #expect(throws: RuntimeFailure.accessChanged) { try gate.admission(deviceID: deviceID, generation: old.generation, permission: .respond) }
    }

    @Test func shutdownInvalidationRejectsQueuedReenableWithoutFailureCallback() async throws {
        let root = try helpers.directory(); defer { try? FileManager.default.removeItem(at: root) }
        let failures = AccessCounter(), (gate, controller) = try setup(root, failure: { failures.increment() })
        try await controller.setPermissions([.read, .respond], for: deviceID); try await controller.setSharing(true)
        let ticket = try gate.admission(deviceID: deviceID, generation: gate.access(for: deviceID).generation, permission: .respond)
        gate.invalidateForShutdown()
        await #expect(throws: PairingError.storage) { try await controller.setSharing(true) }
        #expect(throws: RuntimeAdmissionDenied.self) {
            try ticket.commit { Issue.record("Shutdown body must not run"); throw RuntimeFailure.conflict }
        }
        #expect(!gate.isSharing); #expect(gate.isBlocked); #expect(failures.value == 0)
    }

}
