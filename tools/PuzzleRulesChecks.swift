import Foundation

@main struct PuzzleRulesChecks {
    static func main() {
        for _ in 0..<30 {
            var mine=MineBoard()
            mine.flag(1);mine.open(1);precondition(mine.opened.isEmpty);mine.flag(1)
            mine.open(0)
            precondition(!mine.lost && mine.mines.count==6 && !mine.mines.contains(0))
            precondition(mine.near(0).allSatisfy{!mine.mines.contains($0)})
            let safe=(0..<36).filter{!mine.mines.contains($0)}
            for i in safe{mine.open(i)}
            precondition(mine.won)
            var fifteen=FifteenBoard()
            precondition(!fifteen.won && fifteen.board.sorted()==Array(0...15))
            let before=fifteen.board
            let values=before.filter{$0 != 0}
            var inversions=0
            for i in values.indices { for j in (i+1)..<values.count { if values[j]<values[i]{inversions+=1} } }
            precondition((inversions+4-before.firstIndex(of:0)!/4)%2==1)
            fifteen.move(before.indices.first{!fifteen.canMove($0)}!)
            precondition(fifteen.board==before && fifteen.moves==0)
            let legal=before.indices.first{fifteen.canMove($0)}!
            fifteen.move(legal);precondition(fifteen.board[legal]==0 && fifteen.moves==1)
        }
        var four=FourBoard()
        for c in [0,6,1,6,2]{four.play(c)}
        let before=four.board
        precondition(four.botColumn()==3 && four.board==before)
        four.play(6);four.play(3);precondition(four.winner==1)
        var guess=GuessBoard(answer:42)
        precondition(!guess.guess(0));precondition(guess.guess(20));precondition(!guess.guess(20))
        precondition(guess.hint(20)=="Больше");precondition(guess.guess(42));precondition(guess.won)
        precondition(!guess.guess(43))
        print("PASS: native mini-game rules")
    }
}
