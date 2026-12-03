import Foundation
import SwiftUI

final class AppState: ObservableObject {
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

    @Published var messages: [TelemetryMessage] = []
    @Published var isLoadingMessages: Bool = false
    @Published var isSendingMessage: Bool = false
    @Published var messagesError: String?

    var hasUnsavedChanges: Bool {
        tweaks != savedTweaks
    }

    var needsBackboardRestart: Bool {
        tweaks.visualizeTouches != savedTweaks.visualizeTouches ||
        tweaks.hideRespringLogo != savedTweaks.hideRespringLogo ||
        tweaks.alwaysOnDisplay != savedTweaks.alwaysOnDisplay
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
                        self.infoBanner = respringAfter ? "Ayarlar uygulandı, ekran yenileniyor..." : "Ayarlar kaydedildi."
                        if respringAfter {
                            DispatchQueue.global(qos: .userInitiated).async {
                                HelperBridge.shared.respring(withBackboard: needBB)
                            }
                        } else {
                            self.refreshStatus()
                        }
                    } else {
                        self.errorMessage = res.error ?? "Ayarlar uygulanamadı"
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
                    self.infoBanner = "Orijinal ayarlara dönüldü, ekran yenileniyor..."
                    DispatchQueue.global(qos: .userInitiated).async {
                        HelperBridge.shared.respring(withBackboard: true)
                    }
                } else {
                    self.errorMessage = res.error ?? "Sıfırlama başarısız"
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

    func performSelfUpdate(asset: GitHubAsset) {
        isUpdatingApp = true
        releasesError = nil
        infoBanner = "Güncelleme indiriliyor..."
        NetworkService.shared.downloadFile(from: asset.browserDownloadUrl) { result in
            switch result {
            case .failure(let err):
                DispatchQueue.main.async {
                    self.isUpdatingApp = false
                    self.infoBanner = nil
                    self.releasesError = err.localizedDescription
                }
            case .success(let localUrl):
                DispatchQueue.global(qos: .userInitiated).async {
                    let res = HelperBridge.shared.selfUpdate(zipPath: localUrl.path)
                    try? FileManager.default.removeItem(at: localUrl)
                    DispatchQueue.main.async {
                        self.isUpdatingApp = false
                        if res.ok {
                            self.infoBanner = "Güncelleme kuruldu. Uygulamayı kapatıp tekrar aç."
                        } else {
                            self.infoBanner = nil
                            self.releasesError = res.error ?? "Güncelleme kurulamadı"
                        }
                    }
                }
            }
        }
    }

    func loadMessages() {
        guard let cid = status?.deviceClientId, !cid.isEmpty else { return }
        isLoadingMessages = true
        messagesError = nil
        NetworkService.shared.fetchMessages(clientId: cid) { result in
            DispatchQueue.main.async {
                self.isLoadingMessages = false
                switch result {
                case .success(let list):
                    self.messages = list
                case .failure(let err):
                    self.messagesError = err.localizedDescription
                }
            }
        }
    }

    func sendMessage(text: String, onDone: @escaping (Bool) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            messagesError = "Mesaj en az 2 karakter olmalı."
            onDone(false)
            return
        }
        isSendingMessage = true
        messagesError = nil
        let dispatchSend: (DeviceStatus) -> Void = { st in
            NetworkService.shared.sendMessage(
                clientId: st.deviceClientId,
                text: trimmed,
                iosVersion: st.iosVersion,
                board: st.board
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
                    self.messagesError = "Cihaz kimliği okunamadı: \(error.localizedDescription)"
                    onDone(false)
                }
            }
        }
    }
}
