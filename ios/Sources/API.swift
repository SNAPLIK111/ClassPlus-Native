import Foundation
import Security
import Combine

struct Person: Codable, Identifiable, Hashable {
    let id: Int
    let login: String
    let name: String
    let role: String
    let muted_until: Int?
    let avatar: String?
    var staff: Bool { role == "owner" || role == "moderator" }
}
struct Message: Codable, Identifiable {
    let id: Int
    let sender: Int
    let recipient: Int
    let text: String
    let created: Int
    var date: Date { Date(timeIntervalSince1970: Double(created)) }
}
struct LoginReply: Decodable { let token: String; let user: Person }
struct APIError: Error, LocalizedError {
    let text: String
    let status: Int
    var errorDescription: String? { text }
}
enum SessionKey {
    static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.classplus.native", kSecAttrAccount as String: "session"]
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func save(_ token: String) throws {
        clear()
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
            throw APIError(text: "Не удалось сохранить защищённую сессию.", status: 0)
        }
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
}
struct API {
    static let base = "https://classplus-api.onrender.com"
    static func request(_ path: String, token: String? = nil, body: [String: Any]? = nil) async throws -> Data {
        guard let url = URL(string: base + path) else { throw APIError(text: "Неверный адрес.", status: 0) }
        var req = URLRequest(url: url, timeoutInterval: 80)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let res = response as? HTTPURLResponse else { throw APIError(text: "Нет ответа сервера.", status: 0) }
        guard (200..<300).contains(res.statusCode) else {
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw APIError(text: obj?["detail"] as? String ?? "Ошибка сервера (\(res.statusCode))", status: res.statusCode)
        }
        return data
    }
    static func get<T: Decodable>(_ path: String, token: String? = nil, body: [String: Any]? = nil) async throws -> T {
        try JSONDecoder().decode(T.self, from: await request(path, token: token, body: body))
    }
    static func rows(_ path: String, token: String) async throws -> [[String: Any]] {
        try JSONSerialization.jsonObject(with: await request(path, token: token)) as? [[String: Any]] ?? []
    }
}
@MainActor final class Session: ObservableObject {
    @Published var me: Person?
    @Published var error: String?
    @Published var busy = false
    private(set) var token: String? = SessionKey.read()
    func restore() async {
        guard let token else { return }
        busy = true; defer { busy = false }
        do { me = try await API.get("/me", token: token); error = nil }
        catch { handle(error); self.error = error.localizedDescription }
    }
    func signIn(login: String, password: String, name: String?) async {
        guard !busy else { return }
        busy = true; error = nil; defer { busy = false }
        do {
            var body = ["login": login.trimmingCharacters(in: .whitespacesAndNewlines), "password": password]
            if let name { body["name"] = name }
            let reply: LoginReply = try await API.get(name == nil ? "/login" : "/register", body: body)
            try SessionKey.save(reply.token)
            token = reply.token; me = reply.user
        } catch { self.error = error.localizedDescription }
    }
    func accept(_ reply:LoginReply) throws { try SessionKey.save(reply.token);token=reply.token;me=reply.user;error=nil }
    func updateAvatar(_ value: String) async throws {
        guard let token else { throw APIError(text:"Войдите в аккаунт.",status:401) }
        do { let updated:Person = try await API.get("/profile/avatar",token:token,body:["image":value])
            if self.token == token { me=updated }
        } catch { handle(error);throw error }
    }
    func handle(_ error: Error) {
        if let e = error as? APIError, e.status == 401 { clear() }
    }
    func clear() { token = nil; me = nil; SessionKey.clear() }
    func signOut() async {
        if let token { _ = try? await API.request("/logout", token: token, body: [:]) }
        clear()
    }
}
