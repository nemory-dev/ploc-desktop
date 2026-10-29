import AppKit
import PairingCore
import SwiftUI

struct MobileConnectionView: View {
    @ObservedObject var model: ConnectedWorkspaceCoordinator
    var openWorkspace: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var repository = ""
    @State private var codex = ""
    @State private var node = ""
    @State private var rg = ""
    @State private var alias = "연결 작업 공간"
    @State private var bind = ""
    @State private var registrationError: String?
    @State private var confirmIdentityReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Android 연결").font(.title2.bold())
                Spacer()
                if model.isBusy { ProgressView().controlSize(.small) }
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.ownsEngine {
                        Text(model.alias).font(.headline)
                        Text(verbatim: model.configuration?.repository.path ?? "").font(.caption).textSelection(.enabled)
                        HStack {
                            Text(model.isSharing ? "공유 ON · 허용 기기만 조회·제어" : "공유 OFF · Mac 실행과 기록 유지")
                            Spacer()
                            Button("연결 작업 열기") { openWorkspace(); dismiss() }
                        }
                        Text("이 공간의 새 Codex 작업만 연결합니다. 기존 로컬·병렬 기록은 기존 화면에서 계속 사용합니다.")
                            .font(.callout).foregroundStyle(.secondary)
                        Divider()
                        if #available(macOS 15.0, *) { sharingControls }
                        else { Text("Android LAN 연결은 macOS 15 이상에서 사용할 수 있습니다. 기존 작업과 Mac 실행은 계속 사용할 수 있습니다.") }
                    } else { registration }
                    if let error = model.errorMessage ?? registrationError { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                    if let error = model.connectionError { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                    Text(verbatim: model.storageDirectory.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(width: 780, height: 740)
        .task {
            while !Task.isCancelled {
                await model.refreshDevices()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        .confirmationDialog("연결 신원을 새로 만들까요?", isPresented: $confirmIdentityReset, titleVisibility: .visible) {
            Button("기기 공유 해제 후 새 신원 준비", role: .destructive) { Task { await model.resetConnectionIdentity() } }
            Button("취소", role: .cancel) {}
        } message: {
            Text("등록 기기의 공유 권한을 해제합니다. 이전 연결 신원은 보호된 로컬 폴더에 보관하며 작업 기록은 유지합니다. 공유를 다시 켜고 새 QR로 기기 등록과 권한을 확인하세요.")
        }
    }
    private var registration: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("새 연결 작업 공간").font(.headline)
            Text("기존 작업은 옮기지 않습니다. 등록만으로 CLI를 실행하거나 공유를 켜지 않습니다.")
            pathRow("Git 프로젝트", value: $repository, directories: true)
            pathRow("Codex CLI", value: $codex, directories: false)
            TextField("기기에 표시할 별칭", text: $alias).textFieldStyle(.roundedBorder)
            DisclosureGroup("선택: CLI가 사용하는 Node·rg 위치") {
                pathRow("Node", value: $node, directories: false)
                pathRow("rg", value: $rg, directories: false)
                Text("Codex가 Node shim이면 Node 실행 파일도 선택하세요. 셸 설정을 읽거나 CLI를 설치하지 않습니다.").font(.caption).foregroundStyle(.secondary)
            }
            Button("새 연결 작업 공간 등록") {
                Task {
                    do {
                        var tools: [String: String] = ["git": "/usr/bin/git"]
                        if !node.isEmpty { tools["node"] = node }
                        if !rg.isEmpty { tools["rg"] = rg }
                        try await model.register(repository: URL(fileURLWithPath: repository), codex: URL(fileURLWithPath: codex), alias: alias, toolPaths: tools)
                        registrationError = nil
                    } catch { registrationError = error.localizedDescription }
                }
            }.buttonStyle(.borderedProminent)
                .disabled(model.isBusy || !repository.hasPrefix("/") || !codex.hasPrefix("/") || alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.disabled(model.isBusy || model.launchRestriction != nil)
    }
    private func pathRow(_ title: String, value: Binding<String>, directories: Bool) -> some View {
        HStack {
            TextField(title, text: value).textFieldStyle(.roundedBorder)
            Button("선택…") {
                let panel = NSOpenPanel(); panel.canChooseDirectories = directories; panel.canChooseFiles = !directories
                panel.allowsMultipleSelection = false; panel.message = title + " 위치를 선택하세요."
                if panel.runModal() == .OK, let url = panel.url { value.wrappedValue = url.path }
            }
        }
    }
    @available(macOS 15.0, *) private var sharingControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.isSharing {
                HStack {
                    Text(model.endpoint ?? "").textSelection(.enabled)
                    Spacer()
                    Button("공유 끄기") { Task { await model.stopSharing() } }.disabled(model.isBusy)
                }
                Text("공유하면 목표·출력·앞으로 만드는 작업이 허용 기기에 전송됩니다. 출력 본문에 경로나 비밀값이 포함될 수 있습니다. 승인·질문 응답과 중단은 기기별로 따로 허용합니다.")
                    .font(.callout).foregroundStyle(.secondary)
                if let image = model.qrImage {
                    let side = PairingQRLayout.side(moduleCount: model.qrModules, displayScale: displayScale)
                    Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                        .frame(width: side, height: side).padding(12).background(.white)
                }
                Text(model.qrExpiresAt.map { $0 > Date() ? "QR은 2분 동안 한 번 사용할 수 있습니다." : "QR이 만료됐습니다. 새 QR을 만드세요." } ?? "새 QR을 만드세요.")
                    .font(.caption)
                Button("새 QR 만들기") { Task { await model.renewQR() } }.disabled(model.isBusy)
                if let fingerprint = model.hostFingerprint { Text("Mac 지문: " + fingerprint).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
            } else {
                TextField("Mac Wi-Fi IPv4 주소 (예: 192.168.0.10)", text: $bind).textFieldStyle(.roundedBorder)
                Text("Android와 Mac을 같은 Wi-Fi에 연결하세요. 앱을 다시 켜면 공유는 OFF입니다.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("LAN 공유 켜기") { Task { await model.startSharing(bind: bind) } }.buttonStyle(.borderedProminent).disabled(model.isBusy || bind.isEmpty)
                    Button("IP·인증서 변경: 신원 새로 만들기…") { confirmIdentityReset = true }.disabled(model.isBusy)
                }
            }
            if !model.pendingDevices.isEmpty {
                Divider(); Text("기기 등록 대기").font(.headline)
                ForEach(model.pendingDevices) { device in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(device.name)
                        Text(device.id).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        HStack {
                            Button("지문 확인 후 기기 등록") { Task { await model.approveDevice(device.id) } }
                            Button("거절") { Task { await model.rejectDevice(device.id) } }
                        }.disabled(model.isBusy)
                    }
                }
                Text("기기 등록만으로 작업 조회를 허용하지 않습니다.").font(.caption).foregroundStyle(.secondary)
            }
            if !model.devices.isEmpty {
                Divider(); Text("등록 기기 · 이 공간의 공유 권한").font(.headline)
                ForEach(model.devices) { device in
                    ConnectedDevicePermissions(device: device, permissions: model.devicePermissions[device.id] ?? [],
                        lastRead: model.lastReads[device.id], model: model)
                }
            }
        }
    }
}

private struct ConnectedDevicePermissions: View {
    let device: DeviceGrant
    let permissions: Set<WorkspacePermission>
    let lastRead: Date?
    @ObservedObject var model: ConnectedWorkspaceCoordinator
    @State private var read = false
    @State private var respond = false
    @State private var interrupt = false
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(device.name).font(.headline)
            Text(device.id).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Text(permissions.contains(.read) ? "저장됨: 조회" + (permissions.contains(.respond) ? " · 응답" : "") + (permissions.contains(.interrupt) ? " · 중단" : "") : "등록됨 · 작업 공유 미설정")
                .font(.caption).foregroundStyle(.secondary)
            Text(lastRead.map { "최종 조회: " + $0.formatted(date: .omitted, time: .standard) } ?? "최종 조회 없음").font(.caption)
            Toggle("목표·출력과 앞으로 만드는 작업 조회", isOn: $read)
            Toggle("승인·질문 응답", isOn: $respond).disabled(!read)
            Toggle("현재 실행 중단", isOn: $interrupt).disabled(!read)
            HStack {
                Button("권한 저장") {
                    Task {
                        var selected: Set<WorkspacePermission> = []
                        if read { selected.insert(.read) }
                        if respond && read { selected.insert(.respond) }
                        if interrupt && read { selected.insert(.interrupt) }
                        await model.savePermissions(selected, for: device.id)
                    }
                }.disabled(selection == permissions)
                Button("기기 등록·공유 회수", role: .destructive) { Task { await model.revokeDevice(device.id) } }
            }
        }.padding(.vertical, 10).disabled(model.isBusy)
            .onAppear { applySaved() }
            .onChange(of: permissions) { _, _ in applySaved() }
            .onChange(of: read) { _, value in if !value { respond = false; interrupt = false } }
    }
    private var selection: Set<WorkspacePermission> {
        var value: Set<WorkspacePermission> = []
        if read { value.insert(.read); if respond { value.insert(.respond) }; if interrupt { value.insert(.interrupt) } }
        return value
    }
    private func applySaved() {
        read = permissions.contains(.read); respond = permissions.contains(.respond); interrupt = permissions.contains(.interrupt)
    }
}
