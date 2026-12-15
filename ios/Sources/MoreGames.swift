import SwiftUI

enum TileRules {
    static func slide(_ board:[Int], direction:Int)->([Int],Int) {
        var result=board, score=0
        for line in 0..<4 {
            let indexes=(0..<4).map { k -> Int in
                switch direction {case 0:return line*4+k;case 1:return line*4+3-k;case 2:return k*4+line;default:return (3-k)*4+line}
            }
            let values=indexes.map{board[$0]}.filter{$0 != 0}
            var merged:[Int]=[], i=0
            while i<values.count {
                if i+1<values.count && values[i]==values[i+1] {let n=values[i]*2;merged.append(n);score+=n;i+=2}
                else {merged.append(values[i]);i+=1}
            }
            for (j,index) in indexes.enumerated(){result[index]=j<merged.count ? merged[j]:0}
        }
        return (result,score)
    }
    static func spawn(_ board:inout [Int]) {
        if let i=board.indices.filter({board[$0]==0}).randomElement(){board[i]=Int.random(in:0..<10)==0 ? 4:2}
    }
    static func start()->[Int]{var b=Array(repeating:0,count:16);spawn(&b);spawn(&b);return b}
}
struct TilesView:View {
    @ObservedObject var progress:LocalProgress
    @State private var board=TileRules.start()
    @State private var score=0
    @State private var won=false
    @State private var over=false
    var body:some View {
        ScrollView {
            VStack(spacing:16) {
                Text("Счёт: \(score)").font(.title2.bold())
                Text(over ? "Ходов больше нет" : won ? "Цель достигнута! Можно продолжать." : "Соединяйте одинаковые числа до 2048.").foregroundStyle(.secondary)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:4),spacing:6) {
                    ForEach(0..<16){i in
                        Text(board[i]==0 ? "" : String(board[i])).font(.system(size:22,weight:.bold,design:.rounded))
                            .minimumScaleFactor(0.5).frame(maxWidth:.infinity).aspectRatio(1,contentMode:.fit)
                            .background(board[i]==0 ? cpPanel : cpAccent.opacity(min(1,0.22+Double(board[i].trailingZeroBitCount)*0.07)))
                            .clipShape(RoundedRectangle(cornerRadius:12))
                    }
                }.gesture(DragGesture(minimumDistance:16).onEnded{v in let x=v.translation.width,y=v.translation.height;move(abs(x)>abs(y) ? (x<0 ? 0:1):(y<0 ? 2:3))})
                HStack { arrow("arrow.up",2) }
                HStack {arrow("arrow.left",0);arrow("arrow.down",3);arrow("arrow.right",1)}
                Button("Новая игра"){board=TileRules.start();score=0;over=false;won=false}.buttonStyle(.bordered)
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Числовые плитки").navigationBarTitleDisplayMode(.inline)
    }
    func arrow(_ icon:String,_ d:Int)->some View {
        Button{move(d)}label:{Image(systemName:icon).font(.title2).frame(width:48,height:44)}.buttonStyle(.borderedProminent).disabled(over)
    }
    func move(_ d:Int){
        guard !over else{return}
        let (next,points)=TileRules.slide(board,direction:d)
        guard next != board else{return}
        board=next;score+=points;TileRules.spawn(&board)
        if !won && board.contains(where:{$0>=2048}) {won=true;progress.reward(xp:40,coins:20,wins:1)}
        over=(0..<4).allSatisfy{TileRules.slide(board,direction:$0).0==board}
        if over && !won {progress.reward(xp:min(15,score/100),coins:min(5,score/200))}
    }
}
struct MemoryView:View {
    @ObservedObject var progress:LocalProgress
    static let icons=["🍓","🌙","🎈","🐱","🌻","🍀"]
    @State private var cards=(MemoryView.icons+MemoryView.icons).shuffled()
    @State private var matched:Set<Int>=[]
    @State private var first:Int?
    @State private var second:Int?
    @State private var moves=0
    @State private var generation=UUID()
    var body:some View {
        VStack(spacing:16){
            Text(matched.count==12 ? "Все пары найдены! +20 XP" : "Пары: \(matched.count/2)/6 · Ходы: \(moves)").font(.headline)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10){
                ForEach(0..<12){i in
                    Button{flip(i)}label:{
                        Text(matched.contains(i)||first==i||second==i ? cards[i]:"?")
                            .font(.largeTitle).frame(maxWidth:.infinity).aspectRatio(1.15,contentMode:.fit)
                            .background(matched.contains(i) ? Color.green.opacity(0.22):cpPanel).clipShape(RoundedRectangle(cornerRadius:14))
                    }.buttonStyle(.plain).disabled(matched.contains(i)||first==i||second != nil)
                }
            }
            Button("Новая игра"){generation=UUID();cards=(Self.icons+Self.icons).shuffled();matched=[];first=nil;second=nil;moves=0}.buttonStyle(.bordered)
            Spacer()
        }.padding(16).background(GlassBackdrop()).navigationTitle("Найди пары").navigationBarTitleDisplayMode(.inline)
    }
    func flip(_ i:Int) {
        guard !matched.contains(i),first != i,second==nil else{return}
        guard let a=first else{first=i;return}
        moves+=1
        if cards[a]==cards[i]{matched.insert(a);matched.insert(i);first=nil;if matched.count==12{progress.reward(xp:20,coins:8,wins:1)}}
        else {second=i;let g=generation;DispatchQueue.main.asyncAfter(deadline:.now()+0.75){if g==generation{first=nil;second=nil}}}
    }
}
struct RPSView:View {
    @ObservedObject var progress:LocalProgress
    let names=["Камень","Ножницы","Бумага"]
    let icons=["✊","✌️","✋"]
    @State private var own=0
    @State private var bot=0
    @State private var rounds=0
    @State private var last="Выберите жест"
    var finished:Bool { rounds>=5 }
    var body:some View {
        VStack(spacing:22){
            Text("\(own) : \(bot)").font(.system(size:46,weight:.bold,design:.rounded))
            Text("Вы · Компьютер").foregroundStyle(.secondary)
            Text(finished ? (own>bot ? "Победа!":own==bot ? "Ничья":"Компьютер победил") : "Раунд \(rounds+1) из 5").font(.title3.bold())
            Text(last).multilineTextAlignment(.center)
            HStack {ForEach(0..<3){i in Button{play(i)}label:{VStack(spacing:8){Text(icons[i]).font(.largeTitle);Text(names[i]).font(.caption)}.frame(maxWidth:.infinity,minHeight:90).background(cpPanel).clipShape(RoundedRectangle(cornerRadius:14))}.buttonStyle(.plain).disabled(finished)}}
            Button("Новая игра"){own=0;bot=0;rounds=0;last="Выберите жест"}.buttonStyle(.bordered)
            Spacer()
        }.padding(16).background(GlassBackdrop()).navigationTitle("Камень, ножницы, бумага").navigationBarTitleDisplayMode(.inline)
    }
    func play(_ i:Int){
        guard !finished else{return}
        let j=Int.random(in:0..<3)
        let result=i==j ? "Ничья":(i+1)%3==j ? "Вы выиграли":"Компьютер выиграл"
        if result=="Вы выиграли"{own+=1}else if i != j{bot+=1}
        last=icons[i]+"   против   "+icons[j]+"\n"+result;rounds+=1
        if finished{if own>bot{progress.reward(xp:12,coins:5,wins:1)}else if own==bot{progress.reward(xp:3)}}
    }
}
