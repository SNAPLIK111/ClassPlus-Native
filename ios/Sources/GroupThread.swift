import SwiftUI
import UIKit

struct LegacyGroupThreadView:View {
    @ObservedObject var session:Session
    @State var group:ChatGroup
    @Environment(\.dismiss) private var dismiss
    @State private var messages:[GroupMessage]=[]
    @State private var draft=""
    @State private var error=""
    @State private var busy=false
    @State private var loading=false
    @State private var report:GroupMessage?
    @State private var reportOpen=false
    @State private var reason=""
    @State private var leaveOpen=false
    @State private var showInfo=false
    var body:some View {
        VStack(spacing:0) {
            if !error.isEmpty {Text(error).foregroundStyle(.orange).font(.caption).padding(10)}
            if group.state=="pending" {
                Spacer()
                Empty(icon:"person.2.fill",title:"Приглашение",detail:group.owner_name+" приглашает вас в группу «"+group.title+"»")
                HStack {
                    Button("Принять"){Task{await respond(true)}}.buttonStyle(.borderedProminent)
                    Button("Отклонить",role:.destructive){Task{await respond(false)}}.buttonStyle(.bordered)
                }.disabled(busy)
                Spacer()
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing:8) {
                            if messages.isEmpty {Empty(icon:"bubble.left",title:"Начните разговор")}
                            ForEach(messages) { m in
                                let own=m.sender==session.me?.id
                                VStack(alignment:.leading,spacing:4) {
                                    if !own {Text(m.sender_name).font(.caption.bold()).foregroundStyle(cpAccent).padding(.leading,27)}
                                    Bubble(text:m.text,own:own,time:m.date)
                                }.contextMenu {
                                    Button("Копировать"){UIPasteboard.general.string=m.text}
                                    if !own {Button("Пожаловаться"){report=m;reason="";reportOpen=true}}
                                }
                            }
                            Color.clear.frame(height:1).id("end")
                        }.padding(.vertical,12)
                    }.onChange(of:messages.last?.id){_ in reader.scrollTo("end",anchor:.bottom)}
                }
                Composer(text:$draft,busy:busy || session.me==nil){Task{await send()}}
            }
        }.background(GlassBackdrop()).navigationTitle(group.title).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
            .toolbar {ToolbarItem(placement:.navigationBarTrailing) {
                if group.state=="active" {
                    Menu {
                        Button {showInfo=true} label:{Label("Участники",systemImage:"person.2")}
                        Button("Покинуть группу",role:.destructive){leaveOpen=true}
                    } label:{Image(systemName:"ellipsis.circle")}
                }
            }}
            .navigationDestination(isPresented:$showInfo){GroupInfoView(session:session,group:group)}
            .task {while !Task.isCancelled && session.me != nil {
                await reload()
                try? await Task.sleep(nanoseconds:4_000_000_000)
            }}
            .alert("Жалоба на сообщение",isPresented:$reportOpen) {
                TextField("Причина",text:$reason);Button("Отмена",role:.cancel){}
                Button("Отправить"){Task{await sendReport()}}
            }
            .confirmationDialog("Покинуть группу?",isPresented:$leaveOpen,titleVisibility:.visible) {
                Button("Покинуть",role:.destructive){Task{await leave()}}
            }
    }
    private func reload() async {
        guard !loading,let token=session.token else{return}
        loading=true;defer{loading=false}
        do {
            let next:ChatGroup=try await API.get("/groups/\(group.id)",token:token)
            if Task.isCancelled {return}
            group=next
            if next.state=="active" {
                let rows:[GroupMessage]=try await API.get("/groups/\(group.id)/messages",token:token)
                if !Task.isCancelled {messages=rows}
            }
        } catch {if !Task.isCancelled {session.handle(error);self.error=error.localizedDescription}}
    }
    private func respond(_ accept:Bool) async {
        guard let token=session.token,!busy else{return};busy=true;defer{busy=false}
        do {_ = try await API.request("/groups/\(group.id)/respond",token:token,body:["accept":accept])
            if accept {await reload()} else {dismiss()}
        } catch {session.handle(error);self.error=error.localizedDescription}
    }
    private func send() async {
        let text=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !busy,!text.isEmpty,let token=session.token else{return}
        guard text.count<=1500 else{error="Максимум 1500 символов.";return}
        busy=true;defer{busy=false}
        do {_ = try await API.request("/groups/\(group.id)/messages",token:token,body:["text":text]);if draft.trimmingCharacters(in:.whitespacesAndNewlines)==text {draft=""};error="";await reload()}
        catch {session.handle(error);self.error=error.localizedDescription}
    }
    private func sendReport() async {
        guard let token=session.token,let report,reason.trimmingCharacters(in:.whitespacesAndNewlines).count>=3 else {error="Укажите причину жалобы.";return}
        do {_ = try await API.request("/reports",token:token,body:["message_id":report.id,"reason":reason]);error="Жалоба отправлена."}
        catch {session.handle(error);self.error=error.localizedDescription}
    }
    private func leave() async {
        guard let token=session.token,!busy else{return};busy=true;defer{busy=false}
        do {_ = try await API.request("/groups/\(group.id)/leave",token:token,body:[:]);dismiss()}
        catch {session.handle(error);self.error=error.localizedDescription}
    }
}
struct GroupInfoView:View {
    @ObservedObject var session:Session
    let group:ChatGroup
    @State private var members:[Person]=[]
    @State private var selected:[Person]=[]
    @State private var error=""
    @State private var busy=false
    var body:some View {
        List {
            Section("Участники") {
                ForEach(members){p in HStack {Avatar(name:p.name,photo:p.avatar);VStack(alignment:.leading){Text(p.name);Text(p.id==group.owner ? "Владелец группы":"@"+p.login).font(.caption).foregroundStyle(.secondary)}}}
            }
            if group.owner==session.me?.id {
                GroupPeoplePicker(session:session,selected:$selected,excluded:Set(members.map{$0.id}))
                Button("Пригласить выбранных"){Task{await invite()}}.disabled(selected.isEmpty || busy)
            }
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
        }.navigationTitle(group.title).task {await refresh()}
    }
    private func refresh() async {
        guard let token=session.token else{return}
        do {members=try await API.get("/groups/\(group.id)/members",token:token)}
        catch{session.handle(error);self.error=error.localizedDescription}
    }
    private func invite() async {
        guard let token=session.token,!busy else{return};busy=true;defer{busy=false}
        do {_ = try await API.request("/groups/\(group.id)/invite",token:token,body:["members":selected.map{$0.id}]);selected=[];error="Приглашения отправлены."}
        catch{session.handle(error);self.error=error.localizedDescription}
    }
}
