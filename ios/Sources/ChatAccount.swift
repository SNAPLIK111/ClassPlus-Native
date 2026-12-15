import SwiftUI
import UIKit
import UserNotifications
struct AuthView:View {
    @ObservedObject var session:Session
    @Environment(\.dismiss) var dismiss
    @State private var login=""
    @State private var password=""
    @State private var register=false
    @State private var reset=false
    var body:some View {
        ZStack{
            GlassBackdrop()
            ScrollView{
                VStack(spacing:16){
                    VStack(spacing:9){
                        Image(systemName:"person.crop.circle").font(.system(size:44,weight:.light)).foregroundStyle(cpAccent)
                        Text("Класс+").font(.title.bold())
                        Text("Войдите в свой аккаунт").font(.subheadline).foregroundStyle(cpMuted)
                    }.frame(maxWidth:.infinity).padding(24).glassSurface(27)
                    VStack(spacing:12){
                        TextField("@логин",text:$login).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username).glassField()
                        SecureField("Пароль",text:$password).textContentType(.password).glassField()
                        if let error=session.error{Text(error).foregroundStyle(.orange).font(.footnote)}
                        Button("Войти"){Task{await session.signIn(login:login,password:password,name:nil);if session.me != nil{dismiss()}}}
                            .buttonStyle(GlassPrimaryStyle()).disabled(session.busy || login.isEmpty || password.isEmpty)
                        if session.busy{ProgressView()}
                    }.padding(16).glassSurface(25)
                    Button("Создать аккаунт по почте"){register=true}.padding(8)
                    Button("Забыли пароль?"){reset=true}.font(.subheadline)
                }.padding(20)
            }
        }.navigationTitle("Класс+").navigationDestination(isPresented:$register){MailAuthView(session:session,purpose:"register")}
            .navigationDestination(isPresented:$reset){MailAuthView(session:session,purpose:"reset")}
            .onChange(of:session.me?.id){v in if v != nil{dismiss()}}
    }
}
struct MailAuthView:View {
    @ObservedObject var session:Session
    let purpose:String
    @Environment(\.dismiss) var dismiss
    @State private var email=""
    @State private var code=""
    @State private var name=""
    @State private var login=""
    @State private var password=""
    @State private var sent=false
    @State private var error=""
    @State private var busy=false
    var body:some View{
        ZStack{
            GlassBackdrop()
            ScrollView{
                VStack(spacing:16){
                    VStack(spacing:9){
                        Image(systemName:"envelope.badge.shield.half.filled").font(.system(size:40,weight:.light)).foregroundStyle(cpAccent)
                        Text("Подтверждение почты").font(.title2.bold())
                        Text("Введите адрес электронной почты, чтобы получить код.").font(.subheadline).multilineTextAlignment(.center).foregroundStyle(cpMuted)
                    }.frame(maxWidth:.infinity).padding(24).glassSurface(27)
                    VStack(spacing:12){
                        TextField("Электронная почта",text:$email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.emailAddress).glassField()
                        Button(sent ? "Отправить код повторно":"Отправить код"){Task{await send()}}
                            .buttonStyle(GlassPrimaryStyle()).disabled(busy || email.isEmpty)
                        if sent{
                            Text("Если адрес доступен, на него отправлен шестизначный код.").font(.caption).foregroundStyle(cpMuted)
                            TextField("Код из письма",text:$code).keyboardType(.numberPad).textContentType(.oneTimeCode).glassField()
                            if purpose=="register"{
                                TextField("Имя",text:$name).glassField()
                                TextField("@логин",text:$login).textInputAutocapitalization(.never).glassField()
                            }
                            if purpose != "bind"{SecureField("Новый пароль (от 8 символов)",text:$password).glassField()}
                            Button("Подтвердить"){Task{await verify()}}.buttonStyle(GlassPrimaryStyle())
                                .disabled(busy || code.count != 6 || (purpose != "bind" && password.count<8))
                        }
                        if busy{ProgressView()}
                        if !error.isEmpty{Text(error).foregroundStyle(.orange).font(.footnote)}
                    }.padding(16).glassSurface(25)
                }.padding(20)
            }
        }.navigationTitle(purpose=="register" ? "Регистрация":purpose=="reset" ? "Восстановление":"Привязать почту")
    }
    func send()async{busy=true;defer{busy=false};do{_=try await API.request("/v3/email/code",token:purpose=="bind" ? session.token:nil,body:["email":email,"purpose":purpose]);sent=true;error=""}catch{self.error=error.localizedDescription}}
    func verify()async{
        busy=true;defer{busy=false}
        let b=["email":email,"purpose":purpose,"code":code,"name":name,"login":login,"password":password]
        do{
            if purpose=="register"{let r:LoginReply=try await API.get("/v3/email/verify",body:b);try session.accept(r)}
            else{_=try await API.request("/v3/email/verify",token:purpose=="bind" ? session.token:nil,body:b)}
            dismiss()
        }catch{self.error=error.localizedDescription}
    }
}
struct ChatPrivacyView:View {
    @ObservedObject var session:Session
    @State private var status:PrivacyState?
    @State private var online=true
    @State private var dm=true
    @State private var error=""
    @State private var bind=false
    @State private var pushCode=""
    @State private var pushBusy=false
    @Environment(\.openURL) private var openURL
    private struct WebPairReply: Decodable { let code: String }
    var body:some View{
        Form{
            if status != nil{
                Section("Конфиденциальность"){
                    Toggle("Показывать онлайн",isOn:$online)
                    Toggle("Принимать личные сообщения",isOn:$dm)
                    Button("Сохранить"){Task{await save()}}
                }
                Section("Заблокированные"){if status?.blocked.isEmpty==true{Text("Список пуст").foregroundStyle(.secondary)}
                    ForEach(status?.blocked ?? []){p in HStack{Text(p.name);Spacer();Button("Разблокировать"){Task{await unblock(p)}}.font(.caption)}}
                }
                if status?.has_email==false{Button("Привязать электронную почту"){bind=true}}
                else{Text("Электронная почта подтверждена").foregroundStyle(.secondary)}
                Section("Уведомления"){
                    Button("Настроить веб-уведомления бесплатно"){
                        if let url=URL(string:API.base+"/notifications/"){openURL(url)}
                    }
                    Text("В Safari добавьте страницу на экран «Домой». Откройте её значок и вставьте код из Класс+.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Создать и скопировать код"){Task{await pairWebPush()}}.disabled(pushBusy)
                    if !pushCode.isEmpty { Text("Код скопирован. Действует 10 минут.").font(.footnote).foregroundStyle(cpAccent) }
                    Button("Разрешить нативные push-уведомления"){Task{do{let ok=try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge]);if ok{UIApplication.shared.registerForRemoteNotifications();error="Регистрация устройства начата."}else{error="Уведомления запрещены в настройках."}}catch{self.error=error.localizedDescription}}}}
            }else{ProgressView()}
            if !error.isEmpty{Text(error).foregroundStyle(.orange)}
        }.navigationTitle("Конфиденциальность").navigationDestination(isPresented:$bind){MailAuthView(session:session,purpose:"bind")}
            .task{await load()}.onChange(of:bind){v in if !v{Task{await load()}}}
    }
    func pairWebPush() async {
        guard let t=session.token, !pushBusy else{return}
        pushBusy=true;pushCode="";defer{pushBusy=false}
        do{
            let reply:WebPairReply=try await API.get("/v3/web-push/pair",token:t,body:[:])
            guard session.token==t else{return}
            UIPasteboard.general.setItems([["public.utf8-plain-text": reply.code]], options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(600)])
            pushCode=reply.code;error=""
        }catch{self.error=error.localizedDescription}
    }
    func load()async{guard let t=session.token else{return};do{let p:PrivacyState=try await API.get("/v3/privacy",token:t);status=p;online=p.show_online;dm=p.allow_dm}catch{self.error=error.localizedDescription}}
    func save()async{guard let t=session.token else{return};do{_=try await API.request("/v3/privacy",token:t,body:["show_online":online,"allow_dm":dm]);error="Сохранено";await load()}catch{self.error=error.localizedDescription}}
    func unblock(_ p:Person)async{guard let t=session.token else{return};do{_=try await API.request("/v3/block",token:t,body:["peer":p.id,"blocked":false]);await load()}catch{self.error=error.localizedDescription}}
}
final class PushDelegate:NSObject,UIApplicationDelegate,UNUserNotificationCenterDelegate {
    func application(_ application:UIApplication,didFinishLaunchingWithOptions launchOptions:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool{UNUserNotificationCenter.current().delegate=self;return true}
    func application(_ application:UIApplication,didRegisterForRemoteNotificationsWithDeviceToken deviceToken:Data){
        let key=deviceToken.map{String(format:"%02x",$0)}.joined()
        guard let t=SessionKey.read() else{return}
        Task{_=try? await API.request("/v3/push/register",token:t,body:["platform":"ios","token":key])}
    }
    func application(_ application:UIApplication,didFailToRegisterForRemoteNotificationsWithError error:Error){print("Push registration failed:",error.localizedDescription)}
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void){completionHandler([.banner,.sound])}
}
