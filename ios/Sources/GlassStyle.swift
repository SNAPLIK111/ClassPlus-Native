import SwiftUI
import UIKit

struct GlassBackdrop:View {
    var body:some View {
        LinearGradient(colors:[Color(red:0.105,green:0.17,blue:0.25),cpBackground,Color(red:0.075,green:0.13,blue:0.20)],startPoint:.topLeading,endPoint:.bottomTrailing)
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
                        colors:selected ? [cpAccent.opacity(0.23),Color.cyan.opacity(0.055)] : [Color.white.opacity(0.08),cpAccent.opacity(0.035)],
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
            .background(LinearGradient(colors:[Color(red:0.17,green:0.48,blue:0.55),Color(red:0.12,green:0.32,blue:0.46)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:17))
            .overlay{RoundedRectangle(cornerRadius:17).strokeBorder(Color.white.opacity(0.25),lineWidth:1)}
            .opacity(!isEnabled ? 0.46 : configuration.isPressed ? 0.78:1)
            .scaleEffect(configuration.isPressed ? 0.98:1)
            .animation(.easeOut(duration:0.12),value:configuration.isPressed)
    }
}
enum GlassTab:String,CaseIterable,Identifiable {
    case inbox,ai,games,world,profile
    var id:String{rawValue}
    var title:String{
        switch self{case .inbox:return "Чаты";case .ai:return "Помощник";case .games:return "Игры";case .world:return "Мир";case .profile:return "Профиль"}
    }
    var icon:String{
        switch self{case .inbox:return "bubble.left.and.bubble.right";case .ai:return "sparkles";case .games:return "gamecontroller";case .world:return "house";case .profile:return "person.crop.circle"}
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
                }.buttonStyle(GlassPressStyle()).disabled(locked && selected != tab)
                    .accessibilityAddTraits(selected==tab ? .isSelected:[])
            }
        }.padding(6).glassSurface(34).shadow(color:.black.opacity(0.32),radius:14,y:5).padding(.horizontal,12).padding(.vertical,7)
    }
}
struct GlassRoot:View {
    @ObservedObject var session:Session
    @ObservedObject var progress:LocalProgress
    @State private var selected:GlassTab = .inbox
    @State private var locked=false
    @State private var notificationRoute=0
    private var selection:Binding<GlassTab> {
        Binding(get:{selected},set:{tab in if !locked || selected == tab {selected=tab}})
    }
    @ViewBuilder private func screen(_ tab:GlassTab)->some View {
        switch tab {
        case .inbox: InboxView(session:session)
        case .ai: AIView()
        case .games: GamesView(progress:progress,session:session)
        case .world: WorldView(progress:progress)
        case .profile: ProfileView(session:session,progress:progress)
        }
    }
    var body:some View {
        Group {
            if #available(iOS 26.0,*) {
                // Same system TabView structure as the original 1.0 IPA.
                // The system supplies its floating, interactive Liquid Glass material.
                TabView(selection:selection) {
                    ForEach(GlassTab.allCases){tab in
                        NavigationStack {
                            screen(tab)
                        }.tabItem{Label(tab.title,systemImage:tab.icon)}.tag(tab)
                    }
                }
            } else {
                NavigationStack {
                    screen(selected)
                        .navigationBarTitleDisplayMode(.large)
                        .safeAreaInset(edge:.bottom,spacing:0){GlassTabBar(selected:$selected,locked:locked)}
                }
            }
        }.id(notificationRoute).background(GlassBackdrop())
            .onPreferenceChange(GlassBusyKey.self){locked=$0}
            .onOpenURL { url in
                guard url.scheme=="classplus",url.host=="messages",!locked else{return}
                selected = .inbox
                notificationRoute += 1
            }
    }
}
struct GlassPressStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96:1)
            .opacity(configuration.isPressed ? 0.82:1)
            .animation(reduceMotion ? nil : .spring(response:0.27,dampingFraction:0.72),value:configuration.isPressed)
    }
}
struct ChatAvatar:View {
    let chat:ChatRef
    var size:CGFloat=54
    var body:some View {
        ZStack {
            Circle().fill(LinearGradient(colors:[cpAccent.opacity(0.38),Color(red:0.17,green:0.30,blue:0.48)],startPoint:.topLeading,endPoint:.bottomTrailing))
            if let photo=chat.avatar,let data=Data(base64Encoded:photo),let img=UIImage(data:data),!photo.isEmpty {
                Image(uiImage:img).resizable().scaledToFill().frame(width:size,height:size).clipShape(Circle())
            } else if chat.kind != "direct" {
                Image(systemName:chat.kind=="saved" ? "bookmark.fill":chat.kind=="channel" ? "megaphone.fill":"person.2.fill").font(.system(size:size*0.37,weight:.medium))
            } else {
                Text(String(chat.title.prefix(1)).uppercased()).font(.system(size:size*0.41,weight:.semibold,design:.rounded))
            }
        }.foregroundStyle(.white).frame(width:size,height:size)
        .overlay{Circle().strokeBorder(.white.opacity(0.14),lineWidth:1)}
        .accessibilityHidden(true)
    }
}
struct ChatBubbleShape:Shape {
    var own:Bool
    func path(in rect:CGRect)->Path {
        let w=rect.width,h=rect.height,r=min(19,min(w,h)/2),s=min(5,r)
        let bl=own ? r:s,br=own ? s:r
        var p=Path();p.move(to:CGPoint(x:r,y:0))
        p.addLine(to:CGPoint(x:w-r,y:0));p.addQuadCurve(to:CGPoint(x:w,y:r),control:CGPoint(x:w,y:0))
        p.addLine(to:CGPoint(x:w,y:h-br));p.addQuadCurve(to:CGPoint(x:w-br,y:h),control:CGPoint(x:w,y:h))
        p.addLine(to:CGPoint(x:bl,y:h));p.addQuadCurve(to:CGPoint(x:0,y:h-bl),control:CGPoint(x:0,y:h))
        p.addLine(to:CGPoint(x:0,y:r));p.addQuadCurve(to:CGPoint(x:r,y:0),control:.zero);p.closeSubpath()
        return p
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
