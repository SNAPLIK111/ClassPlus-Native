import SwiftUI
import UIKit

let cpBackground = Color(red: 13.0/255.0, green: 17.0/255.0, blue: 32.0/255.0)
let cpPanel = Color(red: 32.0/255.0, green: 39.0/255.0, blue: 62.0/255.0)
let cpAccent = Color(red: 191.0/255.0, green: 178.0/255.0, blue: 255.0/255.0)
let cpMuted = Color(red: 166.0/255.0, green: 177.0/255.0, blue: 200.0/255.0)

@main struct ClassPlusApp: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) var pushDelegate
    @StateObject private var session = Session()
    @StateObject private var progress = LocalProgress()
    var body: some Scene {
        WindowGroup {
            GlassRoot(session:session,progress:progress)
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
    var photo: String? = nil
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16).fill(ai ? Color(red: 0.14, green: 0.35, blue: 0.34) : Color(red: 0.25, green: 0.34, blue: 0.46))
            if let photo, let bytes=Data(base64Encoded:photo), let img=UIImage(data:bytes), !photo.isEmpty {
                Image(uiImage:img).resizable().scaledToFill().frame(width:48,height:48).clipShape(RoundedRectangle(cornerRadius:16))
            } else if ai { Image(systemName: "sparkles").foregroundStyle(cpAccent).font(.system(size: 23, weight: .semibold)) }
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
            .glassSurface(19,selected:own)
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
                .glassSurface(19)
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 44, height: 44)
                    .background(Color(red:91.0/255.0,green:70.0/255.0,blue:169.0/255.0)).clipShape(Circle())
            }.disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.padding(9).glassSurface(24).padding(.horizontal,5)
    }
}
struct LegacyAuthView: View {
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
                    HStack { Avatar(name: p.name,photo:p.avatar); VStack(alignment: .leading) { Text(p.name); Text("@"+p.login).font(.caption).foregroundStyle(.secondary) } }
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
