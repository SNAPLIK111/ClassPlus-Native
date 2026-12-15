import Foundation

struct MineBoard {
    let size = 6, mineCount = 6
    private(set) var mines: Set<Int> = [], opened: Set<Int> = [], flags: Set<Int> = []
    private(set) var lost = false
    var won: Bool { !lost && opened.count == size * size - mineCount }
    func near(_ i:Int) -> [Int] {
        (0..<size*size).filter { $0 != i && abs($0/size-i/size)<=1 && abs($0%size-i%size)<=1 }
    }
    func count(_ i:Int)->Int { near(i).filter{mines.contains($0)}.count }
    mutating func flag(_ i:Int) {
        guard !lost, !won, (0..<size*size).contains(i), !opened.contains(i) else {return}
        if flags.contains(i) { flags.remove(i) } else if flags.count < mineCount { flags.insert(i) }
    }
    mutating func open(_ i:Int) {
        guard !lost,!won,(0..<size*size).contains(i),!flags.contains(i),!opened.contains(i) else{return}
        if mines.isEmpty {
            let excluded=Set(near(i)+[i])
            mines=Set((0..<size*size).filter{!excluded.contains($0)}.shuffled().prefix(mineCount))
        }
        if mines.contains(i) {lost=true;return}
        var queue=[i]
        while let cell=queue.popLast() {
            if flags.contains(cell)||mines.contains(cell)||opened.contains(cell){continue}
            opened.insert(cell)
            if count(cell)==0 {queue.append(contentsOf:near(cell).filter{!opened.contains($0)})}
        }
    }
}

struct FifteenBoard {
    static let goal=Array(1...15)+[0]
    private(set) var board=FifteenBoard.goal
    private(set) var moves=0
    var won:Bool {board==Self.goal}
    init(){
        var previous = -1
        for _ in 0..<100 {
            let empty=board.firstIndex(of:0)!
            let options=board.indices.filter { Self.adjacent($0,empty) && $0 != previous }
            let chosen=options.randomElement()!
            previous=empty
            board.swapAt(empty,chosen)
        }
        if won {board.swapAt(14,15)}
    }
    private static func adjacent(_ a:Int,_ b:Int)->Bool {abs(a/4-b/4)+abs(a%4-b%4)==1}
    func canMove(_ i:Int)->Bool {board.indices.contains(i)&&Self.adjacent(i,board.firstIndex(of:0)!)}
    mutating func move(_ i:Int) {guard !won,canMove(i) else{return};let empty=board.firstIndex(of:0)!;board.swapAt(i,empty);moves+=1}
}

struct FourBoard {
    private(set) var board=Array(repeating:0,count:42)
    private(set) var turn=1,winner=0
    var draw:Bool {winner==0 && !board.contains(0)}
    func openColumn(_ c:Int)->Bool {(0...6).contains(c)&&board[c]==0}
    private func target(_ c:Int)->Int? {(0...5).reversed().map{$0*7+c}.first{board[$0]==0}}
    private func hasFour(_ mark:Int)->Bool {
        for r in 0...5 {for c in 0...6 {
            for (dr,dc) in [(0,1),(1,0),(1,1),(1,-1)] {
                let all=(0...3).allSatisfy{k in
                    let y=r+k*dr,x=c+k*dc
                    return (0...5).contains(y)&&(0...6).contains(x)&&board[y*7+x]==mark
                }
                if all{return true}
            }
        }}
        return false
    }
    mutating func play(_ c:Int){
        guard winner==0,!draw,openColumn(c),let i=target(c) else{return}
        board[i]=turn
        if hasFour(turn){winner=turn}else{turn=3-turn}
    }
    mutating func botColumn()->Int? {
        let free=(0...6).filter{openColumn($0)}
        for mark in [2,1] {for c in free {
            guard let i=target(c) else{continue}
            board[i]=mark;let wins=hasFour(mark);board[i]=0
            if wins{return c}
        }}
        return free.contains(3) ? 3:free.randomElement()
    }
}
struct GuessBoard {
    let answer:Int
    private(set) var attempts:[Int]=[]
    init(answer:Int=Int.random(in:1...100)){self.answer=answer}
    var won:Bool {attempts.last==answer}
    var over:Bool {won||attempts.count>=7}
    mutating func guess(_ n:Int)->Bool {
        guard !over,(1...100).contains(n),!attempts.contains(n) else{return false}
        attempts.append(n);return true
    }
    func hint(_ n:Int)->String {n==answer ? "Угадано":n<answer ? "Больше":"Меньше"}
}
