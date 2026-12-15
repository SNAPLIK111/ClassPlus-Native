package app.classplus.nativeapp

import android.app.AlertDialog
import android.graphics.Color
import android.widget.LinearLayout
import org.json.JSONArray
import org.json.JSONObject

private data class Match(val id:Int,val x:Int,val o:Int,val board:String,val turn:String,val status:String,val result:String,val xName:String,val oName:String){
    companion object{fun from(j:JSONObject)=Match(j.getInt("id"),j.getInt("x"),j.getInt("o"),j.getString("board"),j.getString("turn"),j.getString("status"),j.getString("result"),j.getString("x_name"),j.getString("o_name"))}
    fun mark(uid:Int)=if(uid==x)"X" else "O"
    fun opponent(uid:Int)=if(uid==x)oName else xName
    fun summary(uid:Int)=when(status){"pending"->if(uid==o)"Вас пригласили" else "Ожидает принятия";"active"->if(mark(uid)==turn)"Ваш ход" else "Ход соперника";"finished"->if(result=="draw")"Ничья" else if(result==mark(uid))"Победа" else "Поражение";"declined"->"Отклонено";else->"Отменено"}
}
private fun <T> MainActivity.gameWork(onError:(String)->Unit,onDone:(T)->Unit,block:()->T){
    if(activeLoad)return
    activeLoad=true;val e=epoch
    workers.execute{
        try{val result=block();main.post{if(epoch==e&&!isFinishing){activeLoad=false;onDone(result)}}}
        catch(t:Throwable){main.post{if(epoch==e&&!isFinishing){activeLoad=false;onError(if(t is ApiError&&t.status==404)"Для онлайн-игр обновите сервер до версии 2.1." else t.message?:"Ошибка соединения")}}}
    }
}
internal fun MainActivity.showOnlineGames(){
    setup("onlineGames","Онлайн-игры")
    val (_,list)=scroller(root);list.setPadding(dp(14),dp(8),dp(14),dp(14))
    val uid=me?.id;val t=token
    if(uid==null||t==null){center(list,"Войдите для игры с друзьями");list.addView(action("Войти"){showAuth()});return}
    val status=txt("",14,accent);list.addView(status)
    list.addView(txt("Партии",19,Color.WHITE,true));val matches=col();list.addView(matches)
    list.addView(action("Обновить"){onlineRefresh?.invoke()});space(list,18)
    list.addView(txt("Пригласить игрока",19,Color.WHITE,true));val query=edit("Логин игрока");list.addView(query);space(list)
    val people=col();list.addView(action("Найти"){if(activeLoad)status.text="Подождите завершения запроса." else findGamePeople(t,query.text.toString(),people,status)});list.addView(people)
    fun reload(){
        gameWork({status.text=it},{rows:List<Match>->
            status.text="";matches.removeAllViews()
            if(rows.isEmpty())center(matches,"Нет партий")
            rows.forEach{m->item(matches,m.opponent(uid),m.summary(uid),"×"){showOnlineBoard(m)}}
        }){JSONArray(Api.request("/games",t)).objects().map{Match.from(it)}}
    }
    onlineRefresh={reload()};reload()
}
private fun MainActivity.findGamePeople(t:String,q:String,people:LinearLayout,status:android.widget.TextView){
    gameWork({status.text=it},{rows:List<Person>->
        people.removeAllViews();if(rows.isEmpty())center(people,"Пользователи не найдены")
        rows.forEach{p->item(people,p.name,"@"+p.login,"+"){gameWork({status.text=it},{m:Match->showOnlineBoard(m)}){Match.from(JSONObject(Api.request("/games",t,json("peer" to p.id))))}}}
    }){Api.people(t,q)}
}
private fun MainActivity.showOnlineBoard(initial:Match){
    val uid=me?.id?:return;val t=token?:return
    setup("onlineBoard","Онлайн-партия");val (_,list)=scroller(root);list.setPadding(dp(14),dp(8),dp(14),dp(14))
    var match=initial;val status=txt("",14,secondary)
    val content=col();list.addView(content);list.addView(status)
    lateinit var render:()->Unit
    fun request(path:String,body:JSONObject?=null){
        gameWork({status.text=it},{m:Match->status.text="";match=m;render()}){Match.from(JSONObject(Api.request("/games/${match.id}"+path,t,body)))}
    }
    render={
        content.removeAllViews();content.addView(txt(match.opponent(uid),24,Color.WHITE,true))
        content.addView(txt("Вы — ${match.mark(uid)} · ${match.summary(uid)}",16,accent));space(content)
        if(match.board.length==9)cells(content,match.board.map{if(it=='-')"" else it.toString()},match.status=="active"&&match.turn==match.mark(uid)){i->request("/move",json("cell" to i,"board" to match.board))}
        if(match.status=="pending"&&match.o==uid){content.addView(action("Принять"){request("/respond",json("accept" to true))});space(content);content.addView(small("Отклонить"){request("/respond",json("accept" to false))})}
        if(match.status=="pending"||match.status=="active")content.addView(small(if(match.status=="active")"Сдаться" else "Отменить приглашение"){AlertDialog.Builder(this).setMessage("Завершить партию?").setNegativeButton("Нет",null).setPositiveButton("Да"){_,_->request("/leave",JSONObject())}.show()})
        content.addView(small("Обновить"){request("")})
    }
    render();onlineRefresh={request("")}
}
