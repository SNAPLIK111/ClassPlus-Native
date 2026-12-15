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
        Form{
            Section("Вход"){TextField("@логин",text:$login).textInputAutocapitalization(.never).autocorrectionDisabled();SecureField("Пароль",text:$password)}
            if let error=session.error{Text(error).foregroundStyle(.orange)}
            Button("Войти"){Task{await session.signIn(login:login,password:password,name:nil);if session.me != nil{dismiss()}}}.disabled(session.busy || login.isEmpty || password.isEmpty)
            Button("Создать аккаунт по почте"){register=true}
            Button("Забыли пароль?"){reset=true}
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
        Form{
            TextField("Электронная почта",text:$email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(sent ? "Отправить код повторно":"Отправить код"){Task{await send()}}.disabled(busy || email.isEmpty)
            if sent{
                Text("Если адрес доступен, на него отправлен шестизначный код.").font(.caption).foregroundStyle(.secondary)
                TextField("Код из письма",text:$code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                if purpose=="register"{TextField("Имя",text:$name);TextField("@логин",text:$login).textInputAutocapitalization(.never)}
                if purpose != "bind"{SecureField("Новый пароль (от 8 символов)",text:$password)}
                Button("Подтвердить"){Task{await verify()}}.disabled(busy || code.count != 6 || (purpose != "bind" && password.count<8))
            }
            if !error.isEmpty{Text(error).foregroundStyle(.orange)}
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
                Section("Уведомления"){Button("Разрешить push-уведомления"){Task{do{let ok=try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge]);if ok{UIApplication.shared.registerForRemoteNotifications();error="Регистрация устройства начата."}else{error="Уведомления запрещены в настройках."}}catch{self.error=error.localizedDescription}}}}
            }else{ProgressView()}
            if !error.isEmpty{Text(error).foregroundStyle(.orange)}
        }.navigationTitle("Конфиденциальность").navigationDestination(isPresented:$bind){MailAuthView(session:session,purpose:"bind")}
            .task{await load()}.onChange(of:bind){v in if !v{Task{await load()}}}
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
