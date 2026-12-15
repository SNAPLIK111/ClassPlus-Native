import SwiftUI

let cpBackground = Color(red: 0.06, green: 0.10, blue: 0.15)
let cpPanel = Color(red: 0.10, green: 0.16, blue: 0.23)
let cpAccent = Color(red: 0.42, green: 0.86, blue: 0.78)

@main struct ClassPlusApp: App {
    @StateObject private var session = Session()
    @StateObject private var progress = LocalProgress()
    var body: some Scene {
        WindowGroup {
            TabView {
                InboxView(session:session).tabItem { Label("Чаты",systemImage:"bubble.left.and.bubble.right") }
                NavigationStack { GamesView(progress:progress,session:session) }.tabItem { Label("Игры",systemImage:"gamecontroller") }
                NavigationStack { WorldView(progress:progress) }.tabItem { Label("Мир",systemImage:"house") }
                NavigationStack { SchoolView(progress:progress) }.tabItem { Label("Школа",systemImage:"book") }
                NavigationStack { ProfileView(session:session,progress:progress) }.tabItem { Label("Профиль",systemImage:"person.crop.circle") }
            }
            .preferredColorScheme(.dark)
            .tint(cpAccent)
            .task {
                await session.restore()
                if let me=session.me { progress.select(me.login) }
                else if session.token == nil { progress.select(nil) }
            }
            .onChange(of:session.me?.login) { login in progress.select(login) }
        }
    }
}
struct Avatar: View {
    let name: String
    var ai = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16).fill(ai ? Color(red: 0.14, green: 0.35, blue: 0.34) : Color(red: 0.25, green: 0.34, blue: 0.46))
            if ai { Image(systemName: "sparkles").foregroundStyle(cpAccent).font(.system(size: 23, weight: .semibold)) }
            else { Text(String(name.prefix(1)).uppercased()).font(.title2.bold()) }
        }.frame(width: 48, height: 48)
    }
}
struct Empty: View {
    let icon: String
    let title: String
    var detail: String? = nil
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 39)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }.frame(maxWidth: .infinity).padding(28)
    }
}
struct Bubble: View {
    let text: String
    let own: Bool
    var time: Date? = nil
    var body: some View {
        HStack {
            if own { Spacer(minLength: 40) }
            VStack(alignment: .trailing, spacing: 4) {
                Text(text).font(.system(size: 16)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                if let time { Text(time, style: .time).font(.caption2).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 13).padding(.vertical, 9)
            .background(own ? Color(red: 0.15, green: 0.34, blue: 0.30) : cpPanel)
            .clipShape(RoundedRectangle(cornerRadius: 17))
            if !own { Spacer(minLength: 40) }
        }.padding(.horizontal, 14)
    }
}
struct Composer: View {
    @Binding var text: String
    var busy: Bool
    var send: () -> Void
    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Сообщение", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .padding(11)
                .background(cpBackground)
                .clipShape(RoundedRectangle(cornerRadius: 19))
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(cpBackground).frame(width: 44, height: 44)
                    .background(cpAccent).clipShape(Circle())
            }.disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.padding(9).background(cpPanel)
    }
}
struct AuthView: View {
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var login = ""
    @State private var password = ""
    @State private var name = ""
    @State private var register = false
    var body: some View {
        Form {
            Section(register ? "Новый аккаунт" : "Вход") {
                if register { TextField("Имя", text: $name) }
                TextField("Логин", text: $login).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Пароль", text: $password)
            }
            if let error = session.error { Text(error).foregroundStyle(.orange) }
            Button(register ? "Зарегистрироваться" : "Войти") {
                Task {
                    await session.signIn(login: login, password: password, name: register ? name : nil)
                    if session.me != nil { dismiss() }
                }
            }.disabled(session.busy || login.isEmpty || password.isEmpty || (register && name.count < 2))
            Button(register ? "У меня есть аккаунт" : "Создать аккаунт") { register.toggle() }
            if session.busy { ProgressView() }
        }.navigationTitle("Класс+")
    }
}
struct InboxView: View {
    @ObservedObject var session: Session
    @State private var people: [Person] = []
    @State private var previews: [Int: Message] = [:]
    @State private var search = ""
    @State private var loading = false
    @State private var error: String?
    var dialogs: [Person] {
        people.filter { p in
            previews[p.id] != nil && (search.isEmpty || p.name.localizedCaseInsensitiveContains(search) || p.login.localizedCaseInsensitiveContains(search) || (previews[p.id]?.text.localizedCaseInsensitiveContains(search) ?? false))
        }.sorted { (previews[$0.id]?.created ?? 0) > (previews[$1.id]?.created ?? 0) }
    }
    func refresh() async {
        guard !loading, let token = session.token, let id = session.me?.id else { return }
        loading = true; defer { loading = false }
        do {
            let list: [Person] = try await API.get("/people", token: token)
            var found: [Int: Message] = [:]
            for i in stride(from: 0, to: list.count, by: 4) {
                if Task.isCancelled { return }
                let batch = Array(list[i..<min(i+4, list.count)])
                let part = try await withThrowingTaskGroup(of: (Int, Message?).self) { group in
                    for p in batch { group.addTask { let m: [Message] = try await API.get("/messages/\(p.id)", token: token); return (p.id,m.last) } }
                    var result: [(Int,Message?)] = []
                    for try await item in group { result.append(item) }
                    return result
                }
                for (id,m) in part { found[id] = m }
            }
            if session.me?.id == id { people = list; previews = found; error = nil }
        } catch { if !Task.isCancelled { session.handle(error); self.error = error.localizedDescription } }
    }
    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty || "ИИ-помощник".localizedCaseInsensitiveContains(search) {
                    NavigationLink { AIView() } label: {
                        HStack(spacing: 13) { Avatar(name: "ИИ", ai: true)
                            VStack(alignment: .leading, spacing: 5) { Text("ИИ-помощник").font(.headline); Text("На устройстве").font(.subheadline).foregroundStyle(.secondary) }
                        }.padding(.vertical, 5)
                    }.listRowBackground(cpBackground)
                }
                if session.me == nil {
                    if session.busy { ProgressView().listRowBackground(cpBackground) }
                    else { NavigationLink("Войти", destination: AuthView(session: session)).listRowBackground(cpBackground) }
                    if let error = session.error { Text(error).foregroundStyle(.orange).listRowBackground(cpBackground) }
                } else {
                    if loading && dialogs.isEmpty { ProgressView().listRowBackground(cpBackground) }
                    if let error { Button("Повторить: " + error) { Task { await refresh() } }.listRowBackground(cpBackground) }
                    ForEach(dialogs) { p in
                        NavigationLink { ThreadView(session: session, peer: p) } label: {
                            HStack(spacing: 13) { Avatar(name: p.name)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(p.name).font(.headline)
                                    Text(previews[p.id]?.text ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if let m = previews[p.id] { Text(m.date, style: .time).font(.caption).foregroundStyle(.secondary) }
                            }.padding(.vertical, 5)
                        }.listRowBackground(cpBackground)
                    }
                    if !loading && dialogs.isEmpty && error == nil {
                        Empty(icon: "bubble.left", title: search.isEmpty ? "Пока нет диалогов" : "Ничего не найдено").listRowBackground(cpBackground)
                    }
                }
            }.listStyle(.plain)
            .scrollContentBackground(.hidden).background(cpBackground)
            .navigationTitle("Класс+")
            .searchable(text: $search, prompt: "Поиск по чатам")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if session.me != nil { NavigationLink { PeopleView(session: session) } label: { Image(systemName: "square.and.pencil") } }
                    
                }
            }
            .refreshable { await refresh() }
            .task(id: session.me?.id) {
                people = []; previews = [:]
                guard session.me != nil else { return }
                while !Task.isCancelled { await refresh(); try? await Task.sleep(nanoseconds: 25_000_000_000) }
            }
        }
    }
}
struct PeopleView: View {
    @ObservedObject var session: Session
    @State private var list: [Person] = []
    @State private var query = ""
    @State private var error = ""
    var body: some View {
        List {
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            ForEach(list) { p in
                NavigationLink { ThreadView(session: session, peer: p) } label: {
                    HStack { Avatar(name: p.name); VStack(alignment: .leading) { Text(p.name); Text("@"+p.login).font(.caption).foregroundStyle(.secondary) } }
                }
            }
        }.navigationTitle("Новый чат").searchable(text: $query, prompt: "Логин")
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let token = session.token else { return }
            var components = URLComponents(); components.queryItems = [URLQueryItem(name: "q", value: query)]
            do {
                let found: [Person] = try await API.get("/people" + (components.string ?? ""), token: token)
                if !Task.isCancelled { list = found; error = "" }
            } catch { if !Task.isCancelled { session.handle(error); self.error = error.localizedDescription } }
        }
    }
}
