import SwiftUI
import UIKit

enum YGTheme {
    static let bg = Color.black
    static let card = Color(red: 0.08, green: 0.08, blue: 0.095)
    static let border = Color.white.opacity(0.09)
    static let primary = Color(red: 0.96, green: 0.96, blue: 0.97)
    static let secondary = Color(red: 0.56, green: 0.56, blue: 0.60)
    static let accent = Color(red: 0.25, green: 0.82, blue: 0.52)
    static let warn = Color(red: 0.95, green: 0.68, blue: 0.22)
    static let danger = Color(red: 0.94, green: 0.30, blue: 0.30)
}

struct BrandHeaderView: View {
    let status: DeviceStatus?
    let isLoading: Bool
    let onRefresh: () -> Void

    private static let cachedLogo: UIImage? = {
        if let p = Bundle.main.path(forResource: "yigitzra1n_logo", ofType: "png") {
            return UIImage(contentsOfFile: p)
        }
        return nil
    }()

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let img = Self.cachedLogo {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 210, maxHeight: 46)
                } else {
                    Text("yigitzra1n")
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundColor(YGTheme.primary)
                }

                HStack {
                    Spacer()
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(YGTheme.secondary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
            }

            if let st = status {
                HStack(spacing: 8) {
                    Text("iPhone 6s")
                    Text("·")
                    Text(st.board)
                    Text("·")
                    Text("iOS \(st.iosVersion)")
                }
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(YGTheme.secondary)
            } else if isLoading {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.75)
                    Text("Cihaz bilgisi okunuyor...")
                }
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(YGTheme.secondary)
            } else {
                Button(action: onRefresh) {
                    Label("Cihaz bilgisi alınamadı — Yenile", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundColor(YGTheme.warn)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(YGTheme.bg)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(YGTheme.border)
                .frame(height: 0.5)
        }
    }
}

struct FeaturesView: View {
    @EnvironmentObject var state: AppState
    @State private var showResetAlert = false

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var hasDynamicIsland: Binding<Bool> {
        Binding(
            get: { state.tweaks.dynamicIslandSubtype == 2556 || state.tweaks.dynamicIslandSubtype == 2796 },
            set: { enabled in
                if enabled {
                    state.tweaks.dynamicIslandSubtype = 2556
                    state.tweaks.fixDiCorners = true
                    state.tweaks.compactDi = true
                    state.tweaks.homeSafeArea = true
                    state.tweaks.statusBarStyle = "dynamic_split"
                } else {
                    state.tweaks.dynamicIslandSubtype = 0
                    state.tweaks.fixDiCorners = false
                    state.tweaks.compactDi = false
                    state.tweaks.homeSafeArea = false
                    state.tweaks.statusBarStyle = ""
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                BrandHeaderView(status: state.status, isLoading: state.isLoading) {
                    state.refreshStatus()
                }

                List {

                if let err = state.errorMessage {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(YGTheme.danger)
                            Text(err)
                                .font(.footnote)
                                .foregroundColor(YGTheme.primary)
                        }
                        .listRowBackground(YGTheme.card)
                    }
                }

                if let banner = state.infoBanner {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(YGTheme.accent)
                            Text(banner)
                                .font(.footnote)
                                .foregroundColor(YGTheme.primary)
                        }
                        .listRowBackground(YGTheme.card)
                    }
                }

                Section {
                    Toggle(isOn: hasDynamicIsland) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Dinamik Ada", systemImage: "capsule.inset.filled")
                            Text("iPhone 6s'te Dinamik Ada ve uyarlanmış durum çubuğu")
                                .font(.caption2)
                                .foregroundColor(YGTheme.secondary)
                        }
                    }
                    .listRowBackground(YGTheme.card)

                    if state.tweaks.dynamicIslandSubtype == 2556 || state.tweaks.dynamicIslandSubtype == 2796 {
                        Picker(selection: $state.tweaks.dynamicIslandSubtype) {
                            Text("iPhone 14 Pro (2556)").tag(2556)
                            Text("iPhone 14 Pro Max (2796)").tag(2796)
                        } label: {
                            Label("Ada Profili", systemImage: "rectangle.compress.vertical")
                        }
                        .listRowBackground(YGTheme.card)

                        Toggle(isOn: $state.tweaks.fixDiCorners) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("Ada Köşe Düzeltmesi", systemImage: "square.on.circle")
                                Text("Boştaki kare kutu görünümünü pürüzsüz oval yapar")
                                    .font(.caption2)
                                    .foregroundColor(YGTheme.secondary)
                            }
                        }
                        .listRowBackground(YGTheme.card)

                        Toggle(isOn: $state.tweaks.compactDi) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("Kompakt Ada (iPhone 18 Pro)", systemImage: "capsule.portrait.inset.filled")
                                Text("Daha ince ve dar Dinamik Ada (96x32 pt)")
                                    .font(.caption2)
                                    .foregroundColor(YGTheme.secondary)
                            }
                        }
                        .listRowBackground(YGTheme.card)

                        Toggle(isOn: $state.tweaks.homeSafeArea) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("Ana Ekran Üst Boşluğu", systemImage: "rectangle.inset.topthird.filled")
                                Text("Ana ekran simge ve widget'larını adanın altına alır")
                                    .font(.caption2)
                                    .foregroundColor(YGTheme.secondary)
                            }
                        }
                        .listRowBackground(YGTheme.card)

                        Toggle(isOn: $state.tweaks.diInScreenshots) {
                            Label("Ekran Görüntüsünde Göster", systemImage: "camera.viewfinder")
                        }
                        .listRowBackground(YGTheme.card)

                        Picker(selection: $state.tweaks.statusBarStyle) {
                            Text("Klasik (iPhone 6s)").tag("")
                            Text("Dinamik Ada (Split)").tag("dynamic_split")
                        } label: {
                            Label("Durum Çubuğu Stili", systemImage: "menubar.rectangle")
                        }
                        .listRowBackground(YGTheme.card)
                    }
                } header: {
                    Text("Dinamik Ada")
                } footer: {
                    Text("Dinamik Ada kapatıldığında durum çubuğu otomatik olarak normal çerçeveli iPhone stiline döner.")
                }

                Section {
                    Toggle(isOn: $state.tweaks.tapToWake) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Tap to Wake", systemImage: "hand.tap")
                            Text("Deneysel — iPhone 6s paneli uykuda dokunmayı desteklemeyebilir")
                                .font(.caption2)
                                .foregroundColor(YGTheme.secondary)
                        }
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.alwaysOnDisplay) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Hep Açık Ekran (AOD)", systemImage: "moon.stars")
                            Text("Ayarlar > Ekran ve Parlaklık altında açılır (LCD ekranda pil tüketimini artırır)")
                                .font(.caption2)
                                .foregroundColor(YGTheme.secondary)
                        }
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.stageManager) {
                        Label("Stage Manager (Deneysel)", systemImage: "squares.leading.rectangle")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.ipadApps) {
                        Label("iPad Uygulamaları Desteği", systemImage: "ipad")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.disableShutter) {
                        Label("Deklanşör Sesini Kapat", systemImage: "speaker.slash")
                    }
                    .listRowBackground(YGTheme.card)
                } header: {
                    Text("Donanım ve MobileGestalt")
                }

                Section {
                    HStack {
                        Text("Kilit Alt Metni")
                            .foregroundColor(YGTheme.secondary)
                        TextField("Boş (kapalı)", text: $state.tweaks.lockscreenFootnote)
                            .multilineTextAlignment(.trailing)
                    }
                    .listRowBackground(YGTheme.card)

                    HStack {
                        Text("Model Adı")
                            .foregroundColor(YGTheme.secondary)
                        TextField(state.tweaks.origModelName, text: $state.tweaks.modelName)
                            .multilineTextAlignment(.trailing)
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.showBuildNumber) {
                        Label("Durum Çubuğunda Build No", systemImage: "number")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.disableSecondsHand) {
                        Label("Saat Saniye İbresini Kapat", systemImage: "clock")
                    }
                    .listRowBackground(YGTheme.card)
                } header: {
                    Text("Durum Çubuğu ve Kilit Ekranı")
                }

                Section {
                    Toggle(isOn: $state.tweaks.dontLockAfterRespring) {
                        Label("Respring Sonrası Kilitleme", systemImage: "lock.open")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.dontDimOnAc) {
                        Label("Şarjda Ekranı Karartma", systemImage: "bolt.fill")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.hideLowPowerAlerts) {
                        Label("Düşük Pil Uyarılarını Gizle", systemImage: "battery.25")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.neverBreadcrumb) {
                        Label("Geri Dönüş Çubuğunu Gizle", systemImage: "arrow.uturn.backward")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.hideRespringLogo) {
                        Label("Respring Logosunu Gizle", systemImage: "eye.slash")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.metalHud) {
                        Label("Metal Performans HUD", systemImage: "gauge.medium")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.visualizeTouches) {
                        Label("Dokunuşları Görselleştir", systemImage: "dot.circle.and.hand.point.up.left.fill")
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.disableThermalThrottling) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Termal Kısıtlamayı Kapat", systemImage: "flame.slash")
                            Text("Isınmada CPU ve parlaklık kısmasını kaldırır (95°C koruması kalır)")
                                .font(.caption2)
                                .foregroundColor(YGTheme.secondary)
                        }
                    }
                    .listRowBackground(YGTheme.card)

                    Toggle(isOn: $state.tweaks.disableOta) {
                        Label("OTA Güncellemelerini Engelle", systemImage: "shield.lefthalf.filled")
                    }
                    .listRowBackground(YGTheme.card)
                } header: {
                    Text("SpringBoard ve Sistem")
                }

                Section {
                    Button {
                        state.applyChanges(respringAfter: true)
                    } label: {
                        HStack {
                            Spacer()
                            if state.isApplying {
                                ProgressView()
                                    .tint(.black)
                            } else {
                                Label(
                                    state.needsBackboardRestart ? "Uygula ve Ekranı Yenile" : "Uygula ve Respring",
                                    systemImage: "checkmark.seal.fill"
                                )
                                .font(.headline)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }
                    .disabled(state.isApplying)
                    .foregroundColor(.black)
                    .listRowBackground(YGTheme.primary)

                    Button {
                        state.triggerRespring(withBackboard: false)
                    } label: {
                        Label("Yalnız Respring", systemImage: "arrow.clockwise")
                            .foregroundColor(YGTheme.primary)
                    }
                    .listRowBackground(YGTheme.card)

                    Button(role: .destructive) {
                        showResetAlert = true
                    } label: {
                        Label("Tüm Ayarları Orijinale Sıfırla", systemImage: "arrow.counterclockwise")
                            .foregroundColor(YGTheme.danger)
                    }
                    .listRowBackground(YGTheme.card)
                }
                }
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .background(YGTheme.bg)
            }
            .background(YGTheme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Kapat") {
                        dismissKeyboard()
                    }
                    .foregroundColor(YGTheme.primary)
                }
            }
            .alert("Orijinale Sıfırla", isPresented: $showResetAlert) {
                Button("İptal", role: .cancel) {}
                Button("Sıfırla ve Yenile", role: .destructive) {
                    state.resetAllAndRespring()
                }
            } message: {
                Text("MobileGestalt yedeği geri yüklenecek, tüm özel SpringBoard ve çözünürlük ayarları kaldırılacak.")
            }
        }
    }
}
