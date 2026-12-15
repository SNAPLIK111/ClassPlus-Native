import SwiftUI
import AVFoundation
import AVKit
import UIKit
import MessageUI
import UniformTypeIdentifiers

@MainActor final class VoiceRecorder:ObservableObject {
    @Published var active=false
    private var recorder:AVAudioRecorder?
    private var url:URL?
    func start()async throws{
        let allowed=await withCheckedContinuation{(c:CheckedContinuation<Bool,Never>) in AVAudioSession.sharedInstance().requestRecordPermission{c.resume(returning:$0)}}
        guard allowed else{throw APIError(text:"Разрешите микрофон в настройках iPhone.",status:0)}
        let location=FileManager.default.temporaryDirectory.appendingPathComponent("voice-"+UUID().uuidString+".m4a")
        let s=AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker]);try s.setActive(true)
        let r=try AVAudioRecorder(url:location,settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:22050,AVNumberOfChannelsKey:1,AVEncoderBitRateKey:48000])
        guard r.record(forDuration:300) else{throw APIError(text:"Не удалось начать запись.",status:0)}
        recorder=r;url=location;active=true
    }
    func finish()->URL?{recorder?.stop();recorder=nil;active=false;try? AVAudioSession.sharedInstance().setActive(false);let result=url;url=nil;return result}
    func cancel(){if active,let u=finish(){try? FileManager.default.removeItem(at:u)}}
}
struct FilePreview:Identifiable{let url:URL;let mime:String;var id:URL{url}}
struct FileViewer:View {
    let file:FilePreview
    @Environment(\.dismiss) var dismiss
    @State private var player:AVPlayer?
    var body:some View {
        NavigationStack{VStack{
            if file.mime.hasPrefix("image/"),let img=UIImage(contentsOfFile:file.url.path){Image(uiImage:img).resizable().scaledToFit()}
            else if file.mime.hasPrefix("audio/") || file.mime.hasPrefix("video/"){if let player{VideoPlayer(player:player).frame(minHeight:200)}}
            else {Image(systemName:"doc.fill").font(.system(size:52));Text(file.url.lastPathComponent)}
            ShareLink(item:file.url){Label("Сохранить / поделиться",systemImage:"square.and.arrow.up")}.padding()
        }.navigationTitle(file.url.lastPathComponent).navigationBarTitleDisplayMode(.inline).toolbar{Button("Готово"){dismiss()}}}
            .onAppear{if file.mime.hasPrefix("audio/") || file.mime.hasPrefix("video/"){player=AVPlayer(url:file.url)}}
            .onDisappear{player?.pause();try? FileManager.default.removeItem(at:file.url.deletingLastPathComponent())}
    }
}
struct CameraVideo:UIViewControllerRepresentable {
    let result:(URL?)->Void
    func makeCoordinator()->Coordinator{Coordinator(result)}
    func makeUIViewController(context:Context)->UIViewController{
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else{
            let c=UIViewController();DispatchQueue.main.async{result(nil)};return c
        }
        let p=UIImagePickerController();p.sourceType = .camera;p.mediaTypes=[UTType.movie.identifier];p.videoMaximumDuration=20;p.videoQuality = .typeMedium;p.delegate=context.coordinator;return p
    }
    func updateUIViewController(_ controller:UIViewController,context:Context){}
    class Coordinator:NSObject,UIImagePickerControllerDelegate,UINavigationControllerDelegate {
        let result:(URL?)->Void;init(_ result:@escaping(URL?)->Void){self.result=result}
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController){result(nil)}
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]){result(info[.mediaURL] as? URL)}
    }
}
struct SystemSMSView:View {
    @Environment(\.dismiss) var dismiss
    @State private var number=""
    @State private var text=""
    @State private var show=false
    var body:some View{NavigationStack{Form{
        TextField("Номер телефона",text:$number).keyboardType(.phonePad)
        TextField("Сообщение",text:$text,axis:.vertical)
        if MFMessageComposeViewController.canSendText(){Button("Открыть Сообщения"){show=true}.disabled(number.isEmpty)}
        else{Text("Этот iPhone не поддерживает отправку SMS.").foregroundStyle(.secondary)}
    }.navigationTitle("SMS").toolbar{Button("Закрыть"){dismiss()}}.sheet(isPresented:$show){SMSComposer(number:number,text:text){show=false}}}}
}
struct SMSComposer:UIViewControllerRepresentable {
    let number:String;let text:String;let done:()->Void
    func makeCoordinator()->Coordinator{Coordinator(done)}
    func makeUIViewController(context:Context)->MFMessageComposeViewController{let c=MFMessageComposeViewController();c.recipients=[number];c.body=text;c.messageComposeDelegate=context.coordinator;return c}
    func updateUIViewController(_ controller:MFMessageComposeViewController,context:Context){}
    class Coordinator:NSObject,MFMessageComposeViewControllerDelegate {
        let done:()->Void;init(_ done:@escaping()->Void){self.done=done}
        func messageComposeViewController(_ controller:MFMessageComposeViewController,didFinishWith result:MessageComposeResult){done()}
    }
}
