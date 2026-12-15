import SwiftUI

struct WorldView: View {
    @ObservedObject var progress: LocalProgress
    @State private var message = ""
    @State private var bounce = false
    @State private var rename = false
    @State private var name = ""
    @State private var position: CGFloat = 0
    @GestureState private var drag: CGFloat = 0
    var d: LocalData { progress.data }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button { name = d.petTitle; rename = true } label: { Label(d.petTitle, systemImage: "pencil").font(.title3.bold()) }.buttonStyle(.plain)
                    Spacer()
                    Label("\(d.coins)", systemImage: "circle.hexagongrid.fill").foregroundStyle(.yellow)
                }
                GeometryReader { geo in
                    let size = geo.size
                    let bound = max(0, (size.width-130)/2)
                    ZStack(alignment: .bottom) {
                        Image("room\(d.room)").resizable().scaledToFill().frame(width:size.width,height:size.height).clipped()
                        if d.isSleeping { Color.black.opacity(0.35) }
                        Image("hero\(d.avatar)").resizable().scaledToFit().frame(width: 140,height: 170)
                            .rotationEffect(.degrees(d.isSleeping ? -80 : 0))
                            .offset(x: min(bound,max(-bound,position+drag)),y:d.isSleeping ? 27 : (bounce ? -22 : -8))
                            .onTapGesture {
                                guard !d.isSleeping else { return }
                                withAnimation(.spring()) { bounce = true }
                                DispatchQueue.main.asyncAfter(deadline: .now()+0.3) { withAnimation { bounce = false } }
                            }
                            .gesture(DragGesture(minimumDistance: 8).updating($drag) { v,s,_ in if !d.isSleeping { s=v.translation.width } }.onEnded { v in if !d.isSleeping { position=min(bound,max(-bound,position+v.translation.width)) } })
                        if d.isSleeping {
                            Text("Zzz").font(.title.bold()).foregroundStyle(.white).offset(y:-130)
                        }
                    }.frame(width:size.width,height:size.height).clipShape(RoundedRectangle(cornerRadius: 20))
                }.frame(height: 275)
                meter("Здоровье", value: d.health, color: .green, icon: "heart.fill")
                meter("Энергия", value: d.energy, color: .yellow, icon: "bolt.fill")
                meter("Настроение", value: d.mood, color: cpAccent, icon: "face.smiling")
                meter("Чистота", value: d.cleanliness, color: .cyan, icon: "drop.fill")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    control("Покормить · 5 монет", icon: "fork.knife", action: .feed)
                    control(d.isSleeping ? "Разбудить" : "Спать", icon: "moon.stars", action: .rest)
                    control("Поиграть", icon: "gamecontroller", action: .play)
                    control("Помыть", icon: "drop", action: .wash)
                    control("Сменить комнату", icon: "house", action: .room)
                }
                if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(cpAccent) }
            }.padding(16)
        }.background(cpBackground).navigationTitle("Мой мир")
            .alert("Имя питомца",isPresented:$rename) {
                TextField("Имя",text:$name)
                Button("Сохранить") { let n=name.trimmingCharacters(in:.whitespacesAndNewlines); if !n.isEmpty { progress.data.petName=String(n.prefix(30)) } }
                Button("Отмена",role:.cancel){}
            }
            .onAppear { progress.tick() }
            .task { while !Task.isCancelled { try? await Task.sleep(nanoseconds: 15_000_000_000); if !Task.isCancelled { progress.tick() } } }
    }
    func meter(_ name: String, value: Int, color: Color, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Label(name, systemImage: icon); Spacer(); Text("\(value)/100").foregroundStyle(.secondary) }.font(.subheadline)
            ProgressView(value: Double(value), total: 100).tint(color)
        }
    }
    func control(_ label: String, icon: String, action: CareAction) -> some View {
        Button { message = progress.care(action) } label: {
            VStack(spacing: 8) { Image(systemName: icon).font(.title2); Text(label).font(.subheadline).multilineTextAlignment(.center) }
                .frame(maxWidth: .infinity, minHeight: 72).background(cpPanel).clipShape(RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).disabled(d.isSleeping && action != .rest && action != .room)
    }
}
