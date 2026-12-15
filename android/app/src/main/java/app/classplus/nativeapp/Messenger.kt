package app.classplus.nativeapp

import android.app.AlertDialog
import android.graphics.Color
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

internal data class ChatGroup(val id:Int,val title:String,val owner:Int,val ownerName:String,val state:String,val memberCount:Int,val lastText:String,val lastCreated:Long){
    companion object{fun from(j:JSONObject)=ChatGroup(j.getInt("id"),j.getString("title"),j.getInt("owner"),j.getString("owner_name"),j.getString("state"),j.getInt("member_count"),j.optString("last_text"),j.getLong("last_created"))}
}
internal data class InboxSnapshot(val people:List<Person>,val latest:Map<Int,Msg>,val groups:List<ChatGroup>,val groupError:String)
internal fun loadInbox(t:String):InboxSnapshot {
    val pairs=try{
        JSONArray(Api.request("/dialogs",t)).objects().map{Person.from(it.getJSONObject("person")) to Msg.from(it.getJSONObject("message"))}
    }catch(e:ApiError){
        if(e.status!=404)throw e
        Api.people(t).mapNotNull{p->Api.messages(t,p.id).lastOrNull()?.let{p to it}}
    }
    var error=""
    val groups=try{JSONArray(Api.request("/groups",t)).objects().map{ChatGroup.from(it)}}catch(e:Exception){error=if(e is ApiError&&e.status==404)"Для групп обновите Render до 3.0." else e.message?:"Группы недоступны";emptyList()}
    return InboxSnapshot(pairs.map{it.first},pairs.associate{it.first.id to it.second},groups,error)
}
private data class GroupMessage(val id:Int,val sender:Int,val name:String,val text:String,val created:Long){
    companion object{fun from(j:JSONObject)=GroupMessage(j.getInt("id"),j.getInt("sender"),j.getString("sender_name"),j.getString("text"),j.getLong("created"))}
}
private fun <T> MainActivity.groupWork(status:TextView,onDone:(T)->Unit,block:()->T){
    if(activeLoad){status.text="Подождите завершения запроса.";return}
    activeLoad=true;val e=epoch
    workers.execute{
        try{val result=block();main.post{if(epoch==e&&!isFinishing){activeLoad=false;onDone(result)}}}
        catch(t:Throwable){main.post{if(epoch==e&&!isFinishing){activeLoad=false;status.text=if(t is ApiError&&t.status==404)"Группа недоступна или сервер не обновлён." else t.message?:"Ошибка соединения"}}}
    }
}
internal fun MainActivity.showCreateGroup(){
    val t=token?:return
    setup("newGroup","Новая группа")
    val (_,list)=scroller(root);list.setPadding(dp(16),dp(10),dp(16),dp(16))
    val title=edit("Название группы");list.addView(title);space(list)
    groupPicker(list,t,emptySet(),"Создать и пригласить"){selected,status->
        val name=title.text.toString().trim()
        if(name.isEmpty()||name.length>64){status.text="Название: от 1 до 64 символов.";return@groupPicker}
        groupWork(status,{g:ChatGroup->showGroup(g)}){ChatGroup.from(JSONObject(Api.request("/groups",t,json("title" to name,"members" to JSONArray(selected.map{it.id})))))}
    }
}
private fun MainActivity.groupPicker(parent:LinearLayout,t:String,excluded:Set<Int>,submit:String,send:(List<Person>,TextView)->Unit){
    val chosen=linkedMapOf<Int,Person>();val selection=txt("Выберите участников",14,accent)
    val query=edit("Логин пользователя");val status=txt("",14,secondary);val rows=col()
    parent.addView(selection);parent.addView(query);space(parent)
    fun find(){
        val q=query.text.toString().trim()
        groupWork(status,{people:List<Person>->
            status.text="";rows.removeAllViews()
            if(people.isEmpty())center(rows,"Пользователи не найдены")
            people.filter{it.id !in excluded}.forEach{p->
                val mark=txt(if(chosen.containsKey(p.id))"✓" else "+",21,accent,true)
                val r=row().apply{setPadding(0,dp(8),0,dp(8))}
                val photo=decodeAvatar(p.avatar)
                if(photo!=null)r.addView(android.widget.ImageView(this).apply{setImageBitmap(photo);scaleType=android.widget.ImageView.ScaleType.CENTER_CROP},LinearLayout.LayoutParams(dp(42),dp(42)))
                val c=col().apply{setPadding(dp(8),0,0,0)};c.addView(txt(p.name,16,Color.WHITE,true));c.addView(txt("@"+p.login,13,secondary))
                r.addView(c,LinearLayout.LayoutParams(0,-2,1f));r.addView(mark)
                r.isClickable=true;r.setOnClickListener{if(chosen.containsKey(p.id)){chosen.remove(p.id);mark.text="+"}else if(chosen.size<19){chosen[p.id]=p;mark.text="✓"}else alert("До 19 приглашённых.");selection.text="Выбрано ${chosen.size}: "+chosen.values.joinToString(", "){it.name}}
                rows.addView(r)
            }
        }){Api.people(t,q)}
    }
    parent.addView(action("Найти"){find()});parent.addView(rows);space(parent)
    parent.addView(action(submit){if(chosen.isEmpty())status.text="Выберите участников." else send(chosen.values.toList(),status)})
    parent.addView(status);find()
}
internal fun MainActivity.showGroup(initial:ChatGroup){
    if(initial.state=="active"){modern.thread(ChatRef("group",initial.id,initial.title,"Группа",owner=initial.owner));return}
    val t=token?:return;val uid=me?.id?:return
    setup("group",initial.title)
    val (_,list)=scroller(root)
    val status=txt("",13,secondary).apply{setPadding(dp(14),dp(6),dp(14),dp(6))};root.addView(status)
    if(initial.state=="pending"){
        center(list,"${initial.ownerName} приглашает вас в группу")
        list.addView(action("Принять"){groupWork(status,{_:String->groupWork(status,{g:ChatGroup->showGroup(g)}){ChatGroup.from(JSONObject(Api.request("/groups/${initial.id}",t)))}}){Api.request("/groups/${initial.id}/respond",t,json("accept" to true))}})
        space(list);list.addView(small("Отклонить"){groupWork(status,{_:String->showInbox()}){Api.request("/groups/${initial.id}/respond",t,json("accept" to false))}})
        return
    }
    val header=row();header.addView(small("Участники"){showGroupInfo(initial)})
    header.addView(small("Покинуть"){AlertDialog.Builder(this).setMessage("Покинуть группу?").setNegativeButton("Отмена",null).setPositiveButton("Покинуть"){_,_->groupWork(status,{_:String->showInbox()}){Api.request("/groups/${initial.id}/leave",t,JSONObject())}}.show()})
    root.addView(header,1)
    var lastId:Int?=null
    fun reload(){
        if(activeLoad)return
        groupWork(status,{messages:List<GroupMessage>->
            if(messages.lastOrNull()?.id==lastId&&list.childCount>0)return@groupWork
            lastId=messages.lastOrNull()?.id;list.removeAllViews()
            if(messages.isEmpty())center(list,"Начните разговор")
            messages.forEach{m->
                val own=m.sender==uid
                if(!own)list.addView(txt(m.name,13,accent,true).apply{setPadding(dp(27),dp(6),0,0)})
                bubble(list,m.text,own,SimpleDateFormat("HH:mm",Locale.getDefault()).format(Date(m.created*1000))){
                    val options=if(own)arrayOf("Копировать")else arrayOf("Копировать","Пожаловаться")
                    AlertDialog.Builder(this).setItems(options){_,i->if(i==0)copy(m.text)else reason("Жалоба"){why->groupWork(status,{_:String->toast("Жалоба отправлена")}){Api.request("/reports",t,json("message_id" to m.id,"reason" to why))}}}.show()
                }
            }
            (list.parent as? android.widget.ScrollView)?.post{(list.parent as? android.widget.ScrollView)?.fullScroll(View.FOCUS_DOWN)}
        }){JSONArray(Api.request("/groups/${initial.id}/messages",t)).objects().map{GroupMessage.from(it)}}
    }
    composer(root){text,input->
        if(text.length>1500){alert("Не более 1500 символов.");return@composer}
        groupWork(status,{_:String->if(input.text.toString().trim()==text)input.text.clear();status.text="";reload()}){Api.request("/groups/${initial.id}/messages",t,json("text" to text))}
    }
    onlineRefresh={reload()};reload()
}
internal fun MainActivity.showGroupInfo(group:ChatGroup){
    val t=token?:return;setup("groupInfo",group.title);val (_,list)=scroller(root);val status=txt("",14,secondary)
    list.addView(small("Вернуться в чат"){showGroup(group)});list.addView(status)
    groupWork(status,{members:List<Person>->
        members.forEach{p->item(list,p.name,if(p.id==group.owner)"Владелец группы"else "@"+p.login,p.name.take(1).uppercase(),p.avatar){toast(p.name)}}
        if(group.owner==me?.id)list.addView(action("Пригласить людей"){setup("groupInvite","Пригласить");val (_,c)=scroller(root);c.setPadding(dp(16),dp(8),dp(16),dp(12));groupPicker(c,t,members.map{it.id}.toSet(),"Отправить приглашения"){selected,info->groupWork(info,{_:String->toast("Приглашения отправлены");showGroupInfo(group)}){Api.request("/groups/${group.id}/invite",t,json("members" to JSONArray(selected.map{it.id})))}}})
    }){JSONArray(Api.request("/groups/${group.id}/members",t)).objects().map{Person.from(it)}}
}
