import SwiftUI
import UniformTypeIdentifiers

struct WallpapersView: View {
    @EnvironmentObject var state: AppState
    @State private var showPicker = false
    @State private var isWorking = false
    @State private var feedback: String?
    @State private var isError = false
    @State private var pendingUnsafePath: String?
    @State private var showUnsafeAlert = false
    @State private var showResetConfirm = false
    @State private var pendingResetMode = "collections"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showPicker = true
                    } label: {
                        HStack {
                            Spacer()
                            if isWorking {
                                ProgressView()
                                    .tint(.black)
                            } else {
                                Label(".tendies Duvar Kağıdı Yükle", systemImage: "square.and.arrow.down.fill")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }
                    .disabled(isWorking)
                    .foregroundColor(.black)
                    .listRowBackground(YGTheme.primary)
                } header: {
                    Text("PosterBoard (iOS 16 · v59)")
                } footer: {
                    Text("Dosyalar uygulamasından .tendies veya .zip duvar kağıdı paketi seç. Yüklendikten sonra Kilit Ekranı özelleştirme menüsündeki Koleksiyonlar veya Önerilen Fotoğraflar altında görünür.")
                }

                if let fb = feedback {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundColor(isError ? YGTheme.danger : YGTheme.accent)
                            Text(fb)
                                .font(.footnote)
                                .foregroundColor(YGTheme.primary)
                        }
                        .listRowBackground(YGTheme.card)
                    }
                }

                if let pb = state.status?.posterboard {
                    Section("Durum") {
                        rowMetric("PosterBoard Konteyneri", pb.found ? "Bulundu (v59)" : "Bulunamadı")
                        rowMetric("Collections", "\(pb.collectionsCount)")
                        rowMetric("Photos", "\(pb.photosCount)")
                        rowMetric("Mercury", "\(pb.mercuryCount)")
                        rowMetric("Gallery Cache", "\(pb.galleryCacheFiles) dosya")
                    }

                    if !pb.installedDescriptors.isEmpty {
                        Section("Yüklü Descriptor'lar (\(pb.installedDescriptors.count))") {
                            ForEach(pb.installedDescriptors) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.shortExt)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(YGTheme.primary)
                                        Text(item.uuid)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(YGTheme.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text("\(item.sizeKb) KB")
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(YGTheme.secondary)
                                    Button(role: .destructive) {
                                        deleteDescriptor(item)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundColor(YGTheme.danger)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .listRowBackground(YGTheme.card)
                            }
                        }
                    }
                }

                Section("Bakım ve Sıfırlama") {
                    Button {
                        runReset(mode: "gallery")
                    } label: {
                        Label("Galeri Önbelleğini Yenile", systemImage: "arrow.triangle.2.circlepath")
                            .foregroundColor(YGTheme.primary)
                    }
                    .listRowBackground(YGTheme.card)

                    Button(role: .destructive) {
                        pendingResetMode = "collections"
                        showResetConfirm = true
                    } label: {
                        Label("Koleksiyon Descriptor'larını Temizle", systemImage: "trash")
                            .foregroundColor(YGTheme.danger)
                    }
                    .listRowBackground(YGTheme.card)

                    Button(role: .destructive) {
                        pendingResetMode = "all"
                        showResetConfirm = true
                    } label: {
                        Label("Tüm Özel Duvar Kağıtlarını Temizle", systemImage: "xmark.bin")
                            .foregroundColor(YGTheme.danger)
                    }
                    .listRowBackground(YGTheme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(YGTheme.bg)
            .navigationTitle("Duvar Kağıdı")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        state.refreshStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(YGTheme.secondary)
                    }
                }
            }
            .fileImporter(
                isPresented: $showPicker,
                allowedContentTypes: [.item, .data, .zip],
                allowsMultipleSelection: false
            ) { result in
                handleFileSelection(result)
            }
            .alert("Veritabanı İçeren .tendies", isPresented: $showUnsafeAlert) {
                Button("İptal", role: .cancel) {
                    if let p = pendingUnsafePath { try? FileManager.default.removeItem(atPath: p) }
                    pendingUnsafePath = nil
                }
                Button("Yine de Uygula", role: .destructive) {
                    if let p = pendingUnsafePath {
                        installStagedTendies(path: p, allowUnsafe: true)
                    }
                    pendingUnsafePath = nil
                }
            } message: {
                Text("Bu paket tam PosterBoard SQLite veritabanı içeriyor. iOS 16.7.16 ile şema uyumsuzluğu olabilir; devam etmek istiyor musun?")
            }
            .alert("PosterBoard Temizle", isPresented: $showResetConfirm) {
                Button("İptal", role: .cancel) {}
                Button("Temizle", role: .destructive) {
                    runReset(mode: pendingResetMode)
                }
            } message: {
                Text("Seçili özel duvar kağıdı descriptor'ları silinecek ve PosterBoard yeniden başlatılacak.")
            }
        }
    }

    private func rowMetric(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundColor(YGTheme.secondary)
            Spacer()
            Text(value)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundColor(YGTheme.primary)
        }
        .listRowBackground(YGTheme.card)
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let err):
            feedback = err.localizedDescription
            isError = true
        case .success(let urls):
            guard let srcUrl = urls.first else { return }
            let accessed = srcUrl.startAccessingSecurityScopedResource()
            defer { if accessed { srcUrl.stopAccessingSecurityScopedResource() } }
            let rawStem = srcUrl.deletingPathExtension().lastPathComponent
            let cleanStem = rawStem.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
            let fileStem = cleanStem.isEmpty ? "yg_import_\(UUID().uuidString)" : cleanStem
            let staged = "/tmp/\(fileStem).tendies"
            do {
                let data = try Data(contentsOf: srcUrl)
                try data.write(to: URL(fileURLWithPath: staged))
                installStagedTendies(path: staged, allowUnsafe: false)
            } catch {
                feedback = "Dosya okunamadı: \(error.localizedDescription)"
                isError = true
            }
        }
    }

    private func installStagedTendies(path: String, allowUnsafe: Bool) {
        isWorking = true
        feedback = nil
        isError = false
        DispatchQueue.global(qos: .userInitiated).async {
            let res = HelperBridge.shared.installTendies(at: path, allowUnsafe: allowUnsafe)
            DispatchQueue.main.async {
                self.isWorking = false
                if res.unsafeContainer == true && !allowUnsafe {
                    self.pendingUnsafePath = path
                    self.showUnsafeAlert = true
                    return
                }
                try? FileManager.default.removeItem(atPath: path)
                if res.ok {
                    let cnt = res.installedCount ?? 0
                    self.feedback = cnt > 0
                        ? "\(cnt) duvar kağıdı yüklendi ve PosterBoard yenilendi."
                        : "Container uygulandı ve PosterBoard yenilendi."
                    self.isError = false
                    self.state.refreshStatus()
                } else {
                    self.feedback = res.error ?? "Yükleme başarısız"
                    self.isError = true
                }
            }
        }
    }

    private func deleteDescriptor(_ item: InstalledDescriptor) {
        isWorking = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = HelperBridge.shared.deleteDescriptor(ext: item.ext, uuid: item.uuid)
            DispatchQueue.main.async {
                self.isWorking = false
                if res.ok {
                    self.feedback = "Descriptor silindi."
                    self.isError = false
                    self.state.refreshStatus()
                } else {
                    self.feedback = res.error ?? "Silinemedi"
                    self.isError = true
                }
            }
        }
    }

    private func runReset(mode: String) {
        isWorking = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = HelperBridge.shared.resetPosterBoard(mode: mode)
            DispatchQueue.main.async {
                self.isWorking = false
                if res.ok {
                    self.feedback = "PosterBoard yenilendi."
                    self.isError = false
                    self.state.refreshStatus()
                } else {
                    self.feedback = res.error ?? "İşlem başarısız"
                    self.isError = true
                }
            }
        }
    }
}
