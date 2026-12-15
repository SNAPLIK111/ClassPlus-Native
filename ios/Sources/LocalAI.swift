import Foundation
import CryptoKit
import Combine
import SwiftUI
import UIKit
import os

struct AILine: Codable, Identifiable {
    var id = UUID()
    let own: Bool
    let text: String
}
enum ModelChoice: String, CaseIterable, Identifiable {
    case strong, lite
    var id: String { rawValue }
    var title: String { self == .strong ? "Qwen3 1.7B · 1,67 ГБ" : "Qwen2.5 0.5B · 429 МБ" }
    var size: Int64 { self == .strong ? 1673006784 : 428730208 }
    var sha: String {
        self == .strong ? "0291773ce268bde3399b600674992e2085d828848377808805e149040a7d6578" : "7671c0c304e6ce5a7fc577bcb12aba01e2c155cc2efd29b2213c95b18edaf6ed"
    }
    var url: URL {
        URL(string: self == .strong
            ? "https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/e8e713d99f327fd01e47f1992a910a9e4cacf312/Qwen3-1.7B-Q6_K.gguf"
            : "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/12145bd1d629190a4d44254073650877954d02c9/qwen2.5-0.5b-instruct-q4_0.gguf")!
    }
    var minimumRAM: Int { self == .strong ? 3500 : 1800 }
    var recommendedRAM: Int { self == .strong ? 5500 : 3800 }
}
enum Model {
    static var folder: URL {
        let p = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ClassPlusAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        return p
    }
    static var file: URL { folder.appendingPathComponent("qwen.gguf") }
    static var historyFile: URL { folder.appendingPathComponent("history.json") }
    static var installedChoice: ModelChoice? {
        let size = ((try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? NSNumber)?.int64Value
        return ModelChoice.allCases.first { $0.size == size }
    }
    static var ram: Int { Int(ProcessInfo.processInfo.physicalMemory / 1_048_576) }
    static var availableRAM: Int { Int(os_proc_available_memory() / 1_048_576) }
    static var preferred: ModelChoice {
        if let raw = UserDefaults.standard.string(forKey:"ai.modelChoice"), let choice = ModelChoice(rawValue:raw) { return choice }
        return ram >= ModelChoice.strong.minimumRAM ? .strong : .lite
    }
    static var freeDisk: Int64 { (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0 }
    static func download(_ choice: ModelChoice) async throws {
        let size = choice.size, sha = choice.sha, url = choice.url
        let (temp, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let r = response as? HTTPURLResponse, r.statusCode == 200 else { throw APIError(text: "Не удалось скачать модель.", status: 0) }
        try Task.checkCancellation()
        try await Task.detached(priority: .utility) {
            let attrs = try FileManager.default.attributesOfItem(atPath: temp.path)
            guard (attrs[.size] as? NSNumber)?.int64Value == size else { throw APIError(text: "Неверный размер модели.", status: 0) }
            let handle = try FileHandle(forReadingFrom: temp); defer { try? handle.close() }
            var hash = SHA256()
            while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty { hash.update(data: chunk) }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha else { throw APIError(text: "Проверка модели не пройдена.", status: 0) }
        }.value
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: file.path) {
            _ = try FileManager.default.replaceItemAt(file, withItemAt: temp)
        } else { try FileManager.default.moveItem(at: temp, to: file) }
        var dest = file
        var flags = URLResourceValues(); flags.isExcludedFromBackup = true
        try? dest.setResourceValues(flags)
    }
    static func history() -> [AILine] {
        guard let data = try? Data(contentsOf: historyFile) else { return [] }
        return (try? JSONDecoder().decode([AILine].self, from: data)) ?? []
    }
    static func save(_ lines: [AILine]) throws {
        try JSONEncoder().encode(Array(lines.suffix(100))).write(to: historyFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func prompt(_ lines: [AILine], choice: ModelChoice) -> String {
        var kept: [(String,String)] = []; var remaining = choice == .strong ? 3200 : 1600
        for line in lines.reversed() {
            if remaining < 100 { break }
            let clean = String(line.text.prefix(min(remaining,line.own ? 1600 : 1000)))
                .replacingOccurrences(of: "<|im_start|>", with: "")
                .replacingOccurrences(of: "<|im_end|>", with: "")
                .replacingOccurrences(of: "<think>", with: "")
                .replacingOccurrences(of: "</think>", with: "")
            kept.insert((line.own ? "user" : "assistant",clean),at:0)
            remaining -= clean.count + 24
        }
        while kept.first?.0 == "assistant" { kept.removeFirst() }
        var prompt = "<|im_start|>system\nТы помощник Класс+. Учитывай предыдущие сообщения и последнюю просьбу. Отвечай на языке пользователя. Если вопрос связан с предыдущим, продолжай тему. Объясняй понятно и по существу, по шагам когда нужно. Не выдумывай факты; если не хватает важной информации, задай один уточняющий вопрос.<|im_end|>\n"
        for (role,clean) in kept {
            prompt.append("<|im_start|>"+role+"\n"+clean+"<|im_end|>\n")
        }
        prompt.append("<|im_start|>assistant\n")
        if choice == .strong { prompt.append("<think>\n\n</think>\n\n") }
        return prompt
    }
    static func reply(_ prompt: String, threads: Int32) async throws -> String {
        let path = file.path
        return try await Task.detached(priority: .userInitiated) {
            var success: Int32 = 0
            let ptr = path.withCString { p in prompt.withCString { q in cp_generate(p, q, threads, &success) } }
            guard let ptr else { throw APIError(text: "Ошибка выделения памяти.", status: 0) }
            defer { cp_free(ptr) }
            let response = String(validatingUTF8: ptr) ?? ""
            if success == 0 { throw APIError(text: response, status: 0) }
            guard !response.isEmpty else { throw APIError(text: "Ответ пуст.", status: 0) }
            return response
        }.value
    }
}

struct AIView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var lines = Model.history()
    @State private var choice = Model.preferred
    @State private var installedChoice = Model.installedChoice
    var installed: Bool { installedChoice == choice }
    @State private var consent = false
    @State private var warning = false
    @State private var downloading = false
    @State private var task: Task<Void, Never>?
    @State private var draft = ""
    @State private var status = ""
    @State private var error = ""
    var busy: Bool { task != nil }
    var weakDevice: Bool {
        let suggested = choice == .strong ? 2000 : 700
        return Model.ram < choice.recommendedRAM || Model.availableRAM < suggested
    }
    var caution: String {
        var message = "ОЗУ: \(Model.ram) МБ; доступно приложению около \(Model.availableRAM) МБ. "
        if weakDevice { message += "Телефон может не справиться. " }
        if downloading { message += "Скачать \(choice.title)? Старая модель будет заменена после проверки. " }
        message += "Возможны медленные ответы, нагрев и расход батареи. Остановите ИИ при сильном нагреве."
        return message
    }
    func begin(download: Bool) {
        guard !busy else { return }
        guard Model.ram >= choice.minimumRAM else { error = "Для этой модели недостаточно памяти. Выберите облегчённую в меню."; return }
        if !download && Model.availableRAM < (choice == .strong ? 900 : 300) { error = "Недостаточно доступной памяти. Закройте другие приложения или выберите лёгкую модель."; return }
        guard ProcessInfo.processInfo.thermalState != .serious && ProcessInfo.processInfo.thermalState != .critical else { error = "Телефон нагрет. Подождите."; return }
        if download && Model.freeDisk < choice.size + 250_000_000 { error = "Недостаточно свободного места для загрузки."; return }
        downloading = download
        if !consent || download || weakDevice { warning = true } else { start() }
    }
    func start() {
        guard !busy else { return }
        consent = true; error = ""
        if downloading {
            status = "Скачивание и проверка модели…"
            task = Task {
                defer { status = ""; task = nil }
                do { try await Model.download(choice); installedChoice = choice }
                catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
        } else {
            let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            guard text.count <= 800 else { error = "Сократите запрос до 800 символов."; return }
            lines.append(AILine(own: true, text: text)); draft = ""
            try? Model.save(lines)
            let prompt = Model.prompt(lines, choice: choice); let threads: Int32 = Model.ram < choice.recommendedRAM || ProcessInfo.processInfo.isLowPowerModeEnabled ? 2 : 3
            status = "Думает…"; cp_reset()
            task = Task {
                defer { task = nil; status = "" }
                do {
                    let result = try await Model.reply(prompt, threads: threads)
                    if !Task.isCancelled { lines.append(AILine(own: false, text: result)); try Model.save(lines) }
                } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
        }
    }
    func stop() { guard busy else { return }; task?.cancel(); cp_cancel(); status = "Остановка…" }
    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if lines.isEmpty {
                        Empty(icon: "sparkles", title: "Задайте вопрос", detail: "Нейросеть работает на вашем телефоне.")
                    }
                    ForEach(lines) { line in
                        Bubble(text: line.text, own: line.own)
                            .contextMenu { Button("Копировать") { UIPasteboard.general.string = line.text } }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.vertical, 12)
            }
            .onChange(of: lines.count) { _ in reader.scrollTo("end", anchor: .bottom) }
            .onAppear { reader.scrollTo("end", anchor: .bottom) }
        }
    }

    private var downloadPanel: some View {
        VStack(spacing: 12) {
            Spacer()
            Empty(icon: "sparkles", title: "Локальный ИИ", detail: choice.title + "\nПосле загрузки интернет не нужен.")
            Picker("Модель", selection: $choice) { ForEach(ModelChoice.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu).disabled(busy)
            Button("Скачать модель") { begin(download: true) }
                .buttonStyle(GlassPrimaryStyle())
                .disabled(busy).padding(.horizontal,20)
            Spacer()
        }
    }

    private var progressPanel: some View {
        HStack {
            ProgressView()
            Text(status).font(.caption)
            Spacer()
            Button("Стоп") { stop() }
        }
        .padding(12)
    }

    var body: some View {
        VStack(spacing: 0) {
            if installed { conversation } else { downloadPanel }
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange).padding(10) }
            if busy { progressPanel }
            if installed { Composer(text: $draft, busy: busy) { begin(download: false) } }
        }.background(GlassBackdrop()).preference(key:GlassBusyKey.self,value:busy).navigationTitle("ИИ-помощник").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Picker("Модель", selection: $choice) { ForEach(ModelChoice.allCases) { Text($0.title).tag($0) } }
                Button("Очистить историю", role: .destructive) { lines = []; try? Model.save(lines) }
                if installedChoice != nil { Button("Удалить модель", role: .destructive) {
                    do { try FileManager.default.removeItem(at: Model.file); installedChoice = nil; consent = false }
                    catch { self.error = error.localizedDescription }
                } }
            } label: { Image(systemName: "ellipsis.circle") }.disabled(busy)
        } }
        .alert("Запустить нейросеть?", isPresented: $warning) { Button("Отмена", role: .cancel) {}; Button("Продолжить") { start() } } message: { Text(caution) }
        .onChange(of: choice) { selected in UserDefaults.standard.set(selected.rawValue,forKey:"ai.modelChoice"); consent = false; error = "" }
        .navigationBarBackButtonHidden(busy)
        .onChange(of: scenePhase) { phase in if phase != .active { stop() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in stop() }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            if ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical { stop() }
        }
        .onDisappear { stop() }
    }
}
