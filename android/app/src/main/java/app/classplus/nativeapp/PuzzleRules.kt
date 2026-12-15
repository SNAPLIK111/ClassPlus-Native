package app.classplus.nativeapp

import kotlin.random.Random

internal class MineRules(private val random: Random = Random.Default) {
    val size = 6
    val mineCount = 6
    val mines = mutableSetOf<Int>()
    val opened = mutableSetOf<Int>()
    val flags = mutableSetOf<Int>()
    var lost = false
        private set
    val won get() = !lost && opened.size == size * size - mineCount
    fun near(i: Int): List<Int> = (0 until size * size).filter {
        it != i && kotlin.math.abs(it / size - i / size) <= 1 && kotlin.math.abs(it % size - i % size) <= 1
    }
    fun count(i: Int) = near(i).count { it in mines }
    fun flag(i: Int) {
        if (lost || won || i in opened || i !in 0 until size * size) return
        if (!flags.remove(i) && flags.size < mineCount) flags.add(i)
    }
    fun open(i: Int) {
        if (lost || won || i in flags || i in opened || i !in 0 until size * size) return
        if (mines.isEmpty()) mines.addAll((0 until size * size).filter { it != i && it !in near(i) }.shuffled(random).take(mineCount))
        if (i in mines) { lost = true; return }
        val queue = ArrayDeque<Int>()
        queue.add(i)
        while (queue.isNotEmpty()) {
            val cell = queue.removeFirst()
            if (cell in flags || cell in mines || !opened.add(cell)) continue
            if (count(cell) == 0) near(cell).forEach { if (it !in opened) queue.add(it) }
        }
    }
}

internal class FifteenRules(private val random: Random = Random.Default) {
    val goal = (1..15).toList() + 0
    val board = goal.toMutableList()
    var moves = 0
        private set
    val won get() = board == goal
    init {
        var previous = -1
        repeat(100) {
            val empty = board.indexOf(0)
            val choices = board.indices.filter { adjacent(it, empty) && it != previous }
            val chosen = choices.random(random)
            previous = empty
            swap(chosen)
        }
        if (won) swap(14)
    }
    private fun adjacent(a: Int, b: Int) = kotlin.math.abs(a / 4 - b / 4) + kotlin.math.abs(a % 4 - b % 4) == 1
    private fun swap(i: Int) {
        val empty = board.indexOf(0); board[empty] = board[i]; board[i] = 0
    }
    fun canMove(i: Int) = i in board.indices && adjacent(i, board.indexOf(0))
    fun move(i: Int) {
        if (won || !canMove(i)) return
        swap(i); moves++
    }
}

internal class FourRules(private val random: Random = Random.Default) {
    val board = MutableList(42) { 0 }
    var turn = 1
        private set
    var winner = 0
        private set
    val draw get() = winner == 0 && board.none { it == 0 }
    fun openColumn(col: Int) = col in 0..6 && board[col] == 0
    private fun target(col: Int) = (5 downTo 0).map { it * 7 + col }.firstOrNull { board[it] == 0 }
    private fun hasFour(mark: Int): Boolean {
        for (r in 0..5) for (c in 0..6) {
            for ((dr, dc) in listOf(0 to 1, 1 to 0, 1 to 1, 1 to -1)) {
                if ((0..3).all { k ->
                    val y = r + k * dr; val x = c + k * dc
                    y in 0..5 && x in 0..6 && board[y * 7 + x] == mark
                }) return true
            }
        }
        return false
    }
    fun play(col: Int) {
        if (winner != 0 || draw || !openColumn(col)) return
        val i = target(col) ?: return
        board[i] = turn
        if (hasFour(turn)) winner = turn else turn = 3 - turn
    }
    fun botColumn(): Int? {
        val free = (0..6).filter { openColumn(it) }
        for (mark in listOf(2, 1)) for (col in free) {
            val i = target(col) ?: continue
            board[i] = mark; val wins = hasFour(mark); board[i] = 0
            if (wins) return col
        }
        if (3 in free) return 3
        return free.randomOrNull(random)
    }
}

internal class GuessRules(val answer: Int = Random.nextInt(1, 101)) {
    val attempts = mutableListOf<Int>()
    val won get() = attempts.lastOrNull() == answer
    val over get() = won || attempts.size >= 7
    fun guess(number: Int): Boolean {
        if (over || number !in 1..100 || number in attempts) return false
        attempts.add(number); return true
    }
    fun hint(number: Int) = when { number == answer -> "Угадано"; number < answer -> "Больше"; else -> "Меньше" }
}
