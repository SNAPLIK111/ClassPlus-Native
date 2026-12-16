import SwiftUI
import UniformTypeIdentifiers
import UIKit
import AVFoundation
import AVKit
import MessageUI
import PhotosUI

@MainActor struct ModernThread:View {
    @ObservedObject var session:Session
    let chat:ChatRef
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page:ChatPage?
    @State private var older:[ChatMessage]=[]
    @State private var draft=""
    @State private var query=""
    @State private var searchOpen=false
    @State private var reply:ChatMessage?
    @State private var editing:ChatMessage?
    @State private var forwarding:ChatMessage?
    @State private var report:ChatMessage?
    @State private var reason=""
    @State private var reportOpen=false
    @State private var delete:ChatMessage?
    @State private var error=""
    @State private var sending=false
    @State private var loading=false
    @State private var importFile=false
    @State private var videoCapture=false
    @State private var photosOpen=false
    @State private var pickedPhoto:PhotosPickerItem?
    @State private var preview:FilePreview?
    @State private var ticket:CallTicket?
    @State private var incoming:IncomingCall?
    @State private var callSeen:Set<String>=[]
    @State private var groupInfo:ChatGroup?
    @State private var groupOpen=false
    @State private var lastTyping=Date.distantPast
    @StateObject private var recorder=VoiceRecorder()
    var messages:[ChatMessage] {older+(page?.messages ?? []).filter{m in !older.contains(where:{$0.id==m.id})}}
    var writable:Bool{page?.can_write==true}
    var subtitle:String {
        if page?.typing==true{return "печатает…"}
        if page?.online==true{return "в сети"}
        return chat.subtitle.isEmpty ? (chat.kind=="saved" ? "Личные заметки":""):chat.subtitle
    }
    // Separate each SwiftUI result-builder expression so Xcode can type-check
    // individual screens and presentation modifiers without one huge constraint graph.
    var body:some View {
        removalConfirmation
            .onDisappear { recorder.cancel() }
    }

    private var threadContent:some View {
        VStack(spacing:0) {
            if searchOpen { searchField }
            if let pin = page?.pinned { pinnedBar(pin) }
            if !error.isEmpty {
                Text(error).font(.caption).foregroundStyle(.orange).padding(8)
            }
            timeline
            if writable {
                composer
            } else if page != nil {
                Text("Только чтение").font(.caption).foregroundStyle(.secondary).padding(12)
            }
        }
        .background(GlassBackdrop())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden,for:.tabBar)
    }

    private var searchField:some View {
        TextField("Поиск по переписке",text:$query)
            .padding(10)
            .background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:12))
            .padding(8)
            .onChange(of:query) { _ in
                older = []
                Task { await reload() }
            }
    }

    private func pinnedBar(_ pin:Int)->some View {
        let summary = messages.first(where: { $0.id == pin })?.summary
            ?? "Закреплённое сообщение #\(pin)"
        return HStack {
            Image(systemName:"pin.fill")
            Text(summary).lineLimit(1)
            Spacer()
            Button { Task { await action(pin,"unpin") } } label: {
                Image(systemName:"xmark")
            }
        }
        .font(.subheadline)
        .padding(12)
        .background(.ultraThinMaterial)
    }

    private struct TimelineEntry:Identifiable {
        let message:ChatMessage
        let dateHeader:Date?
        var id:Int { message.id }
    }

    private var timelineEntries:[TimelineEntry] {
        let calendar = Calendar.current
        var previous:Date?
        return messages.map { message in
            let date = Date(timeIntervalSince1970:Double(message.created))
            let newDay = previous.map { !calendar.isDate($0,inSameDayAs:date) } ?? true
            previous = date
            return TimelineEntry(message:message,dateHeader:newDay ? date:nil)
        }
    }

    private var timeline:some View {
        let entries = timelineEntries
        return ScrollViewReader { reader in
            ScrollView {
                messageList(entries)
            }
            .onChange(of:page?.messages.last?.id) { _ in
                if query.isEmpty {
                    withAnimation(reduceMotion ? nil : .easeOut(duration:0.24)) {
                        reader.scrollTo("end",anchor:.bottom)
                    }
                }
            }
        }
    }

    private func messageList(_ entries:[TimelineEntry])->some View {
        LazyVStack(spacing:6) {
            if page?.has_more == true || !older.isEmpty {
                Button("Загрузить предыдущие") { Task { await loadOlder() } }
                    .disabled(loading).font(.caption).padding(8)
            }
            if entries.isEmpty {
                Empty(icon:"bubble.left",title:query.isEmpty ? "Начните разговор":"Ничего не найдено")
            }
            ForEach(entries) { entry in
                timelineRow(entry)
            }
            Color.clear.frame(height:1).id("end")
        }
        .padding(.vertical,12)
        .animation(reduceMotion ? nil : .easeOut(duration:0.23),value:entries.map(\.id))
    }

    @ViewBuilder private func timelineRow(_ entry:TimelineEntry)->some View {
        if let date = entry.dateHeader {
            dateSeparator(date)
        }
        messageRow(entry.message)
            .id(entry.id)
            .transition(AnyTransition.opacity.combined(with:.offset(x:0,y:8)))
    }

    private func dateSeparator(_ date:Date)->some View {
        Text(date.formatted(date:.abbreviated,time:.omitted))
            .font(.caption.weight(.medium))
            .foregroundStyle(cpMuted)
            .padding(.horizontal,12)
            .padding(.vertical,5)
            .background(.thinMaterial,in:Capsule())
            .padding(.top,7)
    }

    private var threadTitle:some View {
        let online = page?.online == true || page?.typing == true
        return HStack(spacing:8) {
            ChatAvatar(chat:chat,size:33)
            VStack(alignment:.leading,spacing:2) {
                Text(chat.title).font(.headline).lineLimit(1)
                Text(subtitle).font(.caption)
                    .foregroundStyle(online ? cpAccent:cpMuted)
                    .lineLimit(1)
            }
        }
    }

    private var threadMenu:some View {
        Menu {
            Button {
                searchOpen.toggle()
                if !searchOpen {
                    query = ""
                    older = []
                    Task { await reload() }
                }
            } label: {
                Label("Поиск",systemImage:"magnifyingglass")
            }
            if ["direct","group"].contains(chat.kind) {
                Button { Task { await startCall(false) } } label: {
                    Label("Аудиозвонок",systemImage:"phone")
                }
                Button { Task { await startCall(true) } } label: {
                    Label("Видеозвонок",systemImage:"video")
                }
            }
            if chat.kind == "direct" {
                Button(role:.destructive) { Task { await block() } } label: {
                    Label("Заблокировать",systemImage:"hand.raised")
                }
            }
            if chat.kind == "group" {
                Button { Task { await info() } } label: {
                    Label("Участники",systemImage:"person.2")
                }
            }
            if chat.kind == "group" || (chat.kind == "channel" && chat.owner != session.me?.id) {
                Button("Покинуть",role:.destructive) { Task { await leave() } }
            }
        } label: {
            Image(systemName:"ellipsis.circle")
        }
    }

    private var navigatedContent:some View {
        threadContent
            .toolbar {
                ToolbarItem(placement:.principal) { threadTitle }
                ToolbarItem(placement:.navigationBarTrailing) { threadMenu }
            }
            .navigationDestination(isPresented:$groupOpen) {
                if let groupInfo { GroupInfoView(session:session,group:groupInfo) }
            }
            .task {
                while !Task.isCancelled && session.me != nil {
                    await reload()
                    if ticket == nil && incoming == nil { await pollCalls() }
                    try? await Task.sleep(nanoseconds:3_000_000_000)
                }
            }
    }

    private var importedContent:some View {
        navigatedContent
            .fileImporter(isPresented:$importFile,allowedContentTypes:[.item],allowsMultipleSelection:false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { Task { await sendFile(url) } }
                case .failure(let failure):
                    error = failure.localizedDescription
                }
            }
            .photosPicker(isPresented:$photosOpen,selection:$pickedPhoto,matching:.any(of:[.images,.videos]))
            .onChange(of:pickedPhoto) { item in
                if let item { Task { await sendPhoto(item); pickedPhoto = nil } }
            }
    }

    private var sheetContent:some View {
        importedContent
            .sheet(isPresented:$videoCapture) {
                CameraVideo { url in
                    videoCapture = false
                    if let url { Task { await sendFile(url) } }
                }
            }
            .sheet(item:$preview) { file in FileViewer(file:file) }
            .sheet(item:$forwarding) { message in
                ForwardPicker(session:session,message:message) {
                    forwarding = nil
                    Task { await reload() }
                }
            }
            .fullScreenCover(item:$ticket) { call in CallScreen(session:session,ticket:call) }
    }

    private var incomingPresented:Binding<Bool> {
        Binding(get:{ incoming != nil },set:{ if !$0 { incoming = nil } })
    }

    private var callAlertContent:some View {
        sheetContent
            .alert("Входящий звонок",isPresented:incomingPresented,presenting:incoming) { call in
                Button("Принять") { Task { await respond(call,true) } }
                Button("Отклонить",role:.cancel) { Task { await respond(call,false) } }
            } message: { call in
                Text(call.caller_name+(call.video == 1 ? " · видео":" · аудио"))
            }
    }

    private var reportAlertContent:some View {
        callAlertContent
            .alert("Жалоба",isPresented:$reportOpen) {
                TextField("Причина",text:$reason)
                Button("Отправить") { Task { await sendReport() } }
                Button("Отмена",role:.cancel) {}
            }
    }

    private var deletePresented:Binding<Bool> {
        Binding(get:{ delete != nil },set:{ if !$0 { delete = nil } })
    }

    private var removalConfirmation:some View {
        reportAlertContent
            .confirmationDialog("Удалить сообщение для всех?",isPresented:deletePresented,titleVisibility:.visible,presenting:delete) { message in
                Button("Удалить",role:.destructive) {
                    Task { await action(message.id,"delete") }
                    delete = nil
                }
            }
    }

    var composer:some View {
        VStack(spacing:7) {
            if let m=editing ?? reply{HStack{Image(systemName:editing != nil ? "pencil":"arrowshape.turn.up.left");Text(m.summary).lineLimit(1);Spacer();Button{editing=nil;reply=nil}label:{Image(systemName:"xmark")}}.font(.caption).padding(.horizontal,12)}
            if recorder.active {
                HStack{Circle().fill(.red).frame(width:10,height:10);Text("Запись голоса");Spacer();Button("Отмена"){recorder.cancel()};Button("Отправить"){if let u=recorder.finish(){Task{await sendFile(u,deleteAfter:true)}}}}
                    .padding(12)
            } else {
                HStack(alignment:.bottom,spacing:9) {
                    Menu {
                        Button("Фото / видео из галереи"){photosOpen=true}
                        Button("Файл"){importFile=true}
                        Button("Записать видео"){videoCapture=true}
                        Button("Голосовое"){Task{do{try await recorder.start()}catch{self.error=error.localizedDescription}}}
                        Menu("Стикеры"){ForEach(chatEmoji,id:\.self){e in Button(e){Task{await send(extra:["sticker":e],text:"")}}}}
                    }label:{Image(systemName:"paperclip").font(.system(size:22,weight:.medium)).foregroundStyle(cpAccent).frame(width:44,height:44)}
                    TextField("Сообщение",text:$draft,axis:.vertical).lineLimit(1...4).padding(10).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:19))
                        .onChange(of:draft){s in if !s.isEmpty && Date().timeIntervalSince(lastTyping)>4{lastTyping=Date();Task{await typing()}}}
                    Button{Task{if let m=editing{await action(m.id,"edit",draft);editing=nil;draft=""}else{await send()}}}label:{Image(systemName:"paperplane.fill").font(.system(size:19,weight:.semibold)).frame(width:44,height:44).background(cpAccent,in:Circle()).foregroundStyle(cpBackground)}.buttonStyle(GlassPressStyle()).disabled(sending || draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.padding(.horizontal,10)
            }
        }.padding(.vertical,8).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:29)).overlay{RoundedRectangle(cornerRadius:29).strokeBorder(.white.opacity(0.12))}.padding(.horizontal,9).padding(.bottom,5)
    }
    func messageRow(_ m:ChatMessage)->some View {
        let own=m.sender==session.me?.id
        return HStack{
            if own{Spacer(minLength:40)}
            VStack(alignment:.leading,spacing:6){
                if !own && chat.kind != "direct" {Text(m.sender_name).font(.caption.bold()).foregroundStyle(cpAccent)}
                if let f=m.forwarded {Label("Переслано: "+f,systemImage:"arrowshape.turn.up.right").font(.caption).foregroundStyle(.secondary)}
                if let r=m.reply_text {Text(r).lineLimit(2).font(.caption).padding(8).frame(maxWidth:.infinity,alignment:.leading).background(Color.black.opacity(0.15),in:RoundedRectangle(cornerRadius:8))}
                if let sticker=m.sticker {Text(sticker).font(.system(size:52))}
                if !m.text.isEmpty{Text(m.text).font(.body).textSelection(.enabled)}
                if let f=m.file{Button{Task{await download(m)}}label:{HStack{Image(systemName:f.mime.hasPrefix("image/") ? "photo":f.mime.hasPrefix("audio/") ? "waveform":f.mime.hasPrefix("video/") ? "play.rectangle":"doc");VStack(alignment:.leading){Text(f.name).lineLimit(2);Text(ByteCountFormatter.string(fromByteCount:Int64(f.size),countStyle:.file)).font(.caption2)};Image(systemName:"arrow.down.circle")}}.buttonStyle(.plain)}
                if !m.reactions.isEmpty{HStack{ForEach(m.reactions){r in Button{Task{await action(m.id,"reaction",r.emoji)}}label:{Text("\(r.emoji) \(r.count)").font(.caption).padding(5).background(r.mine==1 ? cpAccent.opacity(0.3):Color.white.opacity(0.08),in:Capsule())}.buttonStyle(.plain)}}}
                HStack{Spacer();if m.edited != nil{Text("изм.").font(.caption2)};Text(Date(timeIntervalSince1970:Double(m.created)),style:.time).font(.caption2)}.foregroundStyle(.secondary)
            }.padding(.horizontal,13).padding(.vertical,9)
                .background(LinearGradient(colors:own ? [Color(red:0.15,green:0.37,blue:0.43),Color(red:0.12,green:0.29,blue:0.38)] : [cpPanel,Color(red:0.11,green:0.19,blue:0.27)],startPoint:.topLeading,endPoint:.bottomTrailing),in:ChatBubbleShape(own:own))
                .overlay{ChatBubbleShape(own:own).stroke(.white.opacity(0.08),lineWidth:1)}
                .frame(maxWidth:310,alignment:own ? .trailing:.leading)
                .contextMenu{
                    if writable{Button("Ответить"){reply=m;editing=nil}}
                    Button("Переслать"){forwarding=m}
                    Button("Копировать"){UIPasteboard.general.string=m.summary}
                    Menu("Реакция"){ForEach(chatEmoji,id:\.self){e in Button(e){Task{await action(m.id,"reaction",e)}}}}
                    Button("Закрепить"){Task{await action(m.id,"pin")}}
                    if own{Button("Редактировать"){editing=m;reply=nil;draft=m.text}}
                    if own || chat.owner==session.me?.id{Button("Удалить",role:.destructive){delete=m}}
                    if !own{Button("Пожаловаться"){report=m;reason="";reportOpen=true}}
                }
            if !own{Spacer(minLength:40)}
        }.padding(.horizontal,12)
    }
    func reload()async{
        guard let t=session.token,!loading else{return};loading=true;defer{loading=false}
        let q=query
        do{let result:ChatPage=try await API.get("/v3/thread/\(chat.kind)/\(chat.peer)"+chatQuery(["q":q]),token:t);if !Task.isCancelled && q==query{page=result}}
        catch{if !Task.isCancelled{session.handle(error);self.error=error.localizedDescription}}
    }
    func loadOlder()async{
        guard let t=session.token,let mid=messages.first?.id,!loading else{return};loading=true;defer{loading=false}
        do{let result:ChatPage=try await API.get("/v3/thread/\(chat.kind)/\(chat.peer)"+chatQuery(["before":String(mid),"q":query]),token:t);older=result.messages+older;if result.messages.isEmpty{error="Более ранних сообщений нет."}}catch{self.error=error.localizedDescription}
    }
    func send(extra:[String:Any]=[:],text:String?=nil)async{
        guard let t=session.token,!sending else{return};sending=true;defer{sending=false}
        var b=chat.target;b["text"]=text ?? draft;if let reply{b["reply_to"]=reply.id};for (k,v) in extra{b[k]=v}
        do{_=try await API.request("/v3/send",token:t,body:b);if text==nil{draft=""};reply=nil;error="";await reload()}catch{self.error=error.localizedDescription}
    }
    func action(_ mid:Int,_ action:String,_ value:String="")async{
        guard let t=session.token else{return};var b=chat.target;b["mid"]=mid;b["action"]=action;b["value"]=value
        do{_=try await API.request("/v3/action",token:t,body:b);older=[];error="";await reload()}catch{self.error=error.localizedDescription}
    }
    func typing()async{guard let t=session.token else{return};_=try? await API.request("/v3/typing",token:t,body:chat.target)}
    func sendReport()async{guard let t=session.token,let report else{return};do{_=try await API.request("/reports",token:t,body:["message_id":report.id,"reason":reason]);error="Жалоба отправлена."}catch{self.error=error.localizedDescription}}
    func block()async{guard let t=session.token else{return};do{_=try await API.request("/v3/block",token:t,body:["peer":chat.peer,"blocked":true]);dismiss()}catch{self.error=error.localizedDescription}}
    func info()async{guard let t=session.token else{return};do{groupInfo=try await API.get("/groups/\(chat.peer)",token:t);groupOpen=true}catch{self.error=error.localizedDescription}}
    func leave()async{guard let t=session.token else{return};do{let path=chat.kind=="channel" ? "/v3/channels/\(chat.peer)/leave":"/groups/\(chat.peer)/leave";_=try await API.request(path,token:t,body:[:]);dismiss()}catch{self.error=error.localizedDescription}}
    func pollCalls()async{
        guard let t=session.token else{return}
        if let result:[IncomingCall]=try? await API.get("/v3/calls/incoming",token:t),let c=result.first(where:{!callSeen.contains($0.id)}){callSeen.insert(c.id);incoming=c}
    }
    func respond(_ c:IncomingCall,_ accept:Bool)async{
        guard let t=session.token else{return}
        do{if accept{ticket=try await API.get("/v3/calls/\(c.id)/respond",token:t,body:["accept":true])}else{_=try await API.request("/v3/calls/\(c.id)/respond",token:t,body:["accept":false])}}catch{self.error=error.localizedDescription};incoming=nil
    }
    func startCall(_ video:Bool)async{guard let t=session.token else{return};var b=chat.target;b["video"]=video;do{ticket=try await API.get("/v3/calls",token:t,body:b)}catch{self.error=error.localizedDescription}}
    func sendPhoto(_ item:PhotosPickerItem)async{
        do {
            guard let data=try await item.loadTransferable(type:Data.self),data.count>0,data.count<=8*1024*1024 else{throw APIError(text:"Файл должен быть от 1 байта до 8 МБ.",status:413)}
            let type=item.supportedContentTypes.first ?? .data
            let name="media-"+UUID().uuidString+"."+(type.preferredFilenameExtension ?? "bin")
            await send(extra:["file_name":name,"mime":type.preferredMIMEType ?? "application/octet-stream","content":data.base64EncodedString()])
        }catch{self.error=error.localizedDescription}
    }
    func sendFile(_ url:URL,deleteAfter:Bool=false)async{
        let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()};if deleteAfter{try? FileManager.default.removeItem(at:url)}}
        do{
            let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            guard size>0 && size<=8*1024*1024 else{throw APIError(text:"Файл должен быть от 1 байта до 8 МБ.",status:413)}
            let data=try Data(contentsOf:url)
            let mime=UTType(filenameExtension:url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            await send(extra:["file_name":url.lastPathComponent,"mime":mime,"content":data.base64EncodedString()])
        }catch{self.error=error.localizedDescription}
    }
    func download(_ m:ChatMessage)async{
        guard let t=session.token else{return}
        do{let f:FilePayload=try await API.get("/v3/file/\(m.id)",token:t);guard let data=Data(base64Encoded:f.content) else{throw APIError(text:"Файл повреждён.",status:0)}
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let name=URL(fileURLWithPath:f.name).lastPathComponent
            let url=dir.appendingPathComponent(name);try data.write(to:url,options:.atomic);preview=FilePreview(url:url,mime:f.mime)
        }catch{self.error=error.localizedDescription}
    }
}
struct ForwardPicker:View {
    @ObservedObject var session:Session
    let message:ChatMessage
    let completed:()->Void
    @State private var chats:[ChatRef]=[]
    @State private var error=""
    var body:some View{NavigationStack{List{
        if !error.isEmpty{Text(error).foregroundStyle(.orange)}
        ForEach(chats.filter{$0.state=="active"}){c in Button(c.title){Task{guard let t=session.token else{return};var b=c.target;b["forward"]=message.id;do{_=try await API.request("/v3/send",token:t,body:b);completed()}catch{self.error=error.localizedDescription}}}}
    }.navigationTitle("Переслать в").task{guard let t=session.token else{return};do{chats=try await API.get("/v3/inbox",token:t)}catch{self.error=error.localizedDescription}}}}
}
