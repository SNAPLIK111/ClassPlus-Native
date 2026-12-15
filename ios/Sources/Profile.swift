import SwiftUI

struct ProfileView: View {
    @ObservedObject var session: Session
    var body: some View {
        List {
            if let me = session.me {
                HStack { Avatar(name: me.name); VStack(alignment: .leading) {
                    Text(me.name).font(.headline)
                    Text("@"+me.login).foregroundStyle(.secondary)
                    if me.staff { Text(me.role == "owner" ? "Владелец" : "Модератор").foregroundStyle(cpAccent) }
                } }
                NavigationLink("Ограничения и апелляции") { StaffView(session: session, mode: "sanctions") }
                if me.staff { NavigationLink("Жалобы") { StaffView(session: session, mode: "reports") } }
                if me.role == "owner" {
                    NavigationLink("Апелляции пользователей") { StaffView(session: session, mode: "appeals") }
                    NavigationLink("Журнал действий") { StaffView(session: session, mode: "audit") }
                    NavigationLink("Роли пользователей") { StaffView(session: session, mode: "roles") }
                }
                Button("Выйти", role: .destructive) { Task { await session.signOut() } }
            } else { NavigationLink("Войти") { AuthView(session: session) } }
        }.navigationTitle("Профиль")
    }
}
struct StaffView: View {
    @ObservedObject var session: Session
    let mode: String
    @State private var rows: [[String:Any]] = []
    @State private var error = ""
    @State private var reason = ""
    @State private var endpoint = ""
    @State private var field = "reason"
    @State private var payload: [String:Any] = [:]
    @State private var open = false
    @State private var busy = false
    var path: String { switch mode { case "reports": return "/moderation/reports"; case "appeals": return "/moderation/appeals"; case "roles": return "/people"; case "audit": return "/owner/audit"; default: return "/sanctions" } }
    func load() async {
        guard let token = session.token else { return }
        busy = true; defer { busy = false }
        do { rows = try await API.rows(path, token: token); error = "" }
        catch { session.handle(error); self.error = error.localizedDescription }
    }
    func prepare(_ path: String, _ body: [String:Any], field: String = "reason") {
        endpoint = path; payload = body; self.field = field; reason = ""; open = true
    }
    func perform(_ path: String, _ body: [String:Any]) async {
        guard let token = session.token else { return }
        busy = true; defer { busy = false }
        do { _ = try await API.request(path, token: token, body: body); await load() }
        catch { session.handle(error); self.error = error.localizedDescription }
    }
    private var screenTitle: String {
        switch mode {
        case "reports": return "Жалобы"
        case "appeals": return "Апелляции"
        case "roles": return "Роли"
        case "audit": return "Журнал"
        default: return "Ограничения"
        }
    }
    @ViewBuilder
    private func staffRow(_ row: [String: Any]) -> some View {
        let id = row["id"] as? Int ?? 0
        switch mode {
        case "reports":
            reportRow(row, id: id)
        case "appeals":
            appealRow(row, id: id)
        case "roles":
            roleRow(row, id: id)
        case "audit":
            auditRow(row)
        default:
            sanctionRow(row, id: id)
        }
    }

    private func reportRow(_ row: [String: Any], id: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("@" + (row["login"] as? String ?? "")).bold()
            Text(row["text"] as? String ?? "")
            Text(row["reason"] as? String ?? "").foregroundStyle(.secondary)
            HStack {
                Button("Отклонить") {
                    prepare("/moderation/reports/\(id)", ["action": "dismiss"])
                }
                Spacer()
                Button("Мут на час") {
                    prepare("/moderation/reports/\(id)", ["action": "mute", "minutes": 60])
                }
            }
        }.buttonStyle(.borderless)
    }

    private func appealRow(_ row: [String: Any], id: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(row["text"] as? String ?? "").bold()
            Text(row["reason"] as? String ?? "")
            HStack {
                Button("Отклонить") {
                    prepare("/moderation/appeals/\(id)", ["accept": false])
                }
                Spacer()
                Button("Принять") {
                    prepare("/moderation/appeals/\(id)", ["accept": true])
                }
            }
        }.buttonStyle(.borderless)
    }

    private func roleRow(_ row: [String: Any], id: Int) -> some View {
        let role = row["role"] as? String ?? ""
        let login = row["login"] as? String ?? ""
        let name = row["name"] as? String ?? ""
        let mod = role == "moderator"
        return VStack(alignment: .leading, spacing: 9) {
            Text(name).bold()
            Text("@\(login) · \(role)")
            if role != "owner" {
                Button(mod ? "Снять роль" : "Назначить модератором") {
                    prepare("/owner/roles/\(id)", ["role": mod ? "user" : "moderator"], field: "")
                }
            }
        }.buttonStyle(.borderless)
    }

    private func auditRow(_ row: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(row["action"] as? String ?? "").bold()
            Text(row["detail"] as? String ?? "")
            Text(row["login"] as? String ?? "").foregroundStyle(.secondary)
        }
    }

    private func sanctionRow(_ row: [String: Any], id: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(row["reason"] as? String ?? "").bold()
            if let end = row["until"] as? Int {
                Text(Date(timeIntervalSince1970: Double(end)), style: .date)
            }
            if row["revoked"] as? Int == 1 {
                Text("Отменено")
            } else if let status = row["appeal_status"] as? String {
                Text("Апелляция: " + status)
            } else {
                Button("Обжаловать") {
                    prepare("/appeals", ["sanction": id], field: "text")
                }
            }
        }.buttonStyle(.borderless)
    }

    var body: some View {
        List {
            if busy { ProgressView() }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            if rows.isEmpty && !busy { Text("Нет записей").foregroundStyle(.secondary) }
            ForEach(rows.indices, id: \.self) { index in
                staffRow(rows[index])
            }
        }.navigationTitle(screenTitle)
        .task { await load() }.refreshable { await load() }
        .alert("Подтвердить действие", isPresented: $open) {
            if !field.isEmpty { TextField("Причина", text: $reason) }
            Button("Отмена", role: .cancel) {}
            Button("Подтвердить") {
                if field.isEmpty || reason.count >= 3 {
                    var body = payload; if !field.isEmpty { body[field] = reason }
                    Task { await perform(endpoint, body) }
                }
            }
        }.disabled(busy)
    }
}
