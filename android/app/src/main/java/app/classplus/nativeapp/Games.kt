package app.classplus.nativeapp

import android.graphics.Color
import android.view.Gravity
import android.widget.LinearLayout
import kotlin.random.Random

object TicTacToe {
    private val lines=listOf(intArrayOf(0,1,2),intArrayOf(3,4,5),intArrayOf(6,7,8),intArrayOf(0,3,6),intArrayOf(1,4,7),intArrayOf(2,5,8),intArrayOf(0,4,8),intArrayOf(2,4,6))
    fun winner(board:List<String>):String {
        for(l in lines){val mark=board[l[0]];if(mark!=""&&mark==board[l[1]]&&mark==board[l[2]])return mark}
        return if(board.contains(""))"" else "draw"
    }
    fun computer(board:MutableList<String>):Int?{
        val free=board.indices.filter{board[it].isEmpty()}
        for(mark in listOf("O","X"))for(i in free){
            board[i]=mark;val win=winner(board)==mark;board[i]="";if(win)return i
        }
        return free.randomOrNull()
    }
}
internal fun MainActivity.showGames(){
    setup("games","Игры",false)
    val (_,list)=scroller(root)
    item(list,"Школа","Расписание и домашние задания","▤"){showSchool()}
    item(list,"Крестики-нолики","Против компьютера","×"){LocalBoard(this,true).show()}
    item(list,"На одном телефоне","Два игрока","○"){LocalBoard(this,false).show()}
    item(list,"Онлайн с друзьями","Пригласить игрока","◎"){showOnlineGames()}
    item(list,"Математика","5 вопросов","∑"){Quiz(this).show()}
    item(list,"Числовые плитки","Соединяйте числа","▦"){TilesGame(this).show()}
    item(list,"Найди пары","12 карточек","◈"){MemoryGame(this).show()}
    item(list,"Камень, ножницы, бумага","5 раундов","✊"){RPSGame(this).show()}
    item(list,"Сапёр","6 мин · логическая игра","⚑"){MinesGame(this).show()}
    item(list,"Пятнашки","Соберите числа от 1 до 15","▦"){FifteenGame(this).show()}
    item(list,"Четыре в ряд","С компьютером или вдвоём","●"){FourGame(this).show()}
    item(list,"Угадай число","7 попыток","?"){GuessGame(this).show()}
    tabs("games")
}
internal fun MainActivity.cells(parent:LinearLayout,board:List<String>,enabled:Boolean,play:(Int)->Unit){
    for(y in 0..2){
        val row=row()
        for(x in 0..2){
            val i=y*3+x
            val button=action(board[i].ifEmpty{" "}){play(i)}
            button.textSize=36f;button.background=rounded(panel,14)
            button.setTextColor(if(board[i]=="X")accent else Color.rgb(255,179,93))
            button.isEnabled=enabled&&board[i].isEmpty()
            button.contentDescription="Клетка ${i+1}: "+board[i].ifEmpty{"пусто"}
            row.addView(button,LinearLayout.LayoutParams(0,dp(94),1f).apply{setMargins(dp(4),dp(4),dp(4),dp(4))})
        };parent.addView(row)
    }
}
private class LocalBoard(val a:MainActivity,val computer:Boolean){
    var board=MutableList(9){""};var turn="X";var result=""
    fun show():Unit=with(a){
        setup("board","Крестики-нолики")
        val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(12))
        center(list,when(result){"draw"->"Ничья";""->"Ход $turn";else->"Победил $result"})
        cells(list,board,result.isEmpty()){i->
            if(result.isEmpty()&&board[i].isEmpty()){
                board[i]=turn
                if(!this@LocalBoard.finish()){
                    turn=if(turn=="X")"O" else "X"
                    if(computer&&turn=="O"){
                        TicTacToe.computer(board)?.let{board[it]="O"}
                        if(!this@LocalBoard.finish())turn="X"
                    }
                }
                show()
            }
        }
        space(list);list.addView(action("Новая игра"){board=MutableList(9){""};turn="X";result="";show()})
    }
    fun finish():Boolean{
        val w=TicTacToe.winner(board);if(w.isEmpty())return false
        result=w
        if(computer){if(w=="X")a.progress.reward(15,5,1)else if(w=="draw")a.progress.reward(3)}
        return true
    }
}
private class Quiz(val a:MainActivity){
    var n=0;var correct=0;var x=0;var y=0;var options=emptyList<Int>()
    init{next()}
    fun next(){x=Random.nextInt(2,13);y=Random.nextInt(2,13);val pool=mutableSetOf(x*y);while(pool.size<4)pool.add((x*y+Random.nextInt(-12,13)).coerceAtLeast(1));options=pool.shuffled()}
    fun show(){with(a){
        setup("quiz","Математика")
        val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(12))
        if(n==5){center(list,"$correct из 5 · +${correct*3} XP");list.addView(action("Играть снова"){n=0;correct=0;next();show()});return}
        center(list,"Вопрос ${n+1} из 5")
        list.addView(txt("$x × $y = ?",32,Color.WHITE,true).apply{gravity=Gravity.CENTER});space(list,20)
        options.forEach{v->list.addView(action(v.toString()){if(v==x*y)correct++;n++;if(n==5)progress.reward(correct*3,correct,if(correct==5)1 else 0)else next();show()});space(list)}
    }}
}
