import SwiftUI

private struct PuzzleButton: View {
    let label:String
    var color:Color=cpPanel
    var enabled=true
    var action:()->Void
    var body:some View {
        Button(action:action){
            Text(label).font(.system(size:20,weight:.semibold,design:.rounded))
                .foregroundStyle(.white).frame(maxWidth:.infinity).aspectRatio(1,contentMode:.fit)
                .background(color).clipShape(RoundedRectangle(cornerRadius:10))
        }.buttonStyle(.plain).disabled(!enabled)
    }
}
struct MinesView:View {
    @ObservedObject var progress:LocalProgress
    @State private var game=MineBoard()
    @State private var marking=false
    var body:some View {
        ScrollView{
            VStack(spacing:16){
                Text(game.won ? "Поле очищено! +25 XP":game.lost ? "Мина! Попробуйте снова.":"Мины: 6 · Флажки: \(game.flags.count)/6").font(.headline)
                Button(marking ? "Режим: флажок ⚑":"Режим: открыть клетку"){marking.toggle()}.buttonStyle(.borderedProminent)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:6),spacing:5){
                    ForEach(0..<36){i in
                        PuzzleButton(label:label(i),color:color(i),enabled:!game.won && !game.lost && !game.opened.contains(i)){
                            if marking{game.flag(i)}else{game.open(i)}
                            if game.won{progress.reward(xp:25,coins:10,wins:1)}
                        }.accessibilityLabel("Клетка \(i+1) \(label(i))")
                    }
                }
                Button("Новая игра"){game=MineBoard();marking=false}.buttonStyle(.bordered)
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Сапёр").navigationBarTitleDisplayMode(.inline)
    }
    private func label(_ i:Int)->String {
        if game.lost&&game.mines.contains(i){return "✹"}
        if game.flags.contains(i){return "⚑"}
        if game.opened.contains(i){let n=game.count(i);return n==0 ? "·":String(n)}
        return ""
    }
    private func color(_ i:Int)->Color {game.lost&&game.mines.contains(i) ? .red.opacity(0.65):game.opened.contains(i) ? cpAccent.opacity(0.25):cpPanel}
}
struct FifteenView:View {
    @ObservedObject var progress:LocalProgress
    @State private var game=FifteenBoard()
    var body:some View {
        ScrollView{
            VStack(spacing:16){
                Text(game.won ? "Головоломка решена! +25 XP":"Ходы: \(game.moves)").font(.headline)
                Text("Соберите числа от 1 до 15 по порядку.").foregroundStyle(.secondary)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:4),spacing:7){
                    ForEach(0..<16){i in
                        PuzzleButton(label:game.board[i]==0 ? "":String(game.board[i]),color:game.board[i]==0 ? cpBackground:game.board[i]==i+1 ? cpAccent.opacity(0.28):cpPanel,enabled:!game.won && game.canMove(i)){
                            game.move(i)
                            if game.won{progress.reward(xp:25,coins:10,wins:1)}
                        }
                    }
                }
                Button("Перемешать"){game=FifteenBoard()}.buttonStyle(.bordered)
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Пятнашки").navigationBarTitleDisplayMode(.inline)
    }
}
struct FourView:View {
    @ObservedObject var progress:LocalProgress
    @State private var game=FourBoard()
    @State private var computer=true
    private var status:String {
        if game.winner==1{return computer ? "Вы победили! +20 XP":"Победили бирюзовые"}
        if game.winner==2{return computer ? "Компьютер победил":"Победили оранжевые"}
        if game.draw{return "Ничья"}
        return computer ? "Ваш ход · соберите четыре в ряд":game.turn==1 ? "Ход бирюзовых":"Ход оранжевых"
    }
    var body:some View {
        ScrollView{
            VStack(spacing:12){
                Text(status).font(.headline).multilineTextAlignment(.center)
                HStack(spacing:4){ForEach(0..<7){c in
                    PuzzleButton(label:"↓",enabled:game.winner==0 && !game.draw && game.openColumn(c)){play(c)}
                        .accessibilityLabel("Столбец \(c+1)")
                }}
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:7),spacing:4){
                    ForEach(0..<42){i in
                        Circle().fill(game.board[i]==1 ? cpAccent:game.board[i]==2 ? Color.orange:Color.white.opacity(0.12))
                            .padding(4).aspectRatio(1,contentMode:.fit).background(cpPanel).clipShape(RoundedRectangle(cornerRadius:8))
                    }
                }
                Button("Новая игра"){game=FourBoard()}.buttonStyle(.borderedProminent)
                Button(computer ? "Играть вдвоём":"Играть с компьютером"){computer.toggle();game=FourBoard()}.buttonStyle(.bordered)
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Четыре в ряд").navigationBarTitleDisplayMode(.inline)
    }
    private func play(_ c:Int){
        game.play(c)
        if computer && game.winner==0 && !game.draw,let bot=game.botColumn(){game.play(bot)}
        if computer && game.winner==1{progress.reward(xp:20,coins:8,wins:1)}
        else if computer && game.draw{progress.reward(xp:3)}
    }
}
struct GuessView:View {
    @ObservedObject var progress:LocalProgress
    @State private var game=GuessBoard()
    @State private var input=""
    @State private var error=""
    var body:some View {
        ScrollView {
            VStack(spacing:16){
                Text(game.won ? "Верно! Число \(game.answer). +15 XP":game.over ? "Попытки закончились. Число: \(game.answer)":"Число от 1 до 100").font(.title3.bold())
                if !game.over {Text("Осталось попыток: \(7-game.attempts.count)").foregroundStyle(.secondary)}
                ForEach(game.attempts,id:\.self) {n in
                    HStack {Text(String(n)).bold();Spacer();Text(game.hint(n)).foregroundStyle(cpAccent)}
                        .padding(12).background(cpPanel).clipShape(RoundedRectangle(cornerRadius:12))
                }
                if !game.over {
                    TextField("Ваше число",text:$input).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    if !error.isEmpty {Text(error).foregroundStyle(.orange)}
                    Button("Проверить"){submit()}.buttonStyle(.borderedProminent)
                }
                Button("Новая игра"){game=GuessBoard();input="";error=""}.buttonStyle(.bordered)
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Угадай число").navigationBarTitleDisplayMode(.inline)
    }
    private func submit(){
        guard let n=Int(input),game.guess(n) else{error="Введите новое число от 1 до 100";return}
        error="";input=""
        if game.won{progress.reward(xp:15,coins:5,wins:1)}
    }
}
