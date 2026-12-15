import SwiftUI

struct WorldView: View {
    @ObservedObject var progress: LocalProgress
    @State private var message = ""
    @State private var bounce = false
    var d: LocalData { progress.data }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack { Text("Мой питомец").font(.title2.bold()); Spacer(); Label("\(d.coins)", systemImage: "circle.hexagongrid.fill").foregroundStyle(.yellow) }
                ZStack(alignment: .bottom) {
                    Image("room\(d.room)").resizable().scaledToFill().frame(height: 236).clipped()
                    Image("hero\(d.avatar)").resizable().scaledToFit().frame(height: 170).offset(y: bounce ? -20 : 0)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { bounce = true }
                            DispatchQueue.main.asyncAfter(deadline: .now()+0.28) { withAnimation { bounce = false } }
                        }
                }.frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 19))
                meter("Здоровье", value: d.health, color: .green, icon: "heart.fill")
                meter("Энергия", value: d.energy, color: .yellow, icon: "bolt.fill")
                meter("Настроение", value: d.mood, color: cpAccent, icon: "face.smiling")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    control("Покормить · 5 монет", icon: "fork.knife", action: .feed)
                    control("Отдых", icon: "moon.stars", action: .rest)
                    control("Поиграть", icon: "gamecontroller", action: .play)
                    control("Комната", icon: "house", action: .room)
                }
                if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(cpAccent) }
            }.padding(16)
        }.background(cpBackground).navigationTitle("Мой мир")
            .onAppear { progress.tick() }
            .task { while !Task.isCancelled { try? await Task.sleep(nanoseconds: 60_000_000_000); if !Task.isCancelled { progress.tick() } } }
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
                .frame(maxWidth: .infinity, minHeight: 75).background(cpPanel).clipShape(RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
}
