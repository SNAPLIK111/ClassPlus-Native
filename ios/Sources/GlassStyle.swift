import SwiftUI

struct GlassBackdrop:View {
    var body:some View {
        LinearGradient(colors:[Color(red:35.0/255.0,green:34.0/255.0,blue:72.0/255.0),cpBackground,Color(red:14.0/255.0,green:32.0/255.0,blue:49.0/255.0)],startPoint:.topLeading,endPoint:.bottomTrailing)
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
                        colors:selected ? [cpAccent.opacity(0.23),Color.cyan.opacity(0.09)] : [Color.white.opacity(0.08),Color.blue.opacity(0.035)],
                        startPoint:.topLeading,endPoint:.bottomTrailing))
                }
        }
        .overlay{RoundedRectangle(cornerRadius:radius).strokeBorder(cpAccent.opacity(selected ? 0.55:0.18),lineWidth:1)}
    }
}
extension View {
    func glassSurface(_ radius:CGFloat=20,selected:Bool=false)->some View {modifier(GlassSurface(radius:radius,selected:selected))}
    func glassField()->some View {padding(13).glassSurface(17)}
}
struct GlassPrimaryStyle:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
            .frame(maxWidth:.infinity,minHeight:48)
            .background(LinearGradient(colors:[Color(red:91.0/255.0,green:70.0/255.0,blue:169.0/255.0),Color(red:49.0/255.0,green:88.0/255.0,blue:133.0/255.0)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:17))
            .overlay{RoundedRectangle(cornerRadius:17).strokeBorder(Color.white.opacity(0.25),lineWidth:1)}
            .opacity(configuration.isPressed ? 0.78:1)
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
    var body:some View {
        HStack(spacing:2){
            ForEach(GlassTab.allCases){tab in
                Button{
                    if !locked{withAnimation(.easeInOut(duration:0.18)){selected=tab}}
                }label:{
                    VStack(spacing:4){
                        Image(systemName:tab.icon).font(.system(size:21,weight:.medium))
                        Text(tab.title).font(.system(size:10,weight:selected==tab ? .semibold:.regular)).lineLimit(1).minimumScaleFactor(0.75)
                    }.foregroundStyle(selected==tab ? cpAccent:cpMuted)
                    .frame(maxWidth:.infinity,minHeight:56)
                    .background{
                        if selected==tab{RoundedRectangle(cornerRadius:18).fill(cpAccent.opacity(0.15)).overlay{RoundedRectangle(cornerRadius:18).strokeBorder(cpAccent.opacity(0.42),lineWidth:1)}}
                    }
                }.buttonStyle(.plain).disabled(locked && selected != tab)
                    .accessibilityAddTraits(selected==tab ? .isSelected:[])
            }
        }.padding(5).glassSurface(25).padding(.horizontal,8).padding(.vertical,5)
    }
}
struct GlassRoot:View {
    @ObservedObject var session:Session
    @ObservedObject var progress:LocalProgress
    @State private var selected:GlassTab = .inbox
    @State private var locked=false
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
        }.background(GlassBackdrop())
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
