import SwiftUI
import PhotosUI
import UIKit
import ImageIO

struct ProfileView: View {
    @ObservedObject var session: Session
    @ObservedObject var progress: LocalProgress
    @State private var nickname = ""
    @State private var status = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var avatarBusy = false
    var body: some View {
        List {
            Section {
                NavigationLink { SchoolView(progress:progress) } label: { Label("Школа · расписание и ДЗ",systemImage:"calendar") }
            }
            Section {
                VStack(spacing: 10) {
                    ProfilePhotoView(photo: session.me?.avatar ?? progress.data.photo, fallback: progress.data.avatar)
                    Text(progress.data.nickname.isEmpty ? (session.me?.name ?? "Игрок") : progress.data.nickname).font(.title2.bold())
                    Text("Уровень \(progress.data.level) · \(progress.data.xp%100)/100 XP").font(.subheadline)
                    ProgressView(value:Double(progress.data.xp%100),total:100)
                    HStack { Label("\(progress.data.coins)",systemImage:"circle.hexagongrid.fill"); Spacer(); Label("\(progress.data.wins)",systemImage:"trophy.fill"); Spacer(); Text("\(progress.data.xp) XP") }.font(.subheadline).foregroundStyle(cpAccent)
                }.frame(maxWidth:.infinity).padding(.vertical,10)
                PhotosPicker(selection:$selectedPhoto,matching:.images) { Label("Выбрать свою фотографию",systemImage:"photo") }.disabled(avatarBusy)
                if !(session.me?.avatar ?? progress.data.photo ?? "").isEmpty {
                    Button("Убрать фотографию",role:.destructive) { Task { await savePhoto("") } }.disabled(avatarBusy)
                }
                if avatarBusy { ProgressView() }
                Text("Персонаж для мира").font(.caption).foregroundStyle(.secondary)
                HStack {
                    ForEach(0..<3) { i in
                        Button { progress.data.avatar=i } label: {
                            Image("avatar\(i)").resizable().scaledToFit().frame(width:58,height:58).clipShape(Circle())
                                .overlay(Circle().stroke(progress.data.avatar==i ? cpAccent : Color.clear,lineWidth:3))
                        }.buttonStyle(.plain)
                    }
                }.frame(maxWidth:.infinity)
                TextField("Локальное имя",text:$nickname)
                Button("Сохранить имя") {
                    let cleaned=nickname.trimmingCharacters(in:.whitespacesAndNewlines)
                    if (2...32).contains(cleaned.count) { progress.data.nickname=cleaned;status="Имя сохранено." } else { status="Имя: от 2 до 32 символов." }
                }
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                NavigationLink("Достижения") { AchievementsView(progress:progress) }
                NavigationLink("Настройки") { SettingsView(session:session) }
            }
            if let me = session.me {
                HStack { Avatar(name: me.name,photo:me.avatar); VStack(alignment: .leading) {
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
        }.navigationTitle("Профиль").onAppear { nickname=progress.data.nickname }.onChange(of:progress.data.nickname) { nickname=$0 }
        .onChange(of:selectedPhoto) { item in
            guard let item else { return }
            Task {
                avatarBusy=true
                defer { avatarBusy=false; selectedPhoto=nil }
                do {
                    guard let data=try await item.loadTransferable(type:Data.self),let photo=AvatarEncoder.encode(data) else {
                        status="Не удалось открыть фото.";return
                    }
                    await savePhoto(photo)
                } catch { status=error.localizedDescription }
            }
        }
    }
    private func savePhoto(_ photo:String) async {
        avatarBusy=true;defer{avatarBusy=false}
        do {
            if session.me != nil { try await session.updateAvatar(photo) }
            else if session.token != nil { status="Для изменения сетевого фото нужно подключиться к серверу.";return }
            else { progress.data.photo=photo }
            status=photo.isEmpty ? "Фотография удалена." : "Фотография сохранена."
        } catch { status=error.localizedDescription }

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
