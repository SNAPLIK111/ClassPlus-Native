import SwiftUI

struct GlassBackdrop:View {
    var body:some View {
        LinearGradient(colors:[Color(red:15.0/255.0,green:42.0/255.0,blue:30.0/255.0),cpBackground,Color(red:8.0/255.0,green:24.0/255.0,blue:22.0/255.0)],startPoint:.topLeading,endPoint:.bottomTrailing)
            .ignoresSafeArea()
    }
}
struct GlassSurface:ViewModifier {
    var radius:CGFloat=20
    var selected=false
    func body(content:Content)->some View {
        content.background{
            RoundedRectangle(cornerRadius:radius).fill(.ultraThinMaterial)
                .overlay{
                    RoundedRectangle(cornerRadius:radius).fill(LinearGradient(
                        colors:selected ? [cpAccent.opacity(0.23),Color.green.opacity(0.055)] : [Color.white.opacity(0.08),cpAccent.opacity(0.035)],
                        startPoint:.topLeading,endPoint:.bottomTrailing))
                }
        }
        .overlay{RoundedRectangle(cornerRadius:radius).strokeBorder(cpAccent.opacity(selected ? 0.55:0.16),lineWidth:1)}
    }
}
extension View {
    func glassSurface(_ radius:CGFloat=20,selected:Bool=false)->some View {modifier(GlassSurface(radius:radius,selected:selected))}
    func glassField()->some View {padding(13).glassSurface(17)}
}
struct GlassPrimaryStyle:ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
            .frame(maxWidth:.infinity,minHeight:48)
            .background(LinearGradient(colors:[Color(red:17.0/255.0,green:106.0/255.0,blue:67.0/255.0),Color(red:12.0/255.0,green:79.0/255.0,blue:64.0/255.0)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:17))
            .overlay{RoundedRectangle(cornerRadius:17).strokeBorder(Color.white.opacity(0.25),lineWidth:1)}
            .opacity(!isEnabled ? 0.46 : configuration.isPressed ? 0.78:1)
            .scaleEffect(configuration.isPressed ? 0.98:1)
            .animation(.easeOut(duration:0.12),value:configuration.isPressed)
    }
}
enum GlassTab:String,CaseIterable,Identifiable {
    case inbox,ai,games,world,school,profile
    var id:String{rawValue}
    var title:String{
        switch self{case .inbox:return "Чаты";case .ai:return "ИИ";case .games:return "Игры";case .world:return "Мир";case .school:return "Школа";case .profile:return "Профиль"}
    }
    var icon:String{
        switch self{case .inbox:return "bubble.left";case .ai:return "sparkles";case .games:return "gamecontroller";case .world:return "house";case .school:return "calendar";case .profile:return "person.crop.circle"}
    }
}
struct GlassBusyKey:PreferenceKey {
    static var defaultValue=false
    static func reduce(value:inout Bool,nextValue:()->Bool){value=value||nextValue()}
}
struct GlassTabBar:View {
    @Binding var selected:GlassTab
    var locked=false
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        HStack(spacing:2){
            ForEach(GlassTab.allCases){tab in
                Button{
                    if !locked{withAnimation(reduceMotion ? nil : .spring(response:0.34,dampingFraction:0.82)){selected=tab}}
                }label:{
                    VStack(spacing:4){
                        Image(systemName:tab.icon).font(.system(size:21,weight:selected==tab ? .semibold:.medium))
                        Text(tab.title).font(.system(size:10,weight:selected==tab ? .semibold:.regular)).lineLimit(1).minimumScaleFactor(0.75)
                    }.foregroundStyle(selected==tab ? cpAccent:cpMuted)
                    .frame(maxWidth:.infinity,minHeight:56)
                    .background{
                        if selected==tab{RoundedRectangle(cornerRadius:19).fill(LinearGradient(colors:[cpAccent.opacity(0.28),cpAccent.opacity(0.07)],startPoint:.topLeading,endPoint:.bottomTrailing))
                            .overlay{RoundedRectangle(cornerRadius:19).strokeBorder(cpAccent.opacity(0.42),lineWidth:1)}
                            .matchedGeometryEffect(id:"activeTab",in:selection)}
                    }
                }.buttonStyle(.plain).disabled(locked && selected != tab)
                    .accessibilityAddTraits(selected==tab ? .isSelected:[])
            }
        }.padding(6).glassSurface(27).shadow(color:.black.opacity(0.32),radius:14,y:5).padding(.horizontal,12).padding(.vertical,7)
    }
}
struct GlassRoot:View {
    @ObservedObject var session:Session
    @ObservedObject var progress:LocalProgress
    @State private var selected:GlassTab = .inbox
    @State private var locked=false
    @State private var notificationRoute=0
    var body:some View {
        NavigationStack {
            Group {
                switch selected {
                case .inbox: InboxView(session:session)
                case .ai: AIView()
                case .games: GamesView(progress:progress,session:session)
                case .world: WorldView(progress:progress)
                case .school: SchoolView(progress:progress)
                case .profile: ProfileView(session:session,progress:progress)
                }
            }
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.ultraThinMaterial,for:.navigationBar)
            .safeAreaInset(edge:.bottom,spacing:0){GlassTabBar(selected:$selected,locked:locked)}
            .onPreferenceChange(GlassBusyKey.self){locked=$0}
        }.id(notificationRoute).background(GlassBackdrop())
            .onOpenURL { url in
                guard url.scheme=="classplus",url.host=="messages",!locked else{return}
                selected = .inbox
                notificationRoute += 1
            }
    }
}
struct GlassMenuRow:View {
    let title:String
    let subtitle:String
    let icon:String
    var body:some View {
        HStack(spacing:13){
            Image(systemName:icon).font(.system(size:22,weight:.medium)).foregroundStyle(cpAccent)
                .frame(width:48,height:48).glassSurface(14,selected:true)
            VStack(alignment:.leading,spacing:4){
                Text(title).font(.system(size:17,weight:.semibold)).foregroundStyle(.white)
                Text(subtitle).font(.system(size:14)).foregroundStyle(cpMuted).lineLimit(2)
            }
            Spacer();Image(systemName:"chevron.right").font(.caption.weight(.semibold)).foregroundStyle(cpMuted)
        }.padding(13).glassSurface()
    }
}
