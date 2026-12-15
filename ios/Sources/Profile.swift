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
        ScrollView {
            VStack(spacing:10){
                VStack(spacing:12) {
                    ProfilePhotoView(photo: session.me?.avatar ?? progress.data.photo, fallback: progress.data.avatar)
                        .overlay{Circle().strokeBorder(cpAccent.opacity(0.65),lineWidth:2)} 
                    PhotosPicker(selection:$selectedPhoto,matching:.images) { Text("Выбрать свою фотографию") }
                        .buttonStyle(GlassPrimaryStyle()).disabled(avatarBusy)
                    if !(session.me?.avatar ?? progress.data.photo ?? "").isEmpty {
                        Button("Убрать фотографию",role:.destructive) { Task { await savePhoto("") } }.disabled(avatarBusy)
                    }
                    if avatarBusy { ProgressView() }
                    Text(progress.data.nickname.isEmpty ? (session.me?.name ?? "Игрок") : progress.data.nickname).font(.title2.bold())
                    Text("Уровень \(progress.data.level) · \(progress.data.xp%100)/100 XP").font(.subheadline.weight(.semibold)).foregroundStyle(cpAccent)
                    ProgressView(value:Double(progress.data.xp%100),total:100).tint(cpAccent)
                    HStack(spacing:6){
                        stat(progress.data.coins,"Монеты")
                        stat(progress.data.wins,"Победы")
                        stat(progress.data.xp,"XP")
                    }
                    Text("Персонаж для мира").font(.subheadline).foregroundStyle(cpMuted)
                    HStack(spacing:8) {
                        ForEach(0..<3) { i in
                            Button { progress.data.avatar=i } label: {
                                Image("avatar\(i)").resizable().scaledToFit().frame(width:62,height:62).clipShape(Circle())
                                    .overlay(Circle().stroke(progress.data.avatar==i ? cpAccent : Color.clear,lineWidth:3))
                            }.buttonStyle(.plain)
                        }
                    }
                    TextField("Локальное имя",text:$nickname).glassField()
                    Button("Сохранить имя") {
                        let cleaned=nickname.trimmingCharacters(in:.whitespacesAndNewlines)
                        if (2...32).contains(cleaned.count) { progress.data.nickname=cleaned;status="Имя сохранено." } else { status="Имя: от 2 до 32 символов." }
                    }.buttonStyle(GlassPrimaryStyle())
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(cpMuted) }
                }.padding(16).glassSurface(24)
                NavigationLink { SchoolView(progress:progress) } label: { GlassMenuRow(title:"Школа и заметки",subtitle:"Расписание и задания",icon:"calendar") }.buttonStyle(.plain)
                NavigationLink { AchievementsView(progress:progress) } label: { GlassMenuRow(title:"Достижения",subtitle:"Ваш прогресс",icon:"star") }.buttonStyle(.plain)
                NavigationLink { SettingsView(session:session) } label: { GlassMenuRow(title:"Настройки",subtitle:"Сервер и нейросеть",icon:"gearshape") }.buttonStyle(.plain)
                if let me = session.me {
                    HStack { Avatar(name:me.name,photo:me.avatar); VStack(alignment:.leading){Text(me.name).font(.headline);Text("@"+me.login).foregroundStyle(cpMuted);if me.staff{Text(me.role=="owner" ? "Владелец":"Модератор").foregroundStyle(cpAccent)}};Spacer() }.padding(13).glassSurface()
                    staffLink("Ограничения и апелляции","sanctions")
                    if me.staff{staffLink("Жалобы","reports")}
                    if me.role=="owner"{staffLink("Апелляции пользователей","appeals");staffLink("Журнал действий","audit");staffLink("Роли пользователей","roles")}
                    Button("Выйти",role:.destructive){Task{await session.signOut()}}.padding(12)
                }else{NavigationLink { AuthView(session:session) } label:{GlassMenuRow(title:"Войти",subtitle:"Онлайн-аккаунт",icon:"person.badge.key")}.buttonStyle(.plain)}
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Профиль").onAppear{nickname=progress.data.nickname}.onChange(of:progress.data.nickname){nickname=$0}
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
    private func stat(_ value:Int,_ label:String)->some View {
        VStack(spacing:4){Text(String(value)).font(.title3.bold());Text(label).font(.caption).foregroundStyle(cpMuted)}
            .frame(maxWidth:.infinity).padding(.vertical,9).glassSurface(14)
    }
    private func staffLink(_ title:String,_ mode:String)->some View {
        NavigationLink { StaffView(session:session,mode:mode) } label:{GlassMenuRow(title:title,subtitle:"Управление аккаунтом",icon:"shield")}.buttonStyle(.plain)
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
