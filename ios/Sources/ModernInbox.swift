import SwiftUI
import UIKit
struct InboxView:View {
    @ObservedObject var session:Session
    @State private var chats:[ChatRef]=[]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var folderSelection
    @State private var query=""
    @State private var filter="Все"
    @State private var archive=false
    @State private var error=""
    @State private var newChat=false
    @State private var newGroup=false
    @State private var channels=false
    @State private var privacy=false
    @State private var sms=false
    @State private var showPrefs:ChatRef?
    @State private var folder=""
    @State private var incoming:IncomingCall?
    @State private var ticket:CallTicket?
    @State private var callSeen:Set<String>=[]
    var filters:[String] {["Все","Личные","Группы","Каналы"]+Array(Set(chats.map{$0.folder}.filter{ !$0.isEmpty })).sorted()}
    var visible:[ChatRef]{
        chats.filter { c in
            (c.archived==1)==archive && (filter=="Все" || (filter=="Личные" && ["direct","saved"].contains(c.kind)) || (filter=="Группы" && c.kind=="group") || (filter=="Каналы" && c.kind=="channel") || c.folder==filter) &&
            (query.isEmpty || c.title.localizedCaseInsensitiveContains(query) || c.subtitle.localizedCaseInsensitiveContains(query) || c.last_text.localizedCaseInsensitiveContains(query))
        }
    }
    var body:some View {
        ZStack {
                GlassBackdrop()
                if session.me==nil {
                    VStack {
                        VStack(spacing:12) {
                            Image(systemName:"bubble.left.and.bubble.right").font(.system(size:45)).foregroundStyle(cpAccent)
                            Text("Чаты Класс+").font(.title2.bold())
                            Text("Войдите для переписки").font(.subheadline).foregroundStyle(cpMuted)
                            if session.busy {ProgressView()} else {NavigationLink("Войти в аккаунт"){AuthView(session:session)}.buttonStyle(GlassPrimaryStyle())}
                            if let e=session.error {Text(e).foregroundStyle(.orange)}
                        }.padding(20).glassSurface(25).padding(20).padding(.top,18)
                        Spacer()
                    }
                } else {
                    VStack(spacing:9) {
                        HStack(spacing:12){
                            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                            TextField("Поиск чатов и сообщений",text:$query).autocorrectionDisabled()
                            if !query.isEmpty {Button{query=""}label:{Image(systemName:"xmark.circle.fill")}}
                        }.padding(.horizontal,13).padding(.vertical,11).background(.thinMaterial,in:Capsule()).overlay{Capsule().strokeBorder(.white.opacity(0.10))}.padding(.horizontal,16)
                        ScrollView(.horizontal,showsIndicators:false){
                            HStack(spacing:8){
                                ForEach(filters,id:\.self){f in
                                    Button {withAnimation(reduceMotion ? nil:.spring(response:0.32,dampingFraction:0.83)){filter=f}} label:{
                                        Text(f).font(.subheadline.weight(filter==f ? .semibold:.medium)).padding(.horizontal,15).padding(.vertical,9)
                                            .background{if filter==f{Capsule().fill(cpAccent.opacity(0.16)).overlay{Capsule().strokeBorder(cpAccent.opacity(0.23))}.matchedGeometryEffect(id:"folder",in:folderSelection)}}
                                            .foregroundStyle(filter==f ? cpAccent:cpMuted)
                                    }.buttonStyle(GlassPressStyle()).accessibilityAddTraits(filter==f ? .isSelected:[])
                                }
                            }.padding(.horizontal)
                        }
                        if !error.isEmpty {Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal)}
                        List {
                            Button {withAnimation{archive.toggle()}} label:{Label(archive ? "Все чаты":"Архив",systemImage:archive ? "tray.and.arrow.up":"archivebox").foregroundStyle(cpAccent)}
                                .listRowBackground(Color.clear)
                            if visible.isEmpty {Empty(icon:"tray",title:"Нет чатов",detail:"Нажмите + для нового диалога.").listRowBackground(Color.clear)}
                            ForEach(visible){c in
                                NavigationLink{destination(c)}label:{chatRow(c)}
                                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top:0,leading:16,bottom:0,trailing:16)).listRowSeparatorTint(cpMuted.opacity(0.12))
                                    .contextMenu{
                                        Button(c.pinned==1 ? "Открепить":"Закрепить"){Task{await preference(c,pin:c.pinned==0,arch:c.archived==1,folder:c.folder)}}
                                        Button(c.archived==1 ? "Вернуть из архива":"В архив"){Task{await preference(c,pin:c.pinned==1,arch:c.archived==0,folder:c.folder)}}
                                        Button("Папка…"){folder=c.folder;showPrefs=c}
                                    }.swipeActions(edge:.trailing){Button(c.archived==1 ? "Вернуть":"В архив"){Task{await preference(c,pin:c.pinned==1,arch:c.archived==0,folder:c.folder)}}.tint(cpAccent)}
                            }
                        }.listStyle(.plain).scrollContentBackground(.hidden).animation(reduceMotion ? nil:.spring(response:0.3,dampingFraction:0.86),value:visible.map(\.id)).refreshable{await refresh()}
                    }
                }
            }.navigationTitle(archive ? "Архив":"Чаты")
                .toolbar{ToolbarItem(placement:.navigationBarLeading){if session.me != nil{Button{privacy=true}label:{Image(systemName:"slider.horizontal.3")}}}
                    ToolbarItem(placement:.navigationBarTrailing){if session.me != nil {Menu{
                        Button{newChat=true}label:{Label("Личное сообщение",systemImage:"person")}
                        Button{newGroup=true}label:{Label("Новая группа",systemImage:"person.2")}
                        Button{channels=true}label:{Label("Каналы",systemImage:"megaphone")}
                        Button{sms=true}label:{Label("Обычное SMS",systemImage:"message")}
                    }label:{Image(systemName:"square.and.pencil").font(.title3)}}}
                }
                .navigationDestination(isPresented:$newChat){PeopleView(session:session)}
                .navigationDestination(isPresented:$newGroup){GroupCreateView(session:session)}
                .navigationDestination(isPresented:$channels){ChannelsView(session:session)}
                .navigationDestination(isPresented:$privacy){ChatPrivacyView(session:session)}
                .sheet(isPresented:$sms){SystemSMSView()}
                .sheet(item:$showPrefs){c in NavigationStack{Form{TextField("Название папки",text:$folder);Button("Сохранить"){Task{await preference(c,pin:c.pinned==1,arch:c.archived==1,folder:folder);showPrefs=nil}};Button("Удалить из папки"){Task{await preference(c,pin:c.pinned==1,arch:c.archived==1,folder:"");showPrefs=nil}}}.navigationTitle("Папка")}}
                .alert("Входящий звонок",isPresented:Binding(get:{incoming != nil},set:{if !$0{incoming=nil}}),presenting:incoming){c in
                    Button("Принять"){Task{await respond(c,true)}}
                    Button("Отклонить",role:.cancel){Task{await respond(c,false)}}
                }message:{c in Text(c.caller_name+(c.video==1 ? " · видео":" · аудио"))}
                .fullScreenCover(item:$ticket){t in CallScreen(session:session,ticket:t)}
                .task(id:query){try? await Task.sleep(nanoseconds:350_000_000);if !Task.isCancelled{await refresh()}}
                .task(id:session.me?.id){
                    chats=[];error="";callSeen=[]
                    while !Task.isCancelled && session.me != nil {
                        await refresh()
                        if ticket==nil && incoming==nil {await pollCalls()}
                        try? await Task.sleep(nanoseconds:5_000_000_000)
                    }
                }
    }
    @ViewBuilder func destination(_ c:ChatRef)->some View {
        if c.state=="pending" {GroupInviteScreen(session:session,ref:c)}
        else {ModernThread(session:session,chat:c)}
    }
    func chatRow(_ c:ChatRef)->some View {
        HStack(spacing:12) {
            ChatAvatar(chat:c)
            VStack(alignment:.leading,spacing:6){
                HStack(spacing:6){
                    Text(c.title).font(.system(size:16,weight:.semibold)).lineLimit(1)
                    if c.pinned==1{Image(systemName:"pin.fill").font(.caption2).foregroundStyle(cpAccent)}
                    Spacer(minLength:4)
                    if c.last_created>0{Text(chatTime(c.last_created)).font(.caption2).foregroundStyle(cpMuted)}
                }
                Text(c.last_text.isEmpty ? c.subtitle:c.last_text)
                    .font(.system(size:14)).foregroundStyle(cpMuted).lineLimit(1)
            }
        }.frame(minHeight:73).contentShape(Rectangle())
    }
    func chatTime(_ seconds:Int)->String {
        let date=Date(timeIntervalSince1970:Double(seconds))
        if Calendar.current.isDateInToday(date){return date.formatted(date:.omitted,time:.shortened)}
        if Calendar.current.isDateInYesterday(date){return "Вчера"}
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
    func refresh()async{
        guard let t=session.token else{return}
        let q=query
        do{let result:[ChatRef]=try await API.get("/v3/inbox"+chatQuery(["q":q]),token:t);if !Task.isCancelled && session.token==t && q==query{chats=result;error=""}}
        catch{if !Task.isCancelled{session.handle(error);self.error=error.localizedDescription}}
    }
    func preference(_ c:ChatRef,pin:Bool,arch:Bool,folder:String)async{
        guard let t=session.token else{return}
        var b=c.target;b["pinned"]=pin;b["archived"]=arch;b["folder"]=folder
        do{_=try await API.request("/v3/preferences",token:t,body:b);await refresh()}catch{self.error=error.localizedDescription}
    }
    func pollCalls()async{
        guard let t=session.token else{return}
        if let result:[IncomingCall]=try? await API.get("/v3/calls/incoming",token:t),let c=result.first(where:{!callSeen.contains($0.id)}){callSeen.insert(c.id);incoming=c}
    }
    func respond(_ c:IncomingCall,_ accept:Bool)async{
        guard let t=session.token else{return}
        do{if accept{ticket=try await API.get("/v3/calls/\(c.id)/respond",token:t,body:["accept":true])}else{_=try await API.request("/v3/calls/\(c.id)/respond",token:t,body:["accept":false])}}catch{self.error=error.localizedDescription};incoming=nil
    }
}
struct ChannelsView:View {
    @ObservedObject var session:Session
    @State private var channels:[ChannelEntry]=[]
    @State private var title=""
    @State private var query=""
    @State private var error=""
    @State private var chosen:ChatRef?
    @State private var open=false
    var body:some View{
        List{
            Section("Новый канал"){TextField("Название",text:$title);Button("Создать"){Task{await create()}}.disabled(title.trimmingCharacters(in:.whitespaces).isEmpty)}
            Section("Каталог каналов"){ForEach(channels){c in Button{Task{await join(c)}}label:{HStack{Image(systemName:"megaphone");Text(c.title);Spacer();Text(c.joined==1 ? "Открыть":"Вступить").font(.caption).foregroundStyle(cpAccent)}}}}
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
        }.navigationTitle("Каналы").searchable(text:$query,prompt:"Название канала")
            .task(id:query){try? await Task.sleep(nanoseconds:250_000_000);await refresh()}
            .navigationDestination(isPresented:$open){if let chosen{ModernThread(session:session,chat:chosen)}}
    }
    func refresh()async{guard let t=session.token else{return};do{channels=try await API.get("/v3/channels"+chatQuery(["q":query]),token:t)}catch{self.error=error.localizedDescription}}
    func create()async{guard let t=session.token else{return};do{chosen=try await API.get("/v3/channels",token:t,body:["title":title]);title="";open=true;await refresh()}catch{self.error=error.localizedDescription}}
    func join(_ c:ChannelEntry)async{guard let t=session.token else{return};do{if c.joined==0{_=try await API.request("/v3/channels/\(c.id)/join",token:t,body:[:])};chosen=ChatRef(kind:"channel",peer:c.id,title:c.title,subtitle:"Канал",owner:c.owner);open=true;await refresh()}catch{self.error=error.localizedDescription}}
}
struct ThreadView:View {
    @ObservedObject var session:Session
    let peer:Person
    var body:some View {ModernThread(session:session,chat:ChatRef(kind:"direct",peer:peer.id,title:peer.name,subtitle:"@"+peer.login,avatar:peer.avatar))}
}
struct GroupThreadView:View {
    @ObservedObject var session:Session
    let group:ChatGroup
    var body:some View {
        if group.state=="pending"{GroupInviteScreen(session:session,ref:ChatRef(kind:"group",peer:group.id,title:group.title,state:"pending",owner:group.owner))}
        else{ModernThread(session:session,chat:ChatRef(kind:"group",peer:group.id,title:group.title,subtitle:"Группа",owner:group.owner))}
    }
}
struct GroupInviteScreen:View {
    @ObservedObject var session:Session
    @State var ref:ChatRef
    @Environment(\.dismiss) var dismiss
    @State private var error=""
    var body:some View {
        if ref.state=="active"{ModernThread(session:session,chat:ref)}
        else{VStack(spacing:20){Empty(icon:"person.2.fill",title:ref.title,detail:"Приглашение в группу");Button("Принять"){Task{await respond(true)}}.buttonStyle(.borderedProminent);Button("Отказаться",role:.destructive){Task{await respond(false)}};Text(error).foregroundStyle(.orange)}.navigationTitle("Приглашение")}
    }
    func respond(_ accept:Bool)async{guard let t=session.token else{return};do{_=try await API.request("/groups/\(ref.peer)/respond",token:t,body:["accept":accept]);if accept{ref.state="active"}else{dismiss()}}catch{self.error=error.localizedDescription}}
}
