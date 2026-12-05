import Foundation
import SwiftUI

final class AppState: ObservableObject {
    private static let appliedAssetKey = "yg_applied_app_asset_stamp"

    @Published var status: DeviceStatus?
    @Published var tweaks: TweaksConfig = TweaksConfig()
    @Published var savedTweaks: TweaksConfig = TweaksConfig()
    @Published var isLoading: Bool = false
    @Published var isApplying: Bool = false
    @Published var errorMessage: String?
    @Published var infoBanner: String?

    @Published var releases: [GitHubRelease] = []
    @Published var isLoadingReleases: Bool = false
    @Published var releasesError: String?
    @Published var isUpdatingApp: Bool = false
    @Published var updateStatusText: String?
    @Published var pendingRestartVersion: String?
    @Published var showRestartAlert: Bool = false

    private static let senderNameKey = "yg_chat_sender_name"

    @Published var chatItems: [ChatItem] = []
    @Published var senderName: String = UserDefaults.standard.string(forKey: "yg_chat_sender_name") ?? ""
    @Published var isLoadingMessages: Bool = false
    @Published var isSendingMessage: Bool = false
    @Published var messagesError: String?

    private var lastAutoCheckDate: Date = .distantPast

    var hasUnsavedChanges: Bool {
        tweaks != savedTweaks
    }

    var needsBackboardRestart: Bool {
        tweaks.visualizeTouches != savedTweaks.visualizeTouches ||
        tweaks.hideRespringLogo != savedTweaks.hideRespringLogo ||
        tweaks.alwaysOnDisplay != savedTweaks.alwaysOnDisplay
    }

    private func assetStamp(release: GitHubRelease, asset: GitHubAsset) -> String {
        "\(release.tagName)|\(asset.id ?? 0)|\(asset.updatedAt ?? "")|\(asset.size)"
    }

    private func compareVersions(_ a: String, _ b: String) -> Int {
        let pa = a.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0) ?? 0 }
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va > vb ? 1 : -1 }
        }
        return 0
    }

    private func parseISO8601(_ s: String?) -> Date? {
        guard let s = s, !s.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: s) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: s)
    }

    func isUpdateAvailable(release: GitHubRelease, asset: GitHubAsset) -> Bool {
        if pendingRestartVersion != nil {
            return false
        }
        let stamp = assetStamp(release: release, asset: asset)
        let applied = UserDefaults.standard.string(forKey: Self.appliedAssetKey) ?? ""
        if applied == stamp {
            return false
        }
        let verCmp = compareVersions(release.tagName, YIGITZRA1N_APP_VERSION)
        if verCmp > 0 {
            return true
        }
        if verCmp < 0 {
            return false
        }
        if let remoteDate = parseISO8601(asset.updatedAt), YIGITZRA1N_BUILD_EPOCH > 0 {
            return remoteDate.timeIntervalSince1970 > YIGITZRA1N_BUILD_EPOCH + 120
        }
        return false
    }

    private func shouldAutoInstall(release: GitHubRelease, asset: GitHubAsset, stamp: String) -> Bool {
        if isUpdateAvailable(release: release, asset: asset) {
            return true
        }
        if compareVersions(release.tagName, YIGITZRA1N_APP_VERSION) <= 0 {
            UserDefaults.standard.set(stamp, forKey: Self.appliedAssetKey)
        }
        return false
    }

    func restartAppNow() {
        showRestartAlert = false
        DispatchQueue.global(qos: .userInitiated).async {
            HelperBridge.shared.relaunchApp()
            usleep(150000)
            exit(0)
        }
    }

    func checkForAutoUpdate(force: Bool = false) {
        if isUpdatingApp || isLoadingReleases { return }
        if !force && Date().timeIntervalSince(lastAutoCheckDate) < 30 { return }
        lastAutoCheckDate = Date()
        isLoadingReleases = true
        NetworkService.shared.fetchReleases { result in
            DispatchQueue.main.async {
                self.isLoadingReleases = false
                guard case .success(let list) = result else { return }
                self.releases = list
                for rel in list {
                    if let asset = rel.assets.first(where: { $0.name == "yigitzra1n-app.zip" }) {
                        let stamp = self.assetStamp(release: rel, asset: asset)
                        if self.shouldAutoInstall(release: rel, asset: asset, stamp: stamp) {
                            self.performSelfUpdate(release: rel, asset: asset, auto: true)
                        }
                        break
                    }
                }
            }
        }
    }

    func refreshStatus(attempt: Int = 0) {
        if isLoading && attempt == 0 { return }
        isLoading = true
        if attempt == 0 { errorMessage = nil }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let st = try HelperBridge.shared.fetchStatus()
                DispatchQueue.main.async {
                    self.status = st
                    self.tweaks = st.tweaks
                    self.savedTweaks = st.tweaks
                    self.errorMessage = nil
                    self.isLoading = false
                }
            } catch {
                if attempt < 1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        self.refreshStatus(attempt: attempt + 1)
                    }
                    return
                }
                DispatchQueue.main.async {
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }

    func applyChanges(respringAfter: Bool) {
        guard !isApplying else { return }
        let cfg = tweaks
        let needBB = needsBackboardRestart
        isApplying = true
        errorMessage = nil
        infoBanner = nil
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let res = try HelperBridge.shared.applyTweaks(cfg)
                DispatchQueue.main.async {
                    self.isApplying = false
                    if res.ok {
                        self.savedTweaks = cfg
                        self.infoBanner = respringAfter ? "Tweaks applied, restarting SpringBoard..." : "Tweaks saved."
                        if respringAfter {
                            DispatchQueue.global(qos: .userInitiated).async {
                                HelperBridge.shared.respring(withBackboard: needBB)
                            }
                        } else {
                            self.refreshStatus()
                        }
                    } else {
                        self.errorMessage = res.error ?? "Failed to apply tweaks"
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.isApplying = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func resetAllAndRespring() {
        isApplying = true
        errorMessage = nil
        infoBanner = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let res = HelperBridge.shared.resetAll()
            DispatchQueue.main.async {
                self.isApplying = false
                if res.ok {
                    self.infoBanner = "Restored defaults, restarting SpringBoard..."
                    DispatchQueue.global(qos: .userInitiated).async {
                        HelperBridge.shared.respring(withBackboard: true)
                    }
                } else {
                    self.errorMessage = res.error ?? "Reset failed"
                }
            }
        }
    }

    func triggerRespring(withBackboard: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            HelperBridge.shared.respring(withBackboard: withBackboard)
        }
    }

    func loadReleases() {
        isLoadingReleases = true
        releasesError = nil
        NetworkService.shared.fetchReleases { result in
            DispatchQueue.main.async {
                self.isLoadingReleases = false
                switch result {
                case .success(let list):
                    self.releases = list
                case .failure(let err):
                    self.releasesError = err.localizedDescription
                }
            }
        }
    }

    func performSelfUpdate(release: GitHubRelease, asset: GitHubAsset, auto: Bool = false) {
        guard !isUpdatingApp else { return }
        let stamp = assetStamp(release: release, asset: asset)
        isUpdatingApp = true
        releasesError = nil
        updateStatusText = auto ? "Updating yigitzra1n (\(release.tagName))..." : "Downloading update..."
        infoBanner = updateStatusText
        NetworkService.shared.downloadFile(from: asset.browserDownloadUrl) { result in
            switch result {
            case .failure(let err):
                DispatchQueue.main.async {
                    self.isUpdatingApp = false
                    self.updateStatusText = nil
                    if !auto {
                        self.infoBanner = nil
                        self.releasesError = err.localizedDescription
                    } else {
                        self.infoBanner = nil
                    }
                }
            case .success(let localUrl):
                DispatchQueue.main.async {
                    self.updateStatusText = "Installing update..."
                    self.infoBanner = "Installing update..."
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    let res = HelperBridge.shared.selfUpdate(zipPath: localUrl.path)
                    try? FileManager.default.removeItem(at: localUrl)
                    DispatchQueue.main.async {
                        if res.ok {
                            UserDefaults.standard.set(stamp, forKey: Self.appliedAssetKey)
                            UserDefaults.standard.synchronize()
                            self.isUpdatingApp = false
                            self.pendingRestartVersion = release.tagName
                            self.updateStatusText = "Update \(release.tagName) installed."
                            self.infoBanner = "Update \(release.tagName) installed. Restart the app to apply it."
                            self.showRestartAlert = true
                        } else {
                            self.isUpdatingApp = false
                            self.updateStatusText = nil
                            self.infoBanner = nil
                            if !auto {
                                self.releasesError = res.error ?? "Failed to install update"
                            }
                        }
                    }
                }
            }
        }
    }

    func updateSenderName(_ name: String) {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        senderName = clean
        UserDefaults.standard.set(clean, forKey: Self.senderNameKey)
    }

    func loadMessages(silent: Bool = false) {
        guard let cid = status?.deviceClientId, !cid.isEmpty else { return }
        if !silent {
            isLoadingMessages = true
            messagesError = nil
        }
        NetworkService.shared.fetchMessages(clientId: cid) { result in
            DispatchQueue.main.async {
                if !silent {
                    self.isLoadingMessages = false
                }
                switch result {
                case .success(let (list, remoteName)):
                    if self.chatItems.count != list.count || self.chatItems.last?.uid != list.last?.uid || self.chatItems.last?.text != list.last?.text {
                        self.chatItems = list
                    }
                    self.messagesError = nil
                    if self.senderName.isEmpty && !remoteName.isEmpty {
                        self.updateSenderName(remoteName)
                    }
                case .failure(let err):
                    if !silent {
                        self.messagesError = err.localizedDescription
                    }
                }
            }
        }
    }

    func sendMessage(text: String, onDone: @escaping (Bool) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            messagesError = "Message must be at least 2 characters."
            onDone(false)
            return
        }
        isSendingMessage = true
        messagesError = nil
        let nameToSend = senderName
        let dispatchSend: (DeviceStatus) -> Void = { st in
            NetworkService.shared.sendMessage(
                clientId: st.deviceClientId,
                text: trimmed,
                iosVersion: st.iosVersion,
                board: st.board,
                senderName: nameToSend
            ) { result in
                DispatchQueue.main.async {
                    self.isSendingMessage = false
                    switch result {
                    case .success:
                        self.loadMessages()
                        onDone(true)
                    case .failure(let err):
                        self.messagesError = err.localizedDescription
                        onDone(false)
                    }
                }
            }
        }
        if let st = status, !st.deviceClientId.isEmpty {
            dispatchSend(st)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let st = try HelperBridge.shared.fetchStatus()
                DispatchQueue.main.async {
                    self.status = st
                    self.tweaks = st.tweaks
                    self.savedTweaks = st.tweaks
                    dispatchSend(st)
                }
            } catch {
                DispatchQueue.main.async {
                    self.isSendingMessage = false
                    self.messagesError = "Could not read device ID: \(error.localizedDescription)"
                    onDone(false)
                }
            }
        }
    }
}
