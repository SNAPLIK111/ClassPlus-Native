import Foundation
import CryptoKit
import Combine
import SwiftUI
import UIKit

struct AILine: Codable, Identifiable {
    var id = UUID()
    let own: Bool
    let text: String
}
enum Model {
    static let size: Int64 = 428730208
    static let sha = "7671c0c304e6ce5a7fc577bcb12aba01e2c155cc2efd29b2213c95b18edaf6ed"
    static let url = URL(string: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/12145bd1d629190a4d44254073650877954d02c9/qwen2.5-0.5b-instruct-q4_0.gguf")!
    static var folder: URL {
        let p = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ClassPlusAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        return p
    }
    static var file: URL { folder.appendingPathComponent("qwen.gguf") }
    static var historyFile: URL { folder.appendingPathComponent("history.json") }
    static var installed: Bool { ((try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? NSNumber)?.int64Value == size }
    static var ram: Int { Int(ProcessInfo.processInfo.physicalMemory / 1_048_576) }
    static var freeDisk: Int64 { (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0 }
    static func download() async throws {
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
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        try FileManager.default.moveItem(at: temp, to: file)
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
    static func prompt(_ lines: [AILine]) -> String {
        var kept: [AILine] = []; var remaining = 1000
        for line in lines.reversed() {
            if line.text.count > remaining { break }
            kept.insert(line, at: 0); remaining -= line.text.count
        }
        var prompt = "<|im_start|>system\nТы школьный помощник Класс+. Отвечай на языке пользователя. Если не знаешь ответ, скажи об этом.<|im_end|>\n"
        for line in kept {
            let role = line.own ? "user" : "assistant"
            let clean = line.text.replacingOccurrences(of: "<|im_start|>", with: "")
                .replacingOccurrences(of: "<|im_end|>", with: "")
            prompt.append("<|im_start|>")
            prompt.append(role)
            prompt.append("\n")
            prompt.append(clean)
            prompt.append("<|im_end|>\n")
        }
        prompt.append("<|im_start|>assistant\n")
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
    @State private var installed = Model.installed
    @State private var consent = false
    @State private var warning = false
    @State private var downloading = false
    @State private var task: Task<Void, Never>?
    @State private var draft = ""
    @State private var status = ""
    @State private var error = ""
    var busy: Bool { task != nil }
    var caution: String {
        "ОЗУ: \(Model.ram) МБ. " + (Model.ram < 3800 ? "Телефон может не справиться. " : "") +
        (downloading ? "Скачать 429 МБ? " : "") +
        "Возможны медленные ответы, нагрев и расход батареи. Остановите ИИ при сильном нагреве."
    }
    func begin(download: Bool) {
        guard !busy else { return }
        guard Model.ram >= 1800 else { error = "Недостаточно оперативной памяти."; return }
        guard ProcessInfo.processInfo.thermalState != .serious && ProcessInfo.processInfo.thermalState != .critical else { error = "Телефон нагрет. Подождите."; return }
        if download && Model.freeDisk < Model.size + 250_000_000 { error = "Освободите не менее 700 МБ."; return }
        downloading = download
        if !consent || download { warning = true } else { start() }
    }
    func start() {
        guard !busy else { return }
        consent = true; error = ""
        if downloading {
            status = "Скачивание и проверка модели…"
            task = Task {
                defer { status = ""; task = nil }
                do { try await Model.download(); installed = true }
                catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
        } else {
            let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            guard text.count <= 800 else { error = "Сократите запрос до 800 символов."; return }
            lines.append(AILine(own: true, text: text)); draft = ""
            try? Model.save(lines)
            let prompt = Model.prompt(lines); let threads: Int32 = Model.ram < 3800 ? 2 : 3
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
    func stop() { task?.cancel(); cp_cancel(); if busy { status = "Остановка…" } }
    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if lines.isEmpty {
                        Empty(icon: "sparkles", title: "Задайте вопрос", detail: "Нейросеть работает на вашем iPhone.")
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
            Empty(icon: "sparkles", title: "Локальный ИИ", detail: "Qwen 2.5 · 429 МБ\nПосле загрузки интернет не нужен.")
            Button("Скачать модель") { begin(download: true) }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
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
        }.background(cpBackground).navigationTitle("ИИ-помощник").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button("Очистить историю", role: .destructive) { lines = []; try? Model.save(lines) }
                if installed { Button("Удалить модель", role: .destructive) {
                    do { try FileManager.default.removeItem(at: Model.file); installed = false; consent = false }
                    catch { self.error = error.localizedDescription }
                } }
            } label: { Image(systemName: "ellipsis.circle") }.disabled(busy)
        } }
        .alert("Запустить нейросеть?", isPresented: $warning) { Button("Отмена", role: .cancel) {}; Button("Продолжить") { start() } } message: { Text(caution) }
        .navigationBarBackButtonHidden(busy)
        .onChange(of: scenePhase) { phase in if phase != .active { stop() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in stop() }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            if ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical { stop() }
        }
        .onDisappear { stop() }
    }
}
