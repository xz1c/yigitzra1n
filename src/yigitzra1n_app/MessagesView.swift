import SwiftUI
import UIKit

struct MessagesView: View {
    @EnvironmentObject var state: AppState
    @State private var draft = ""
    @State private var isEditingName = false
    @State private var nameDraft = ""
    @State private var copiedId = false

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let cid = state.status?.deviceClientId, !cid.isEmpty {
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.badge.shield.checkmark")
                                .foregroundColor(YGTheme.secondary)
                            Button {
                                UIPasteboard.general.string = cid
                                copiedId = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    copiedId = false
                                }
                            } label: {
                                Text(copiedId ? "Copied" : (state.senderName.isEmpty ? "ID: \(cid)" : "\(state.senderName) · \(cid)"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(copiedId ? YGTheme.accent : YGTheme.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button(isEditingName ? "Close" : (state.senderName.isEmpty ? "Set Name" : "Edit Name")) {
                                if !isEditingName {
                                    nameDraft = state.senderName
                                }
                                isEditingName.toggle()
                            }
                            .font(.caption.weight(.medium))
                            .foregroundColor(YGTheme.primary)
                        }

                        if isEditingName {
                            HStack(spacing: 8) {
                                TextField("Optional handle (e.g. GitHub name)", text: $nameDraft)
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(YGTheme.bg)
                                    .cornerRadius(8)
                                    .foregroundColor(YGTheme.primary)
                                    .textInputAutocapitalization(.never)
                                    .disableAutocorrection(true)
                                Button("Save") {
                                    state.updateSenderName(nameDraft)
                                    isEditingName = false
                                    dismissKeyboard()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(YGTheme.primary)
                                .cornerRadius(8)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(YGTheme.card)
                }

                if let err = state.messagesError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(YGTheme.danger)
                        Text(err)
                            .font(.caption)
                            .foregroundColor(YGTheme.primary)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(YGTheme.danger.opacity(0.14))
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if state.chatItems.isEmpty && !state.isLoadingMessages {
                                VStack(spacing: 8) {
                                    Image(systemName: "bubble.left.and.bubble.right")
                                        .font(.system(size: 32))
                                        .foregroundColor(YGTheme.secondary)
                                    Text("No messages yet")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(YGTheme.primary)
                                    Text("Send a bug report, feedback, or question directly to Yigit. Replies appear here in order.")
                                        .font(.caption)
                                        .foregroundColor(YGTheme.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(.top, 60)
                                .padding(.horizontal, 32)
                            } else {
                                ForEach(state.chatItems) { item in
                                    if item.isDev {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Yigit")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundColor(YGTheme.accent)
                                                Text(item.text)
                                                    .font(.subheadline)
                                                    .foregroundColor(YGTheme.primary)
                                                    .textSelection(.enabled)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 9)
                                                    .background(YGTheme.card)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 14)
                                                            .stroke(YGTheme.border, lineWidth: 1)
                                                    )
                                                    .cornerRadius(14)
                                                Text(formatTs(item.ts))
                                                    .font(.caption2.monospaced())
                                                    .foregroundColor(YGTheme.secondary)
                                            }
                                            Spacer(minLength: 44)
                                        }
                                        .id(item.uid)
                                    } else {
                                        HStack {
                                            Spacer(minLength: 44)
                                            VStack(alignment: .trailing, spacing: 4) {
                                                Text(item.text)
                                                    .font(.subheadline)
                                                    .foregroundColor(.black)
                                                    .textSelection(.enabled)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 9)
                                                    .background(YGTheme.primary)
                                                    .cornerRadius(14)
                                                Text(formatTs(item.ts))
                                                    .font(.caption2.monospaced())
                                                    .foregroundColor(YGTheme.secondary)
                                            }
                                        }
                                        .id(item.uid)
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onTapGesture {
                        dismissKeyboard()
                    }
                    .onChange(of: state.chatItems.count) { _ in
                        if let last = state.chatItems.last {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(last.uid, anchor: .bottom)
                            }
                        }
                    }
                }

                Divider()
                    .background(YGTheme.border)

                HStack(spacing: 10) {
                    TextField("Write a message...", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(YGTheme.card)
                        .cornerRadius(12)
                        .foregroundColor(YGTheme.primary)

                    Button {
                        let textToSend = draft
                        state.sendMessage(text: textToSend) { ok in
                            if ok { draft = "" }
                        }
                    } label: {
                        if state.isSendingMessage {
                            ProgressView()
                                .frame(width: 36, height: 36)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 30))
                                .foregroundColor(draft.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 ? YGTheme.primary : YGTheme.secondary)
                        }
                    }
                    .disabled(state.isSendingMessage || draft.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(YGTheme.bg)
            }
            .background(YGTheme.bg)
            .navigationTitle("Messages")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        state.loadMessages()
                    } label: {
                        if state.isLoadingMessages {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .foregroundColor(YGTheme.secondary)
                        }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        dismissKeyboard()
                    }
                    .foregroundColor(YGTheme.primary)
                }
            }
            .onAppear {
                state.loadMessages()
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 10_000_000_000)
                    if Task.isCancelled { break }
                    await MainActor.run {
                        state.loadMessages(silent: true)
                    }
                }
            }
            .onChange(of: state.status?.deviceClientId) { cid in
                if let cid = cid, !cid.isEmpty {
                    state.loadMessages()
                }
            }
        }
    }

    private func formatTs(_ ts: Int) -> String {
        let dt = Date(timeIntervalSince1970: TimeInterval(ts))
        let fmt = DateFormatter()
        fmt.dateFormat = "dd.MM HH:mm"
        return fmt.string(from: dt)
    }
}
