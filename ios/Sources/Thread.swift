import SwiftUI
import UIKit

struct LegacyThreadView: View {
    @ObservedObject var session: Session
    let peer: Person
    @State private var messages: [Message] = []
    @State private var draft = ""
    @State private var error = ""
    @State private var reason = ""
    @State private var sending = false
    @State private var loading = false
    @State private var report: Message?
    @State private var reportOpen = false

    private func reload() async {
        guard !loading, let token = session.token else { return }
        loading = true
        defer { loading = false }
        do {
            let rows: [Message] = try await API.get("/messages/\(peer.id)", token: token)
            if !Task.isCancelled {
                messages = rows
                error = ""
            }
        } catch {
            if !Task.isCancelled {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sending, !text.isEmpty, let token = session.token else { return }
        guard text.count <= 1500 else { error = "Не более 1500 символов."; return }
        sending = true
        defer { sending = false }
        do {
            _ = try await API.request("/messages", token: token, body: ["recipient":peer.id, "text":text])
            if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
            await reload()
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }

    private func submitReport() async {
        let explanation = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let selected = report, let token = session.token, explanation.count >= 3 else { return }
        do {
            _ = try await API.request("/reports", token: token, body: ["message_id":selected.id, "reason":explanation])
            error = "Жалоба отправлена."
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }

    private func messageRow(_ message: Message) -> some View {
        let own = message.sender == session.me?.id
        return Bubble(text: message.text, own: own, time: message.date)
            .contextMenu {
                Button("Копировать") { UIPasteboard.general.string = message.text }
                if !own {
                    Button("Пожаловаться") {
                        report = message
                        reason = ""
                        reportOpen = true
                    }
                }
            }
    }

    private var messageList: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 7) {
                    if messages.isEmpty {
                        Empty(icon: "bubble.left", title: "Начните разговор")
                    }
                    ForEach(messages) { m in messageRow(m).id(m.id) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.vertical, 12)
            }
            .onChange(of: messages.last?.id) { _ in
                reader.scrollTo("end", anchor: .bottom)
            }
        }
    }

    private var peerTitle: some View {
        HStack(spacing:8) {
            Avatar(name:peer.name,photo:peer.avatar).scaleEffect(0.7).frame(width:36,height:36)
            VStack(spacing:2){Text(peer.name).font(.headline);Text("@"+peer.login).font(.caption).foregroundStyle(.secondary)}
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !error.isEmpty { Text(error).foregroundStyle(.orange).font(.caption).padding(8) }
            messageList
            Composer(text: $draft, busy: sending || session.me == nil) {
                Task { await send() }
            }
        }
        .background(GlassBackdrop())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { ToolbarItem(placement: .principal) { peerTitle } }
        .task {
            while !Task.isCancelled && session.me != nil {
                await reload()
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
        .alert("Жалоба на сообщение", isPresented: $reportOpen) {
            TextField("Причина", text: $reason)
            Button("Отмена", role: .cancel) {}
            Button("Отправить") { Task { await submitReport() } }
        }
    }
}
