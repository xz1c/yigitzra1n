import SwiftUI
import UIKit

struct MessagesView: View {
    @EnvironmentObject var state: AppState
    @State private var draft = ""

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let cid = state.status?.deviceClientId, !cid.isEmpty {
                    HStack {
                        Image(systemName: "person.badge.shield.checkmark")
                            .foregroundColor(YGTheme.secondary)
                        Text("Anonim Kimlik: \(cid)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(YGTheme.secondary)
                        Spacer()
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

                ScrollView {
                    LazyVStack(spacing: 12) {
                        if state.messages.isEmpty && !state.isLoadingMessages {
                            VStack(spacing: 8) {
                                Image(systemName: "bubble.left.and.bubble.right")
                                    .font(.system(size: 32))
                                    .foregroundColor(YGTheme.secondary)
                                Text("Henüz mesaj yok")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(YGTheme.primary)
                                Text("Hata bildirimi, öneri veya soruyu buradan doğrudan Yiğit'e gönderebilirsin. Cevaplar bu ekranda görünür.")
                                    .font(.caption)
                                    .foregroundColor(YGTheme.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.top, 60)
                            .padding(.horizontal, 32)
                        } else {
                            ForEach(state.messages) { m in
                                if let body = m.body, !body.isEmpty {
                                    HStack {
                                        Spacer(minLength: 44)
                                        VStack(alignment: .trailing, spacing: 4) {
                                            Text(body)
                                                .font(.subheadline)
                                                .foregroundColor(.black)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 9)
                                                .background(YGTheme.primary)
                                                .cornerRadius(14)
                                            Text(formatTs(m.ts))
                                                .font(.caption2.monospaced())
                                                .foregroundColor(YGTheme.secondary)
                                        }
                                    }
                                }
                                if let rep = m.reply, !rep.isEmpty {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Yiğit")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundColor(YGTheme.accent)
                                            Text(rep)
                                                .font(.subheadline)
                                                .foregroundColor(YGTheme.primary)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 9)
                                                .background(YGTheme.card)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 14)
                                                        .stroke(YGTheme.border, lineWidth: 1)
                                                )
                                                .cornerRadius(14)
                                            if let rts = m.replyTs, rts > 0 {
                                                Text(formatTs(rts))
                                                    .font(.caption2.monospaced())
                                                    .foregroundColor(YGTheme.secondary)
                                            }
                                        }
                                        Spacer(minLength: 44)
                                    }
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

                Divider()
                    .background(YGTheme.border)

                HStack(spacing: 10) {
                    TextField("Mesaj yaz...", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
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
            .navigationTitle("Mesajlar")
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
                    Button("Kapat") {
                        dismissKeyboard()
                    }
                    .foregroundColor(YGTheme.primary)
                }
            }
            .onAppear {
                state.loadMessages()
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
