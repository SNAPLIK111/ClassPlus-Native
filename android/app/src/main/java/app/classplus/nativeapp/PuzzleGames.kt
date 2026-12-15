package app.classplus.nativeapp

import android.graphics.Color
import android.view.Gravity
import android.widget.LinearLayout
import android.text.InputType

private fun MainActivity.puzzleList(key:String,title:String):LinearLayout {
    setup(key,title)
    return scroller(root).second.apply { setPadding(dp(14),dp(8),dp(14),dp(16)) }
}
private fun MainActivity.puzzleCell(row:LinearLayout,label:String,color:Int,enabled:Boolean,run:()->Unit) {
    val b=action(label,run).apply {
        textSize=19f;setTextColor(Color.WHITE);background=rounded(color,10)
        minWidth=0;minimumWidth=0;setPadding(0,0,0,0);isEnabled=enabled
    }
    row.addView(b,LinearLayout.LayoutParams(0,dp(49),1f).apply{setMargins(dp(2),dp(2),dp(2),dp(2))})
}
internal class MinesGame(val a:MainActivity) {
    private var game=MineRules();private var marking=false
    fun show():Unit=with(a) {
        val list=puzzleList("mines","Сапёр")
        center(list,when {game.won->"Поле очищено! +25 XP";game.lost->"Мина! Попробуйте снова.";else->"Мины: 6 · Флажки: ${game.flags.size}/6"})
        list.addView(action(if(marking)"Режим: флажок ⚑" else "Режим: открыть клетку"){marking=!marking;show()})
        space(list,8)
        for(y in 0 until game.size) {
            val r=row()
            for(x in 0 until game.size) {
                val i=y*game.size+x;val open=i in game.opened
                val bomb=game.lost&&i in game.mines
                val label=when {bomb->"✹";i in game.flags->"⚑";open&&game.count(i)>0->game.count(i).toString();open->"·";else->""}
                puzzleCell(r,label,when{bomb->Color.rgb(145,53,64);open->Color.rgb(42,72,78);else->panel},!game.won&&!game.lost&&!open){
                    if(marking)game.flag(i)else game.open(i)
                    if(game.won)progress.reward(25,10,1)
                    show()
                }
            };list.addView(r)
        }
        space(list);list.addView(action("Новая игра"){game=MineRules();marking=false;show()})
    }
}
internal class FifteenGame(val a:MainActivity) {
    private var game=FifteenRules()
    fun show():Unit=with(a) {
        val list=puzzleList("fifteen","Пятнашки")
        center(list,if(game.won)"Головоломка решена! +25 XP" else "Ходы: ${game.moves}\nСоберите числа от 1 до 15 по порядку.")
        for(y in 0..3) {
            val r=row()
            for(x in 0..3) {
                val i=y*4+x;val n=game.board[i]
                puzzleCell(r,if(n==0)"" else n.toString(),if(n==0)bg else if(n==i+1)Color.rgb(37,95,85) else panel,!game.won&&game.canMove(i)){
                    game.move(i);if(game.won)progress.reward(25,10,1);show()
                }
            };list.addView(r)
        }
        space(list);list.addView(action("Перемешать"){game=FifteenRules();show()})
    }
}
internal class FourGame(val a:MainActivity) {
    private var game=FourRules();private var computer=true
    fun show():Unit=with(a) {
        val list=puzzleList("four","Четыре в ряд")
        center(list,when{game.winner==1->if(computer)"Вы победили! +20 XP" else "Победили бирюзовые";game.winner==2->if(computer)"Компьютер победил" else "Победили оранжевые";game.draw->"Ничья";else->if(computer)"Ваш ход · соберите четыре в ряд" else if(game.turn==1)"Ход бирюзовых" else "Ход оранжевых"})
        val choices=row()
        for(c in 0..6)puzzleCell(choices,"↓",panel,game.winner==0&&!game.draw&&game.openColumn(c)){play(c)}
        list.addView(choices)
        for(y in 0..5) {
            val r=row()
            for(x in 0..6) {
                val mark=game.board[y*7+x]
                val t=txt("●",26,when(mark){1->accent;2->Color.rgb(255,176,97);else->Color.rgb(54,73,91)},true).apply{gravity=Gravity.CENTER;background=rounded(panel,10)}
                r.addView(t,LinearLayout.LayoutParams(0,dp(43),1f).apply{setMargins(dp(2),dp(2),dp(2),dp(2))})
            };list.addView(r)
        }
        space(list);list.addView(action("Новая игра"){game=FourRules();show()});space(list,8)
        list.addView(action(if(computer)"Играть вдвоём" else "Играть с компьютером"){computer=!computer;game=FourRules();show()})
    }
    private fun play(c:Int){
        game.play(c)
        if(computer&&game.winner==0&&!game.draw)game.botColumn()?.let{game.play(it)}
        if(computer&&game.winner==1)a.progress.reward(20,8,1)
        else if(computer&&game.draw)a.progress.reward(3)
        show()
    }
}
internal class GuessGame(val a:MainActivity) {
    private var game=GuessRules()
    fun show():Unit=with(a) {
        val list=puzzleList("guess","Угадай число")
        center(list,when{game.won->"Верно! Число ${game.answer}. +15 XP";game.over->"Попытки закончились. Число: ${game.answer}";else->"Число от 1 до 100. Осталось попыток: ${7-game.attempts.size}"})
        game.attempts.forEach{n->list.addView(txt("$n · ${game.hint(n)}",17,secondary).apply{setPadding(dp(8),dp(8),0,dp(8))})}
        if(!game.over){
            val field=edit("Ваше число").apply{inputType=InputType.TYPE_CLASS_NUMBER}
            list.addView(field);space(list,8)
            list.addView(action("Проверить"){
                val n=field.text.toString().toIntOrNull()
                if(n==null||!game.guess(n)){toast("Введите новое число от 1 до 100");return@action}
                if(game.won)progress.reward(15,5,1)
                show()
            })
        }
        space(list);list.addView(action("Новая игра"){game=GuessRules();show()})
    }
}
