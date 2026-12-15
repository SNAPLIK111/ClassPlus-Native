package app.classplus.nativeapp

import android.graphics.Color
import android.view.Gravity
import android.widget.LinearLayout
import kotlin.random.Random

internal object TileRules {
    fun slide(b:List<Int>,d:Int):Pair<List<Int>,Int>{
        val out=b.toMutableList();var score=0
        for(line in 0..3){
            val indexes=(0..3).map{k->when(d){0->line*4+k;1->line*4+3-k;2->k*4+line;else->(3-k)*4+line}}
            val values=indexes.map{b[it]}.filter{it!=0};val merged=mutableListOf<Int>();var i=0
            while(i<values.size){if(i+1<values.size&&values[i]==values[i+1]){val n=values[i]*2;merged.add(n);score+=n;i+=2}else{merged.add(values[i]);i++}}
            indexes.forEachIndexed{j,index->out[index]=merged.getOrElse(j){0}}
        }
        return out to score
    }
    fun spawn(board:MutableList<Int>){board.indices.filter{board[it]==0}.randomOrNull()?.let{board[it]=if(Random.nextInt(10)==0)4 else 2}}
    fun start()=MutableList(16){0}.apply{spawn(this);spawn(this)}
}
internal class TilesGame(val a:MainActivity){
    var board=TileRules.start();var score=0;var over=false;var won=false
    fun show():Unit=with(a){
        setup("tiles","Числовые плитки")
        val (_,list)=scroller(root);list.setPadding(dp(16),dp(10),dp(16),dp(16))
        center(list,"Счёт: $score\n"+(if(over)"Ходов больше нет" else if(won)"Цель достигнута!" else "Соединяйте одинаковые числа до 2048"))
        for(y in 0..3){val r=row();for(x in 0..3){val n=board[y*4+x];r.addView(txt(if(n==0)"" else "$n",22,Color.WHITE,true).apply{gravity=Gravity.CENTER;background=rounded(if(n==0)panel else Color.HSVToColor(floatArrayOf(263f,0.55f,(0.45f+Integer.numberOfTrailingZeros(n)*0.045f).coerceAtMost(1f))),12)},LinearLayout.LayoutParams(0,dp(65),1f).apply{setMargins(dp(3),dp(3),dp(3),dp(3))})};list.addView(r)}
        val top=row().apply{gravity=Gravity.CENTER};top.addView(action("↑"){move(2)}.apply{isEnabled=!over},LinearLayout.LayoutParams(dp(64),dp(48)));list.addView(top)
        val r=row().apply{gravity=Gravity.CENTER};listOf("←" to 0,"↓" to 3,"→" to 1).forEach{(s,d)->r.addView(action(s){move(d)}.apply{isEnabled=!over},LinearLayout.LayoutParams(dp(64),dp(48)).apply{setMargins(dp(4),dp(4),dp(4),dp(4))})};list.addView(r)
        space(list);list.addView(action("Новая игра"){board=TileRules.start();score=0;over=false;won=false;show()})
    }
    fun move(d:Int){
        if(over)return
        val (next,points)=TileRules.slide(board,d);if(next==board)return
        board=next.toMutableList();score+=points;TileRules.spawn(board)
        if(!won&&board.any{it>=2048}){won=true;a.progress.reward(40,20,1)}
        over=(0..3).all{TileRules.slide(board,it).first==board}
        if(over&&!won)a.progress.reward((score/100).coerceAtMost(15),(score/200).coerceAtMost(5))
        show()
    }
}
internal class MemoryGame(val a:MainActivity){
    private val icons=listOf("🍓","🌙","🎈","🐱","🌻","🍀")
    var cards=(icons+icons).shuffled();val matched=mutableSetOf<Int>();var first:Int?=null;var second:Int?=null;var moves=0
    fun show():Unit=with(a){
        setup("memory","Найди пары")
        val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(16))
        center(list,if(matched.size==12)"Все пары найдены! +20 XP" else "Пары: ${matched.size/2}/6 · Ходы: $moves")
        for(y in 0..3){val r=row();for(x in 0..2){val i=y*3+x
            val v=action(if(i in matched||first==i||second==i)cards[i] else "?"){flip(i)}
            v.textSize=30f;v.setTextColor(Color.WHITE);v.background=rounded(if(i in matched)Color.rgb(37,95,70) else panel,14);v.isEnabled=i !in matched&&first!=i&&second==null
            r.addView(v,LinearLayout.LayoutParams(0,dp(75),1f).apply{setMargins(dp(4),dp(4),dp(4),dp(4))})
        };list.addView(r)}
        space(list);list.addView(action("Новая игра"){cards=(icons+icons).shuffled();matched.clear();first=null;second=null;moves=0;show()})
    }
    fun flip(i:Int){
        if(i in matched||first==i||second!=null)return
        val p=first
        if(p==null){first=i;show();return}
        moves++
        if(cards[p]==cards[i]){matched.add(p);matched.add(i);first=null;if(matched.size==12)a.progress.reward(20,8,1);show()}
        else{second=i;show();val e=a.epoch;a.main.postDelayed({if(a.epoch==e&&a.screen=="memory"){first=null;second=null;show()}},750)}
    }
}
internal class RPSGame(val a:MainActivity){
    val names=listOf("Камень","Ножницы","Бумага");val icons=listOf("✊","✌️","✋")
    var own=0;var bot=0;var rounds=0;var last="Выберите жест"
    fun show():Unit=with(a){
        setup("rps","Камень, ножницы, бумага")
        val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(16))
        list.addView(txt("$own : $bot",44,Color.WHITE,true).apply{gravity=Gravity.CENTER})
        center(list,"Вы · Компьютер\n"+(if(rounds==5){if(own>bot)"Победа!" else if(own==bot)"Ничья" else "Компьютер победил"}else "Раунд ${rounds+1} из 5")+"\n"+last)
        val r=row();names.forEachIndexed{i,n->r.addView(action(icons[i]+"\n"+n){play(i)}.apply{textSize=14f;isEnabled=rounds<5},LinearLayout.LayoutParams(0,dp(80),1f).apply{setMargins(dp(3),0,dp(3),0)})};list.addView(r);space(list)
        list.addView(action("Новая игра"){own=0;bot=0;rounds=0;last="Выберите жест";show()})
    }
    fun play(i:Int){
        if(rounds>=5)return
        val j=Random.nextInt(3);val result=if(i==j)"Ничья" else if((i+1)%3==j){"Вы выиграли".also{own++}}else{"Компьютер выиграл".also{bot++}}
        last=icons[i]+" против "+icons[j]+"\n"+result;rounds++
        if(rounds==5){if(own>bot)a.progress.reward(12,5,1)else if(own==bot)a.progress.reward(3)}
        show()
    }
}
