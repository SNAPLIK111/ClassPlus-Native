import SwiftUI
import UIKit

struct DialogSummary: Decodable,Identifiable {
    let person:Person
    let message:Message
    var id:Int { person.id }
}
struct ChatGroup: Codable,Identifiable {
    let id:Int
    let title:String
    let owner:Int
    let owner_name:String
    let state:String
    let member_count:Int
    let last_text:String
    let last_created:Int
}
struct GroupMessage: Decodable,Identifiable {
    let id:Int
    let sender:Int
    let sender_name:String
    let text:String
    let created:Int
    var date:Date { Date(timeIntervalSince1970:Double(created)) }
}
struct LegacyInboxView:View {
    @ObservedObject var session:Session
    @State private var dialogs:[DialogSummary]=[]
    @State private var groups:[ChatGroup]=[]
    @State private var search=""
    @State private var filter="Все"
    @State private var error=""
    @State private var groupError=""
    @State private var loading=false
    @State private var newPersonal=false
    @State private var newGroup=false
    var visibleDialogs:[DialogSummary] {
        dialogs.filter { search.isEmpty || $0.person.name.localizedCaseInsensitiveContains(search) || $0.person.login.localizedCaseInsensitiveContains(search) || $0.message.text.localizedCaseInsensitiveContains(search) }
    }
    var visibleGroups:[ChatGroup] {
        groups.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.last_text.localizedCaseInsensitiveContains(search) }
    }
    var body:some View {
        NavigationStack {
            List {
                if session.me == nil {
                    if session.busy { ProgressView() }
                    else { NavigationLink("Войти в мессенджер") { AuthView(session:session) } }
                    if let message=session.error { Text(message).foregroundStyle(.orange) }
                } else {
                    Picker("Чаты",selection:$filter) { ForEach(["Все","Личные","Группы"],id:\.self) { Text($0).tag($0) } }.pickerStyle(.segmented).listRowBackground(cpBackground)
                    if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }
                    if filter != "Личные" {
                        if !groupError.isEmpty { Text(groupError).font(.caption).foregroundStyle(.orange) }
                        if !visibleGroups.isEmpty {
                            Section("Группы") {
                                ForEach(visibleGroups) { g in
                                    NavigationLink { GroupThreadView(session:session,group:g) } label: { groupRow(g) }
                                        .listRowBackground(cpBackground)
                                }
                            }
                        }
                    }
                    if filter != "Группы" && !visibleDialogs.isEmpty {
                        Section("Личные") {
                            ForEach(visibleDialogs) { dialog in
                                NavigationLink { ThreadView(session:session,peer:dialog.person) } label: { dialogRow(dialog) }
                                    .listRowBackground(cpBackground)
                            }
                        }
                    }
                    if loading && groups.isEmpty && dialogs.isEmpty { ProgressView() }
                    else if (filter=="Группы" || visibleDialogs.isEmpty) && (filter=="Личные" || visibleGroups.isEmpty) {
                        Empty(icon:"bubble.left.and.bubble.right",title:search.isEmpty ? "Пока нет чатов" : "Ничего не найдено",detail:search.isEmpty ? "Нажмите +, чтобы начать диалог или создать группу." : nil)
                            .listRowBackground(cpBackground)
                    }
                }
            }.listStyle(.plain).scrollContentBackground(.hidden).background(cpBackground)
                .navigationTitle("Чаты")
                .searchable(text:$search,prompt:"Поиск по чатам")
                .toolbar { ToolbarItem(placement:.navigationBarTrailing) {
                    if session.me != nil {
                        Menu {
                            Button { newPersonal=true } label:{Label("Личное сообщение",systemImage:"person")}
                            Button { newGroup=true } label:{Label("Создать группу",systemImage:"person.2")}
                        } label:{Image(systemName:"plus").font(.headline)}
                    }
                }}
                .navigationDestination(isPresented:$newPersonal){PeopleView(session:session)}
                .navigationDestination(isPresented:$newGroup){GroupCreateView(session:session)}
                .refreshable { await refresh() }
                .task(id:session.me?.id) {
                    dialogs=[];groups=[];error="";groupError=""
                    while !Task.isCancelled && session.me != nil {
                        await refresh()
                        try? await Task.sleep(nanoseconds:8_000_000_000)
                    }
                }
        }
    }
    private func groupRow(_ g:ChatGroup)->some View {
        HStack(spacing:13) {
            ZStack { RoundedRectangle(cornerRadius:16).fill(cpPanel);Image(systemName:"person.2.fill").foregroundStyle(cpAccent) }.frame(width:48,height:48)
            VStack(alignment:.leading,spacing:4) {
                Text(g.title).font(.headline)
                Text(g.state=="pending" ? "Приглашение от "+g.owner_name : (g.last_text.isEmpty ? "\(g.member_count) участников" : g.last_text))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if g.state=="pending" { Image(systemName:"envelope.badge").foregroundStyle(cpAccent) }
        }.padding(.vertical,4)
    }
    private func dialogRow(_ d:DialogSummary)->some View {
        HStack(spacing:13) {
            Avatar(name:d.person.name,photo:d.person.avatar)
            VStack(alignment:.leading,spacing:4) {
                Text(d.person.name).font(.headline); Text(d.message.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(); Text(d.message.date,style:.time).font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical,4)
    }
    private func refresh() async {
        guard !loading,let token=session.token else{return}
        loading=true;defer{loading=false}
        do {
            let loaded:[DialogSummary]
            do { loaded=try await API.get("/dialogs",token:token) }
            catch let e as APIError where e.status==404 {
                // Older server keeps personal chats working during the upgrade.
                let people:[Person]=try await API.get("/people",token:token)
                var fallback:[DialogSummary]=[]
                for p in people {
                    if Task.isCancelled {return}
                    let messages:[Message]=try await API.get("/messages/\(p.id)",token:token)
                    if let last=messages.last {fallback.append(DialogSummary(person:p,message:last))}
                }
                loaded=fallback.sorted{$0.message.id>$1.message.id}
            }
            if session.token==token && !Task.isCancelled {dialogs=loaded;error=""}
        } catch { if !Task.isCancelled {session.handle(error);self.error=error.localizedDescription} }
        do {
            let loaded:[ChatGroup]=try await API.get("/groups",token:token)
            if session.token==token && !Task.isCancelled {groups=loaded;groupError=""}
        } catch { if !Task.isCancelled {
            session.handle(error);groupError=(error as? APIError)?.status==404 ? "Группы доступны после обновления Render до 3.0." : error.localizedDescription
        } }
    }
}
struct GroupCreateView:View {
    @ObservedObject var session:Session
    @State private var title=""
    @State private var selected:[Person]=[]
    @State private var busy=false
    @State private var error=""
    @State private var created:ChatGroup?
    @State private var open=false
    var body:some View {
        List {
            Section("Название") { TextField("Название группы",text:$title) }
            GroupPeoplePicker(session:session,selected:$selected)
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
            Button("Создать и пригласить") {Task {await create()}}.disabled(busy || selected.isEmpty || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || title.count>64)
            if busy {ProgressView()}
        }.navigationTitle("Новая группа").navigationDestination(isPresented:$open) {
            if let created {GroupThreadView(session:session,group:created)}
        }
    }
    private func create() async {
        guard let token=session.token,!busy else{return}
        busy=true;defer{busy=false}
        do {created=try await API.get("/groups",token:token,body:["title":title,"members":selected.map{$0.id}]);selected=[];title="";error="";open=true}
        catch {session.handle(error);self.error=(error as? APIError)?.status==404 ? "Сначала обновите сервер до 3.0." : error.localizedDescription}
    }
}
struct GroupPeoplePicker:View {
    @ObservedObject var session:Session
    @Binding var selected:[Person]
    var excluded:Set<Int>=[]
    @State private var query=""
    @State private var people:[Person]=[]
    @State private var error=""
    var body:some View {
        Section("Участники · \(selected.count)/19") {
            if !selected.isEmpty {Text(selected.map{$0.name}.joined(separator:", ")).font(.caption).foregroundStyle(cpAccent)}
            TextField("Поиск по логину",text:$query).textInputAutocapitalization(.never).autocorrectionDisabled()
            if !error.isEmpty {Text(error).font(.caption).foregroundStyle(.orange)}
            ForEach(people.filter{!excluded.contains($0.id)}) {p in
                Button {
                    if selected.contains(where:{$0.id==p.id}) {selected.removeAll{$0.id==p.id}}
                    else if selected.count<19 {selected.append(p)}
                } label: {
                    HStack {Avatar(name:p.name,photo:p.avatar);VStack(alignment:.leading){Text(p.name);Text("@"+p.login).font(.caption).foregroundStyle(.secondary)};Spacer()
                        Image(systemName:selected.contains(where:{$0.id==p.id}) ? "checkmark.circle.fill":"circle")
                    }
                }.buttonStyle(.plain)
            }
        }.task(id:query) {
            try? await Task.sleep(nanoseconds:300_000_000)
            guard !Task.isCancelled,let token=session.token else{return}
            var c=URLComponents();c.queryItems=[URLQueryItem(name:"q",value:query)]
            do {let list:[Person]=try await API.get("/people"+(c.string ?? ""),token:token);if !Task.isCancelled {people=list;error=""}}
            catch {if !Task.isCancelled {session.handle(error);self.error=error.localizedDescription}}
        }
    }
}
