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
                Section("Installed Version") {
                    rowItem("yigitzra1n App", "v\(YIGITZRA1N_APP_VERSION)")
                    if let st = state.status {
                        rowItem("System", "iOS \(st.iosVersion) (\(st.buildVersion))")
                        rowItem("Hardware", "\(st.productType) · \(st.board)")
                    }
                }

                Section {
                    if let pending = state.pendingRestartVersion {
                        Button {
                            state.restartAppNow()
                        } label: {
                            HStack {
                                Spacer()
                                Label("Restart to Apply (\(pending))", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                                    .font(.headline)
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        .foregroundColor(.black)
                        .listRowBackground(YGTheme.primary)
                    } else if let pair = latestAppAsset, state.isUpdateAvailable(release: pair.release, asset: pair.asset) {
                        Button {
                            state.performSelfUpdate(release: pair.release, asset: pair.asset, auto: false)
                        } label: {
                            HStack {
                                Spacer()
                                if state.isUpdatingApp {
                                    ProgressView()
                                        .tint(.black)
                                } else {
                                    Label("Update App (\(pair.release.tagName))", systemImage: "arrow.down.circle.fill")
                                        .font(.headline)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        .disabled(state.isUpdatingApp)
                        .foregroundColor(.black)
                        .listRowBackground(YGTheme.primary)
                    } else if !state.releases.isEmpty && !state.isLoadingReleases {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(YGTheme.accent)
                            Text("Up to date (v\(YIGITZRA1N_APP_VERSION))")
                                .font(.subheadline)
                                .foregroundColor(YGTheme.primary)
                        }
                        .listRowBackground(YGTheme.card)
                    }

                    Button {
                        state.loadReleases()
                    } label: {
                        HStack {
                            Label("Check GitHub Releases", systemImage: "arrow.clockwise")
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
                    Text("Auto-Update")
                } footer: {
                    Text("yigitzra1n checks for new app updates on launch and asks before restarting after an update is installed.")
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

                Section("Release Notes") {
                    if state.releases.isEmpty && !state.isLoadingReleases {
                        Text("Release notes not loaded yet.")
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
            .navigationTitle("Updates")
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
