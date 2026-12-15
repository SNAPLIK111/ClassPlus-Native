import SwiftUI

struct OnlineMatch: Codable, Identifiable {
    let id: Int
    let x: Int
    let o: Int
    let board: String
    let turn: String
    let status: String
    let result: String
    let x_name: String
    let o_name: String
    var cells: [String] { board.map { $0 == "-" ? "" : String($0) } }
    func opponent(_ uid: Int) -> String { x == uid ? o_name : x_name }
    func summary(_ uid: Int) -> String {
        switch status {
        case "pending": return o == uid ? "Вас пригласили" : "Ожидает принятия"
        case "active": return (x == uid ? "X" : "O") == turn ? "Ваш ход" : "Ход соперника"
        case "finished": return result == "draw" ? "Ничья" : ((x == uid ? "X" : "O") == result ? "Победа" : "Поражение")
        case "declined": return "Отклонено"
        default: return "Отменено"
        }
    }
}
struct OnlineGamesView: View {
    @ObservedObject var session: Session
    @State private var matches: [OnlineMatch] = []
    @State private var people: [Person] = []
    @State private var search = ""
    @State private var error = ""
    @State private var busy = false
    var body: some View {
        List {
            if let me = session.me {
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
                Section("Партии") {
                    if matches.isEmpty { Text("Нет партий").foregroundStyle(.secondary) }
                    ForEach(matches) { m in
                        NavigationLink { OnlineBoardView(session:session,match:m) } label: {
                            VStack(alignment:.leading) { Text(m.opponent(me.id)).font(.headline); Text(m.summary(me.id)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                Section("Пригласить игрока") {
                    TextField("Поиск по логину",text:$search).textInputAutocapitalization(.never).autocorrectionDisabled()
                    ForEach(people) { p in
                        Button { Task { await invite(p) } } label: { HStack { Avatar(name:p.name); VStack(alignment:.leading) { Text(p.name); Text("@"+p.login).font(.caption).foregroundStyle(.secondary) }; Spacer(); Image(systemName:"plus.circle") } }
                            .disabled(busy)
                    }
                }
            } else { NavigationLink("Войти для онлайн-игр") { AuthView(session:session) } }
        }.navigationTitle("Онлайн-игры")
            .task(id:session.me?.id) {
                guard session.me != nil else { return }
                await find()
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(nanoseconds:5_000_000_000)
                }
            }
            .task(id:search) {
                try? await Task.sleep(nanoseconds:300_000_000)
                if !Task.isCancelled { await find() }
            }
            .refreshable { await refresh(); await find() }
    }
    private func refresh() async {
        guard let token=session.token else { return }
        do { let rows:[OnlineMatch] = try await API.get("/games",token:token); if !Task.isCancelled { matches=rows;error="" } }
        catch { if !Task.isCancelled { session.handle(error); self.error = (error as? APIError)?.status == 404 ? "Для онлайн-игр обновите сервер до версии 2.1." : error.localizedDescription } }
    }
    private func find() async {
        guard let token=session.token else { return }
        var c=URLComponents(); c.queryItems=[URLQueryItem(name:"q",value:search)]
        do { let list:[Person] = try await API.get("/people"+(c.string ?? ""),token:token); if !Task.isCancelled { people=list } }
        catch { if !Task.isCancelled { session.handle(error); self.error=error.localizedDescription } }
    }
    private func invite(_ p: Person) async {
        guard let token=session.token,!busy else {return}
        busy=true;defer{busy=false}
        do { let _:OnlineMatch = try await API.get("/games",token:token,body:["peer":p.id]); await refresh() }
        catch { session.handle(error);self.error=error.localizedDescription }
    }
}
struct OnlineBoardView: View {
    @ObservedObject var session: Session
    @State var match: OnlineMatch
    @State private var busy=false
    @State private var error=""
    @State private var leave=false
    var uid: Int { session.me?.id ?? -1 }
    var myMark: String { match.x == uid ? "X" : "O" }
    var myTurn: Bool { match.status=="active" && match.turn==myMark }
    var body: some View {
        ScrollView {
            VStack(spacing:18) {
                Text(match.opponent(uid)).font(.title2.bold())
                Text("Вы — "+myMark+" · "+match.summary(uid)).foregroundStyle(cpAccent)
                if match.cells.count == 9 { BoardCells(board:match.cells,enabled:myTurn && !busy) { i in Task { await send("/move",["cell":i,"board":match.board]) } } }
                if match.status=="pending" && match.o==uid {
                    HStack { Button("Принять") { Task { await send("/respond",["accept":true]) } }.buttonStyle(.borderedProminent)
                        Button("Отклонить",role:.destructive) { Task { await send("/respond",["accept":false]) } }.buttonStyle(.bordered) }
                        .disabled(busy)
                }
                if match.status=="pending" || match.status=="active" {
                    Button(match.status=="active" ? "Сдаться" : "Отменить приглашение",role:.destructive) { leave=true }.disabled(busy)
                }
                if busy { ProgressView() }
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
                Button("Обновить") { Task { await refresh() } }.disabled(busy)
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Онлайн-партия").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Завершить партию?",isPresented:$leave,titleVisibility:.visible) {
                Button("Подтвердить",role:.destructive) { Task { await send("/leave",[:]) } }
            }
            .task { while !Task.isCancelled { await refresh(); try? await Task.sleep(nanoseconds:3_000_000_000) } }
    }
    private func refresh() async {
        guard !busy,let token=session.token else { return }
        busy=true;defer{busy=false}
        do { let row:OnlineMatch = try await API.get("/games/\(match.id)",token:token); if !Task.isCancelled {match=row;error=""} }
        catch { if !Task.isCancelled {session.handle(error);self.error=error.localizedDescription} }
    }
    private func send(_ path:String,_ body:[String:Any]) async {
        guard !busy,let token=session.token else{return}
        busy=true;defer{busy=false}
        do { match=try await API.get("/games/\(match.id)"+path,token:token,body:body);error="" }
        catch {session.handle(error);self.error=error.localizedDescription}
    }
}
