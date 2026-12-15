package app.classplus.nativeapp

import org.junit.Assert.*
import org.junit.Test
import kotlin.random.Random

class PuzzleRulesTest {
    @Test fun minesFirstMoveSafeAndWin() {
        for(seed in 0..30) {
            val board=MineRules(Random(seed))
            board.flag(1);board.open(1);assertTrue(board.opened.isEmpty());board.flag(1)
            board.open(0)
            assertFalse(board.lost);assertEquals(6,board.mines.size)
            assertFalse(board.mines.contains(0));assertTrue(board.near(0).none{it in board.mines})
            (0..35).filter{it !in board.mines}.forEach{board.open(it)}
            assertTrue(board.won)
        }
    }
    @Test fun minesFlagLimitAndLoss() {
        val board=MineRules(Random(5))
        (1..7).forEach{board.flag(it)}
        assertEquals(6,board.flags.size)
        board.flags.toList().forEach{board.flag(it)}
        board.open(0);board.open(board.mines.first())
        assertTrue(board.lost);assertFalse(board.won)
    }
    @Test fun fifteenUsesOnlyLegalMovesAndSolvableShuffle() {
        for(seed in 0..30){
            val board=FifteenRules(Random(seed))
            assertFalse(board.won);assertEquals((0..15).toList(),board.board.sorted())
            val before=board.board.toList()
            val illegal=board.board.indices.first{!board.canMove(it)}
            board.move(illegal);assertEquals(before,board.board);assertEquals(0,board.moves)
            val legal=board.board.indices.first{board.canMove(it)}
            board.move(legal);assertEquals(legal,board.board.indexOf(0));assertEquals(1,board.moves)
            val nonzero=before.filter{it!=0}
            val inv=nonzero.indices.sumOf{i->(i+1 until nonzero.size).count{nonzero[it]<nonzero[i]}}
            assertEquals(1,(inv+4-before.indexOf(0)/4)%2)
        }
    }
    @Test fun fourDetectsWinAndBlocks() {
        val board=FourRules(Random(1))
        listOf(0,6,1,6,2).forEach{board.play(it)}
        val before=board.board.toList()
        assertEquals(3,board.botColumn() ?: -1);assertEquals(before,board.board)
        board.play(6);board.play(3);assertEquals(1,board.winner)
        val finished=board.board.toList();board.play(4);assertEquals(finished,board.board)
        val vertical=FourRules()
        listOf(0,1,0,1,0,1,0).forEach{vertical.play(it)}
        assertEquals(1,vertical.winner)
    }
    @Test fun guessRejectsInvalidAndStops() {
        val board=GuessRules(42)
        assertFalse(board.guess(0));assertFalse(board.guess(101))
        assertTrue(board.guess(20));assertFalse(board.guess(20));assertEquals("Больше",board.hint(20))
        assertTrue(board.guess(42));assertTrue(board.won);assertFalse(board.guess(43))
        val failed=GuessRules(42);(1..7).forEach{failed.guess(it)}
        assertTrue(failed.over);assertFalse(failed.won)
    }
}
