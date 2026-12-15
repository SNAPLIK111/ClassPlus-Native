import SwiftUI

struct AchievementsView: View {
    @ObservedObject var progress: LocalProgress
    var body: some View {
        List {
            badge("Первая победа", progress.data.wins >= 1, "Победите в одиночной игре.")
            badge("Пять побед", progress.data.wins >= 5, "Выиграйте пять раз.")
            badge("Уровень 5", progress.data.level >= 5, "Получите 400 XP.")
            badge("Накопления", progress.data.coins >= 100, "Соберите 100 монет.")
        }.scrollContentBackground(.hidden).background(GlassBackdrop()).navigationTitle("Достижения")
    }
    func badge(_ title:String,_ done:Bool,_ detail:String) -> some View {
        HStack {
            Image(systemName:done ? "trophy.fill" : "lock").foregroundStyle(done ? Color.yellow : Color.secondary).font(.title2)
            VStack(alignment:.leading) { Text(title).bold();Text(detail).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            if done { Image(systemName:"checkmark.circle.fill").foregroundStyle(cpAccent) }
        }
    }
}
struct SettingsView: View {
    @ObservedObject var session: Session
    @State private var status=""
    @State private var busy=false
    var body: some View {
        Form {
            Section("Сервер Класс+ (фиксированный)") {
                Text(API.base).font(.footnote).textSelection(.enabled)
                Button("Проверить соединение") { Task {
                    busy=true;defer{busy=false}
                    do {
                        let data=try await API.request("/health")
                        let json=try JSONSerialization.jsonObject(with:data) as? [String:Any]
                        status=(json?["groups"] as? Bool == true && json?["avatars"] as? Bool == true) ? "Подключено · группы и фото доступны" : "Подключено · нужен сервер 3.0 для групп и фото"
                    } catch { status=error.localizedDescription }
                }}.disabled(busy)
                if busy { ProgressView() }
                if !status.isEmpty {Text(status).font(.subheadline)}
            }
            Section("Нейросеть") {
                Text(Model.installedChoice?.title ?? "Не загружена")
                Text("Выбор и удаление модели — в меню чата ИИ.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Хранилище") { Text("Мир, школа и опыт сохраняются локально. Сообщения и онлайн-партии хранятся на сервере.").font(.subheadline) }
            Text("Класс+ · 3.2.0").foregroundStyle(.secondary)
        }.scrollContentBackground(.hidden).background(GlassBackdrop()).navigationTitle("Настройки")
    }
}
