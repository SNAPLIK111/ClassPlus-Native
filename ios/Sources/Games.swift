import SwiftUI

enum TicTacToe {
    static let lines = [[0,1,2],[3,4,5],[6,7,8],[0,3,6],[1,4,7],[2,5,8],[0,4,8],[2,4,6]]
    static func winner(_ board: [String]) -> String {
        guard board.count == 9 else { return "" }
        for l in lines where board[l[0]] != "" && board[l[0]] == board[l[1]] && board[l[1]] == board[l[2]] { return board[l[0]] }
        return board.contains("") ? "" : "draw"
    }
    static func computer(_ board: [String]) -> Int? {
        let free = board.indices.filter { board[$0].isEmpty }
        for mark in ["O","X"] {
            for i in free { var candidate = board; candidate[i] = mark; if winner(candidate) == mark { return i } }
        }
        return free.randomElement()
    }
}
struct GamesView: View {
    @ObservedObject var progress: LocalProgress
    @ObservedObject var session: Session
    var body: some View {
        List {
            Section {
                NavigationLink { SchoolView(progress:progress) } label: { Label("Школа · расписание и ДЗ",systemImage:"calendar") }
            }
            Section("Крестики-нолики") {
                NavigationLink { BoardView(progress: progress, versusComputer: true) } label: { Label("Против компьютера", systemImage: "cpu") }
                NavigationLink { BoardView(progress: progress, versusComputer: false) } label: { Label("На одном телефоне", systemImage: "person.2") }
                NavigationLink { OnlineGamesView(session: session) } label: { Label("Онлайн с друзьями", systemImage: "globe") }
            }
            Section("Офлайн-игры") {
                NavigationLink { TilesView(progress:progress) } label: { Label("Числовые плитки",systemImage:"square.grid.3x3") }
                NavigationLink { MemoryView(progress:progress) } label: { Label("Найди пары",systemImage:"square.on.square") }
                NavigationLink { RPSView(progress:progress) } label: { Label("Камень, ножницы, бумага",systemImage:"hand.raised") }
            }
            Section("Головоломки") {
                NavigationLink { MinesView(progress:progress) } label: { Label("Сапёр",systemImage:"flag") }
                NavigationLink { FifteenView(progress:progress) } label: { Label("Пятнашки",systemImage:"square.grid.4x3.fill") }
                NavigationLink { FourView(progress:progress) } label: { Label("Четыре в ряд",systemImage:"circle.grid.3x3.fill") }
                NavigationLink { GuessView(progress:progress) } label: { Label("Угадай число",systemImage:"number") }
            }
            Section("Викторины") {
                NavigationLink { QuizView(progress: progress) } label: { Label("Математика · 5 вопросов", systemImage: "function") }
            }
        }.navigationTitle("Игры").scrollContentBackground(.hidden).background(cpBackground)
    }
}
struct BoardCells: View {
    let board: [String]
    let enabled: Bool
    let play: (Int) -> Void
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(),spacing: 8),count: 3), spacing: 8) {
            ForEach(0..<9) { i in
                Button { play(i) } label: {
                    Text(board[i].isEmpty ? " " : board[i]).font(.system(size: 48, weight: .semibold, design: .rounded))
                        .foregroundStyle(board[i] == "X" ? cpAccent : Color.orange)
                        .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                        .background(cpPanel).clipShape(RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain).disabled(!enabled || !board[i].isEmpty)
                    .accessibilityLabel("Клетка \(i+1): "+(board[i].isEmpty ? "пусто" : board[i]))
            }
        }
    }
}
struct BoardView: View {
    @ObservedObject var progress: LocalProgress
    let versusComputer: Bool
    @State private var board = Array(repeating: "", count: 9)
    @State private var turn = "X"
    @State private var result = ""
    var status: String {
        if result == "draw" { return "Ничья" }
        if !result.isEmpty { return result == "X" && versusComputer ? "Победа! +15 XP" : "Победил "+result }
        return "Ход "+turn
    }
    var body: some View {
        VStack(spacing: 20) {
            Text(status).font(.title2.bold())
            BoardCells(board: board, enabled: result.isEmpty, play: move)
            Button("Новая игра") { board = Array(repeating: "",count: 9); turn = "X"; result = "" }.buttonStyle(.borderedProminent)
            Spacer()
        }.padding(16).background(cpBackground).navigationTitle("Крестики-нолики").navigationBarTitleDisplayMode(.inline)
    }
    private func move(_ i: Int) {
        guard result.isEmpty, board[i].isEmpty else { return }
        board[i] = turn
        if finish() { return }
        turn = turn == "X" ? "O" : "X"
        if versusComputer && turn == "O", let idx = TicTacToe.computer(board) {
            board[idx] = "O"; if !finish() { turn = "X" }
        }
    }
    private func finish() -> Bool {
        let w = TicTacToe.winner(board)
        guard !w.isEmpty else { return false }
        result = w
        if versusComputer {
            if w == "X" { progress.reward(xp: 15, coins: 5, wins: 1) }
            if w == "draw" { progress.reward(xp: 3) }
        }
        return true
    }
}
struct QuizView: View {
    @ObservedObject var progress: LocalProgress
    @State private var a = Int.random(in: 2...12)
    @State private var b = Int.random(in: 2...12)
    @State private var count = 0
    @State private var correct = 0
    @State private var options: [Int] = []
    var body: some View {
        VStack(spacing: 18) {
            if count == 5 {
                Empty(icon: "trophy", title: "\(correct) из 5", detail: "+\(correct*3) XP · +\(correct) монет")
                Button("Играть снова") { count = 0; correct = 0; next() }.buttonStyle(.borderedProminent)
            } else {
                Text("Вопрос \(count+1) из 5").foregroundStyle(.secondary)
                ProgressView(value: Double(count), total: 5)
                Text("\(a) × \(b) = ?").font(.largeTitle.bold()).padding()
                ForEach(options,id: \.self) { value in
                    Button { answer(value) } label: {
                        Text("\(value)").font(.title2.bold()).frame(maxWidth: .infinity,minHeight: 48).background(cpPanel).clipShape(RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                }
            }
            Spacer()
        }.padding(18).background(cpBackground).navigationTitle("Математика").onAppear { if options.isEmpty { next() } }
    }
    private func next() {
        a = Int.random(in: 2...12); b = Int.random(in: 2...12)
        let answer = a*b
        var choices: Set<Int> = [answer]
        while choices.count < 4 { choices.insert(max(1,answer+Int.random(in: -12...12))) }
        options = choices.shuffled()
    }
    private func answer(_ n: Int) {
        if n == a*b { correct += 1 }
        count += 1
        if count == 5 { progress.reward(xp: correct*3,coins: correct,wins: correct == 5 ? 1 : 0) }
        else { next() }
    }
}
