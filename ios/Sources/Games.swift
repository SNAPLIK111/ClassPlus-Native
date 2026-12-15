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
    private let columns=[GridItem(.flexible(),spacing:8),GridItem(.flexible(),spacing:8)]
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                Text("Крестики-нолики").font(.subheadline.weight(.semibold)).foregroundStyle(cpMuted)
                LazyVGrid(columns:columns,spacing:8) {
                    card("Против компьютера","Одиночная игра","×"){BoardView(progress:progress,versusComputer:true)}
                    card("Два игрока","На одном телефоне","○"){BoardView(progress:progress,versusComputer:false)}
                    card("Онлайн с друзьями","Пригласить игрока","◎"){OnlineGamesView(session:session)}
                }
                Text("Мини-игры").font(.subheadline.weight(.semibold)).foregroundStyle(cpMuted).padding(.top,8)
                LazyVGrid(columns:columns,spacing:8) {
                    card("Математика","5 вопросов","∑"){QuizView(progress:progress)}
                    card("Числовые плитки","До 2048","▦"){TilesView(progress:progress)}
                    card("Найди пары","12 карточек","◈"){MemoryView(progress:progress)}
                    card("Камень, ножницы, бумага","5 раундов","✊"){RPSView(progress:progress)}
                    card("Сапёр","6 мин","⚑"){MinesView(progress:progress)}
                    card("Пятнашки","Числа от 1 до 15","▦"){FifteenView(progress:progress)}
                    card("Четыре в ряд","С ИИ или вдвоём","●"){FourView(progress:progress)}
                    card("Угадай число","7 попыток","?"){GuessView(progress:progress)}
                }
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Игры")
    }
    private func card<Destination:View>(_ title:String,_ detail:String,_ icon:String,@ViewBuilder destination:()->Destination)->some View {
        NavigationLink { destination() } label:{
            VStack(alignment:.leading,spacing:6){
                Text(icon).font(.system(size:26,weight:.semibold)).foregroundStyle(cpAccent)
                    .frame(width:42,height:42).glassSurface(13,selected:true)
                Text(title).font(.system(size:16,weight:.semibold)).foregroundStyle(.white).lineLimit(2)
                Text(detail).font(.system(size:13)).foregroundStyle(cpMuted).lineLimit(2)
                Spacer(minLength:0)
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading).frame(height:144).glassSurface(22)
        }.buttonStyle(.plain)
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
        }.padding(16).background(GlassBackdrop()).navigationTitle("Крестики-нолики").navigationBarTitleDisplayMode(.inline)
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
        }.padding(18).background(GlassBackdrop()).navigationTitle("Математика").onAppear { if options.isEmpty { next() } }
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
