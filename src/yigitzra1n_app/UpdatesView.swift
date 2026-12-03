import SwiftUI

struct UpdatesView: View {
    @EnvironmentObject var state: AppState

    private var latestAppAsset: (release: GitHubRelease, asset: GitHubAsset)? {
        for rel in state.releases {
            if let asset = rel.assets.first(where: { $0.name == "yigitzra1n-app.zip" }) {
                return (rel, asset)
            }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Kurulu Sürüm") {
                    rowItem("yigitzra1n App", "v\(YIGITZRA1N_APP_VERSION)")
                    if let st = state.status {
                        rowItem("Sistem", "iOS \(st.iosVersion) (\(st.buildVersion))")
                        rowItem("Donanım", "\(st.productType) · \(st.board)")
                    }
                }

                Section {
                    if let pair = latestAppAsset {
                        Button {
                            state.performSelfUpdate(asset: pair.asset)
                        } label: {
                            HStack {
                                Spacer()
                                if state.isUpdatingApp {
                                    ProgressView()
                                        .tint(.black)
                                } else {
                                    Label("Uygulamayı Güncelle (\(pair.release.tagName))", systemImage: "arrow.down.circle.fill")
                                        .font(.headline)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        .disabled(state.isUpdatingApp)
                        .foregroundColor(.black)
                        .listRowBackground(YGTheme.primary)
                    }

                    Button {
                        state.loadReleases()
                    } label: {
                        HStack {
                            Label("GitHub Sürümlerini Kontrol Et", systemImage: "arrow.clockwise")
                                .foregroundColor(YGTheme.primary)
                            Spacer()
                            if state.isLoadingReleases {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(state.isLoadingReleases)
                    .listRowBackground(YGTheme.card)
                } header: {
                    Text("Self-Update")
                } footer: {
                    Text("yigitzra1n GitHub Release paketinde yeni yigitzra1n-app.zip yayınlandığında doğrudan buradan güncellenir.")
                }

                if let err = state.releasesError {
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

                Section("Güncelleme Notları") {
                    if state.releases.isEmpty && !state.isLoadingReleases {
                        Text("Sürüm notları henüz yüklenmedi.")
                            .font(.footnote)
                            .foregroundColor(YGTheme.secondary)
                            .listRowBackground(YGTheme.card)
                    } else {
                        ForEach(state.releases) { rel in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(rel.tagName)
                                        .font(.headline.monospaced())
                                        .foregroundColor(YGTheme.primary)
                                    Spacer()
                                    if let dt = rel.publishedAt {
                                        Text(String(dt.prefix(10)))
                                            .font(.caption.monospaced())
                                            .foregroundColor(YGTheme.secondary)
                                    }
                                }
                                if let body = rel.body, !body.isEmpty {
                                    Text(cleanReleaseBody(body))
                                        .font(.caption)
                                        .foregroundColor(YGTheme.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, 6)
                            .listRowBackground(YGTheme.card)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(YGTheme.bg)
            .navigationTitle("Güncellemeler")
            .onAppear {
                if state.releases.isEmpty {
                    state.loadReleases()
                }
            }
        }
    }

    private func rowItem(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k)
                .foregroundColor(YGTheme.secondary)
            Spacer()
            Text(v)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundColor(YGTheme.primary)
        }
        .listRowBackground(YGTheme.card)
    }

    private func cleanReleaseBody(_ raw: String) -> String {
        raw.replacingOccurrences(of: "## ", with: "")
            .replacingOccurrences(of: "### ", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
