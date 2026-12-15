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
    var photo: String?
    var hygiene: Int?
    var petName: String?
    var sleeping: Bool?
    var sleepStart: Date?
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
    var cleanliness: Int { hygiene ?? 80 }
    var petTitle: String { petName ?? "Мой питомец" }
    var isSleeping: Bool { sleeping ?? false }
    var level: Int { 1 + xp / 100 }
}
enum CareAction { case feed, rest, play, room, wash }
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
        let now = Date()
        let interval: TimeInterval = data.isSleeping ? 60 : 1800
        let steps = max(0, min(1440, Int(now.timeIntervalSince(data.lastCare) / interval)))
        guard steps > 0 else { return }
        var next = data
        if next.isSleeping {
            next.energy = min(100, next.energy + steps * 5)
        } else {
            next.health = max(0,next.health-steps)
            next.energy = max(0,next.energy-steps*2)
            next.mood = max(0,next.mood-steps)
            next.hygiene = max(0,next.cleanliness-steps)
        }
        next.lastCare = now.addingTimeInterval(-now.timeIntervalSince(next.lastCare).truncatingRemainder(dividingBy: interval))
        data = next
    }
    func care(_ action: CareAction) -> String {
        tick()
        if data.isSleeping && action != .rest && action != .room { return "Сначала разбудите питомца." }
        switch action {
        case .feed:
            guard data.health < 100 else { return "Питомец уже сыт." }
            guard data.coins >= 5 else { return "Не хватает монет. Сыграйте в игру." }
            data.coins -= 5; data.health = min(100,data.health+25)
            return "Питомец сыт!"
        case .rest:
            let awake = data.isSleeping
            data.sleeping = !awake
            data.lastCare = Date()
            return awake ? "Доброе утро!" : "Питомец спит. Энергия восстанавливается на 5 за минуту."
        case .play:
            guard data.energy >= 10 else { return "Сначала дайте питомцу отдохнуть." }
            guard data.mood < 100 else { return "Питомец уже счастлив." }
            data.energy -= 10; data.mood = min(100,data.mood+20); return "Питомец рад!"
        case .wash:
            guard data.cleanliness < 100 else { return "Питомец уже чист." }
            data.hygiene = min(100,data.cleanliness+30); return "Теперь чисто!"
        case .room: data.room = 1-data.room; return "Комната изменена."
        }
    }
}
