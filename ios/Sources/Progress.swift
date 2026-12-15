import SwiftUI
import Foundation

struct Homework: Codable, Identifiable {
    var id = UUID()
    var subject: String
    var text: String
    var done = false
}
struct Lesson: Codable, Identifiable {
    var id = UUID()
    var day: Int
    var subject: String
    var time: String
}
struct Note: Codable, Identifiable {
    var id = UUID()
    var text: String
    var date = Date()
}
struct LocalData: Codable {
    var nickname = ""
    var avatar = 0
    var room = 0
    var coins = 25
    var xp = 0
    var wins = 0
    var health = 80
    var energy = 80
    var mood = 80
    var lastCare = Date()
    var homework: [Homework] = []
    var lessons: [Lesson] = []
    var notes: [Note] = []
    var level: Int { 1 + xp / 100 }
}
enum CareAction { case feed, rest, play, room }
final class LocalProgress: ObservableObject {
    @Published var data: LocalData { didSet { save() } }
    private var scope: String
    private static let scopeKey = "progress.activeScope"
    init() {
        let key = UserDefaults.standard.string(forKey: Self.scopeKey) ?? "guest"
        scope = key; data = Self.load(key)
    }
    private static func load(_ key: String) -> LocalData {
        guard let bytes = UserDefaults.standard.data(forKey: "progress.v1."+key) else { return LocalData() }
        return (try? JSONDecoder().decode(LocalData.self, from: bytes)) ?? LocalData()
    }
    private func save() {
        if let bytes = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(bytes, forKey: "progress.v1."+scope)
        }
    }
    func select(_ login: String?) {
        let key = login.map { "account."+String($0) } ?? "guest"
        guard scope != key else { return }
        scope = key
        UserDefaults.standard.set(key, forKey: Self.scopeKey)
        data = Self.load(key)
    }
    func reward(xp: Int, coins: Int = 0, wins: Int = 0) {
        data.xp += xp; data.coins += coins; data.wins += wins
    }
    func tick() {
        let hours = max(0,Int(Date().timeIntervalSince(data.lastCare)/3600))
        guard hours > 0 else { return }
        let loss = min(24,hours)
        data.health = max(0,data.health-loss*2)
        data.energy = max(0,data.energy-loss*3)
        data.mood = max(0,data.mood-loss*2)
        data.lastCare = Date()
    }
    func care(_ action: CareAction) -> String {
        tick()
        switch action {
        case .feed:
            guard data.health < 100 else { return "Питомец уже сыт." }
            guard data.coins >= 5 else { return "Не хватает монет. Сыграйте в игру." }
            data.coins -= 5; data.health = min(100,data.health+25)
            return "Питомец сыт!"
        case .rest:
            guard data.energy < 100 else { return "Питомец уже отдохнул." }
            data.energy = min(100,data.energy+30); return "Энергия восстановлена."
        case .play:
            guard data.energy >= 10 else { return "Сначала дайте питомцу отдохнуть." }
            guard data.mood < 100 else { return "Питомец уже счастлив." }
            data.energy -= 10; data.mood = min(100,data.mood+20); return "Питомец рад!"
        case .room: data.room = 1-data.room; return "Комната изменена."
        }
    }
}
