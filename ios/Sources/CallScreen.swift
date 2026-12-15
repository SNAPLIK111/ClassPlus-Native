import SwiftUI
import UIKit
import LiveKit
struct NativeVideoSurface:UIViewRepresentable {
    let track:VideoTrack
    func makeUIView(context:Context)->VideoView {
        let v=VideoView();v.track=track;return v
    }
    func updateUIView(_ uiView:VideoView,context:Context){uiView.track=track}
    static func dismantleUIView(_ uiView:VideoView,coordinator:()){uiView.track=nil}
}
struct CallScreen:View {
    @ObservedObject var session:Session
    let ticket:CallTicket
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var scenePhase
    @StateObject private var room=Room()
    @State private var status="Соединение…"
    @State private var mic=true
    @State private var camera=false
    @State private var tracks:[VideoTrack]=[]
    @State private var ended=false
    @State private var connected=false
    var body:some View {
        ZStack{
            GlassBackdrop()
            VStack(spacing:18){
                Text(ticket.video ? "Видеозвонок":"Аудиозвонок").font(.title2.bold())
                Text(status).foregroundStyle(.secondary)
                if tracks.isEmpty{Spacer();Image(systemName:ticket.video ? "video.fill":"phone.fill").font(.system(size:72)).foregroundStyle(cpAccent);Spacer()}
                else{ScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:150))],spacing:10){ForEach(Array(tracks.enumerated()),id:\.offset){_,track in NativeVideoSurface(track:track).frame(height:230).clipShape(RoundedRectangle(cornerRadius:20))}}}}
                HStack(spacing:22){
                    Button{Task{await toggleMic()}}label:{Image(systemName:mic ? "mic.fill":"mic.slash.fill").frame(width:62,height:62).background(.ultraThinMaterial,in:Circle())}.disabled(!connected)
                    if ticket.video{Button{Task{await toggleCamera()}}label:{Image(systemName:camera ? "video.fill":"video.slash.fill").frame(width:62,height:62).background(.ultraThinMaterial,in:Circle())}.disabled(!connected)}
                    Button{Task{await end()}}label:{Image(systemName:"phone.down.fill").foregroundStyle(.white).frame(width:66,height:66).background(Color.red,in:Circle())}
                }
            }.padding(24)
        }.task{
            do{
                try await room.connect(url:ticket.url,token:ticket.token)
                try await room.localParticipant.setMicrophone(enabled:true)
                if ticket.video{try await room.localParticipant.setCamera(enabled:true);camera=true}
                connected=true;status="Ожидание участников…"
                var count=0
                while !Task.isCancelled && !ended{
                    let remotes=room.remoteParticipants.values
                    var next:[VideoTrack]=[]
                    for participant in remotes{for pub in participant.videoTracks{if let track=pub.track as? VideoTrack{next.append(track)}}}
                    if camera {for pub in room.localParticipant.videoTracks{if let track=pub.track as? VideoTrack{next.append(track)}}}
                    tracks=next
                    status=remotes.isEmpty ? "Ожидание участников…":"Участников: \(remotes.count+1)"
                    if count%4==0,let t=session.token{do{_=try await API.request("/v3/calls/\(ticket.id)/status",token:t)}catch let e as APIError where e.status==404 || e.status==403 || e.status==401{await end();return}catch{}}
                    count+=1
                    try? await Task.sleep(nanoseconds:1_000_000_000)
                }
            }catch{if !ended{status=error.localizedDescription;await room.disconnect();connected=false}}
        }.onDisappear{if !ended{Task{await end(close:false)}}}.onChange(of:scenePhase){phase in if phase == .background{Task{await end()}}}.interactiveDismissDisabled()
    }
    func toggleMic()async{do{try await room.localParticipant.setMicrophone(enabled:!mic);mic.toggle()}catch{status=error.localizedDescription}}
    func toggleCamera()async{do{try await room.localParticipant.setCamera(enabled:!camera);camera.toggle()}catch{status=error.localizedDescription}}
    func end(close:Bool=true)async{guard !ended else{return};ended=true;connected=false;await room.disconnect();if let t=session.token{_=try? await API.request("/v3/calls/\(ticket.id)/leave",token:t,body:[:])};if close{dismiss()}}
}
