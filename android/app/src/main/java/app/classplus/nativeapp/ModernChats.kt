package app.classplus.nativeapp

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.MediaStore
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.widget.*
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.net.URLEncoder

internal data class ChatRef(val kind:String,val peer:Int,val title:String,val subtitle:String="",val avatar:String="",val state:String="active",val owner:Int=0,val lastText:String="",val lastCreated:Long=0,val pinned:Boolean=false,val archived:Boolean=false,val folder:String=""){
    fun target()=json("kind" to kind,"peer" to peer)
    companion object{fun from(j:JSONObject)=ChatRef(j.getString("kind"),j.getInt("peer"),j.getString("title"),j.optString("subtitle"),j.optString("avatar",""),j.optString("state","active"),j.optInt("owner"),j.optString("last_text"),j.optLong("last_created"),j.optInt("pinned")==1,j.optInt("archived")==1,j.optString("folder"))}
}
private val EMOJI=listOf("👍","❤️","😂","🔥","😮","😢","👏","🎉")
internal class ModernChats(private val a:MainActivity){
    private var inboxRows:List<ChatRef> = emptyList()
    private var incomingDialog=false
    private var archive=false
    private var filter="Все"
    private var activeChat:ChatRef?=null
    private var sendExternal:((JSONObject)->Unit)?=null
    private var externalEpoch=0
    private var permissionAction:(()->Unit)?=null
    private var recording:MediaRecorder?=null
    private var recordingFile:File?=null
    private var afterRecord:(()->Unit)?=null
    private var pendingSave:ByteArray?=null
    private var busy=false
    private var currentActor:Int?=null
    private fun <T> request(quiet:Boolean=false,done:(T)->Unit,work:()->T){
        val epoch=a.epoch
        a.workers.execute{
            try{val result=work();a.main.post{if(a.epoch==epoch&&!a.isFinishing)done(result)}}
            catch(e:Exception){a.main.post{if(a.epoch==epoch&&!a.isFinishing){busy=false;if(e is ApiError && e.status==401&&a.screen!="auth"){a.clearLogin()}else if(!quiet)a.alert(e.message?:"Ошибка соединения")}}}
        }
    }
    private fun textDialog(title:String,initial:String="",onDone:(String)->Unit){
        val f=a.edit(title);f.setText(initial)
        AlertDialog.Builder(a).setTitle(title).setView(f).setNegativeButton("Отмена",null).setPositiveButton("Готово"){_,_->onDone(f.text.toString().trim())}.show()
    }
    private fun watch(edit:EditText,change:(String)->Unit){edit.addTextChangedListener(object:TextWatcher{override fun beforeTextChanged(s:CharSequence?,start:Int,count:Int,after:Int){};override fun onTextChanged(s:CharSequence?,start:Int,before:Int,count:Int){change(s.toString())};override fun afterTextChanged(s:Editable?){}})}
    private fun glass()=a.glassBackdrop()
    private fun go(c:ChatRef){
        if(c.state=="pending"){
            val t=a.token?:return
            request(done={g:ChatGroup->a.showGroup(g)}){ChatGroup.from(JSONObject(Api.request("/groups/${c.peer}",t)))}
        }else thread(c)
    }
    fun inbox():Unit=with(a){
        stopRecording();busy=false;activeChat=null
        if(currentActor!=me?.id){inboxRows=emptyList();archive=false;filter="Все";currentActor=me?.id}
        val bar=setup("inbox",if(archive)"Архив" else "Чаты",false);root.background=glass()
        if(me!=null){
            bar.addView(small("⚙"){privacy()});bar.addView(small("+"){
                AlertDialog.Builder(this).setItems(arrayOf("Личное сообщение","Создать группу","Каналы","Обычное SMS")){_,i->when(i){0->showPeople();1->showCreateGroup();2->channels();else->sms()}}.show()
            })
        }
        val q=edit("Поиск чатов и сообщений").apply{setSingleLine(true);background=glassPanel(28);textSize=15f}
        val strip=HorizontalScrollView(this).apply{isHorizontalScrollBarEnabled=false};val filters=row();strip.addView(filters)
        if(me!=null){root.addView(q,LinearLayout.LayoutParams(-1,-2).apply{setMargins(dp(14),0,dp(14),dp(10))});root.addView(strip)}
        val (_,list)=scroller(root)
        var lastListFingerprint:String?=null
        fun render(){
            // Polling should never rebuild the chat list or restart UI animations if nothing changed.
            val fingerprint=archive.toString()+"|"+filter+"|"+q.text.toString()+"|"+me?.id+"|"+inboxRows.hashCode()
            if(lastListFingerprint==fingerprint)return
            lastListFingerprint=fingerprint
            list.removeAllViews();filters.removeAllViews()
            if(me==null){
                val card=col().apply{background=glassPanel(25);gravity=Gravity.CENTER_HORIZONTAL;setPadding(dp(20),dp(24),dp(20),dp(22))}
                card.addView(GlassIcon(this,"inbox",accent),LinearLayout.LayoutParams(dp(48),dp(48)));space(card,12)
                card.addView(txt("Чаты Класс+",22,Color.WHITE,true));space(card,8)
                card.addView(txt("Войдите для переписки",15,secondary).apply{gravity=Gravity.CENTER});space(card,18)
                card.addView(action("Войти в аккаунт"){showAuth()},LinearLayout.LayoutParams(-1,dp(48)))
                list.addView(card,LinearLayout.LayoutParams(-1,-2).apply{setMargins(dp(20),dp(38),dp(20),dp(14))});return
            }
            val fs=listOf("Все","Личные","Группы","Каналы")+inboxRows.map{it.folder}.filter{it.isNotBlank()}.distinct().sorted()
            fs.forEach{f->filters.addView(small(f){filter=f;render()}.apply{setTextColor(if(f==filter)accent else secondary);background=rounded(if(f==filter)Color.argb(54,107,219,199)else Color.TRANSPARENT,22)})}
            list.addView(small(if(archive)"← Все чаты" else "Архив"){archive=!archive;inbox()})
            val text=q.text.toString().trim()
            val found=inboxRows.filter{it.archived==archive&&(filter=="Все"||filter=="Личные"&&it.kind in listOf("direct","saved")||filter=="Группы"&&it.kind=="group"||filter=="Каналы"&&it.kind=="channel"||it.folder==filter)&&(text.isEmpty()||it.title.contains(text,true)||it.subtitle.contains(text,true)||it.lastText.contains(text,true))}
            if(found.isEmpty())center(list,"Нет чатов")
            found.forEach{c->
                val before=list.childCount
                val cell=row().apply{setPadding(dp(15),dp(10),dp(15),dp(10));gravity=Gravity.CENTER_VERTICAL;isClickable=true;isFocusable=true
                    background=android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(Color.argb(32,107,219,199)),null,rounded(Color.WHITE,12))
                    setOnClickListener{go(c)}
                }
                val image=decodeAvatar(c.avatar)
                val av=if(image!=null) ImageView(this).apply{setImageBitmap(image);scaleType=ImageView.ScaleType.CENTER_CROP;background=rounded(panel,28);clipToOutline=true}
                    else txt(when(c.kind){"saved"->"★";"channel"->"◉";"group"->"◎";else->c.title.take(1).uppercase()},21,Color.WHITE,true).apply{gravity=Gravity.CENTER;background=GradientDrawable(GradientDrawable.Orientation.TL_BR,intArrayOf(Color.rgb(58,121,142),Color.rgb(47,70,113))).apply{cornerRadius=dp(28).toFloat()}}
                cell.addView(av,LinearLayout.LayoutParams(dp(54),dp(54)))
                val detail=col().apply{setPadding(dp(12),0,0,0)}
                val headline=row()
                headline.addView(txt(c.title,16,Color.WHITE,true).apply{maxLines=1;ellipsize=android.text.TextUtils.TruncateAt.END},LinearLayout.LayoutParams(0,-2,1f))
                if(c.pinned)headline.addView(txt("◆",10,accent).apply{setPadding(dp(3),0,dp(7),0);contentDescription="Закреплено"})
                if(c.lastCreated>0)headline.addView(txt(chatDate(c.lastCreated),11,secondary).apply{setPadding(dp(6),0,0,0)})
                detail.addView(headline)
                detail.addView(txt(c.lastText.ifBlank{c.subtitle},14,secondary).apply{maxLines=1;ellipsize=android.text.TextUtils.TruncateAt.END;setPadding(0,dp(5),0,0)})
                cell.addView(detail,LinearLayout.LayoutParams(0,-2,1f))
                list.addView(cell,LinearLayout.LayoutParams(-1,-2))
                pressMotion(cell)

                list.getChildAt(before)?.setOnLongClickListener{
                    AlertDialog.Builder(this).setTitle(c.title).setItems(arrayOf(if(c.pinned)"Открепить" else "Закрепить",if(c.archived)"Вернуть из архива" else "В архив","Папка…")){_,i->
                        when(i){0->pref(c,!c.pinned,c.archived,c.folder){refreshInbox(q.text.toString(),render={render()})};1->pref(c,c.pinned,!c.archived,c.folder){refreshInbox(q.text.toString(),render={render()})};else->textDialog("Название папки",c.folder){f->pref(c,c.pinned,c.archived,f){refreshInbox(q.text.toString(),render={render()})}}}
                    }.show();true
                }
                list.addView(View(this).apply{setBackgroundColor(Color.argb(24,166,184,204))},LinearLayout.LayoutParams(-1,dp(1)).apply{leftMargin=dp(81);rightMargin=dp(15)})
            }
        }
        watch(q){value->render();main.postDelayed({if(screen=="inbox"&&q.text.toString()==value)refreshInbox(value){render()}},350)};render();tabs("inbox")
        if(me!=null){refreshInbox(q.text.toString()){render()};onlineRefresh={refreshInbox(q.text.toString()){render()};pollCalls()}}
    }
    private fun chatDate(seconds:Long):String {
        val date=Date(seconds*1000)
        val day=SimpleDateFormat("yyyyMMdd",Locale.getDefault())
        val yesterday=java.util.Calendar.getInstance().apply{add(java.util.Calendar.DAY_OF_YEAR,-1)}.time
        return when(day.format(date)){
            day.format(Date())->SimpleDateFormat("HH:mm",Locale.getDefault()).format(date)
            day.format(yesterday)->"Вчера"
            else->SimpleDateFormat("dd MMM",Locale.getDefault()).format(date)
        }
    }
    private fun refreshInbox(query:String="",render:()->Unit){
        val t=a.token?:return;if(busy)return;busy=true
        request(quiet=false,done={r:List<ChatRef>->busy=false;inboxRows=r;render()}){JSONArray(Api.request("/v3/inbox?q="+URLEncoder.encode(query,"UTF-8"),t)).objects().map{ChatRef.from(it)}}
    }
    private fun pref(c:ChatRef,pin:Boolean,arch:Boolean,folder:String,done:()->Unit){
        val t=a.token?:return;val b=c.target().put("pinned",pin).put("archived",arch).put("folder",folder)
        request(done={_:String->done()}){Api.request("/v3/preferences",t,b)}
    }
    fun thread(chat:ChatRef):Unit=with(a){
        stopRecording();busy=false;activeChat=chat
        val t=token?:return;val uid=me?.id?:return
        val title=setup("modernThread",chat.title);root.background=glass();enterMotion(root,fromX=12,fromY=0)
        val status=txt(chat.subtitle,13,secondary).apply{setPadding(dp(60),0,dp(20),dp(8))};root.addView(status)
        val query=edit("Поиск по сообщениям").apply{visibility=View.GONE};root.addView(query)
        val pin=txt("",13,accent).apply{visibility=View.GONE;setPadding(dp(12),dp(8),dp(12),dp(8))};root.addView(pin)
        val (scroll,list)=scroller(root)
        val compose=row().apply{setPadding(dp(8),dp(7),dp(8),dp(7));background=dockGlass()}
        val input=edit("Сообщение").apply{maxLines=4;background=glassPanel(24)};val context=txt("",13,accent);context.visibility=View.GONE
        root.addView(context);val outer=col();outer.addView(compose);root.addView(outer)
        val attach=action("+"){}.apply{background=dockGlass(true);contentDescription="Прикрепить"}
        compose.addView(attach,LinearLayout.LayoutParams(dp(48),dp(48)))
        compose.addView(input,LinearLayout.LayoutParams(0,-2,1f))
        val send=action("↑"){}.apply{background=rounded(accent,25);setTextColor(bg);contentDescription="Отправить"};pressMotion(attach);pressMotion(send);compose.addView(send,LinearLayout.LayoutParams(dp(48),dp(48)).apply{leftMargin=dp(6)})
        var page=emptyList<JSONObject>();var older=emptyList<JSONObject>();var lastFingerprint="";var shownIds=emptySet<Int>();var canWrite=false;var hasMore=false
        var reply:Int?=null;var editing:Int?=null;var pinned:Int?=null;var lastTyping=0L
        fun resetContext(){reply=null;editing=null;context.visibility=View.GONE}
        context.setOnClickListener{resetContext()}
        fun reload(before:Int=0){
            if(busy)return;busy=true
            val q=query.text.toString().trim()
            val path="/v3/thread/${chat.kind}/${chat.peer}?before=$before&q="+URLEncoder.encode(q,"UTF-8")
            request(quiet=false,done={j:JSONObject->
                busy=false;if(q!=query.text.toString().trim())return@request
                val result=j.getJSONArray("messages").objects()
                if(before>0){older=result+older;hasMore=j.optBoolean("has_more")}else{page=result;if(older.isEmpty())hasMore=j.optBoolean("has_more")}
                canWrite=j.optBoolean("can_write");compose.visibility=if(canWrite)View.VISIBLE else View.GONE
                status.text=when{j.optBoolean("typing")->"печатает…";j.optBoolean("online")->"в сети";!canWrite->"Только чтение";else->chat.subtitle};status.setTextColor(if(j.optBoolean("online")||j.optBoolean("typing"))accent else secondary)
                pinned=if(j.isNull("pinned"))null else j.getInt("pinned")
                val all=(older+page).distinctBy{it.getInt("id")}
                pin.visibility=if(pinned!=null)View.VISIBLE else View.GONE
                pin.text="📌 "+(all.firstOrNull{it.getInt("id")==pinned}?.optString("text")?:"Закреплённое сообщение")+"   ×"
                val fingerprint=all.joinToString("|"){it.toString()}+hasMore
                if(fingerprint==lastFingerprint&&list.childCount>0)return@request
                val firstTime=lastFingerprint.isEmpty();lastFingerprint=fingerprint;val oldY=scroll.scrollY
                list.removeAllViews()
                if(hasMore&&all.isNotEmpty())list.addView(small("Загрузить предыдущие"){reload(all.first().getInt("id"))})
                if(all.isEmpty())center(list,if(q.isEmpty())"Начните разговор" else "Ничего не найдено")
                var lastDay=""
                all.forEach{m->
                    val date=Date(m.getLong("created")*1000)
                    val day=SimpleDateFormat("dd MMM yyyy",Locale.getDefault()).format(date)
                    if(day!=lastDay){
                        val stamp=txt(day,11,secondary,true).apply{gravity=Gravity.CENTER;background=glassPanel(18);setPadding(dp(12),dp(5),dp(12),dp(5))}
                        list.addView(stamp,LinearLayout.LayoutParams(-2,-2).apply{gravity=Gravity.CENTER_HORIZONTAL;topMargin=dp(10);bottomMargin=dp(6)})
                        lastDay=day
                    }
                    val mid=m.getInt("id");val own=m.getInt("sender")==uid
                    val file=m.optJSONObject("file")
                    val content=buildString{
                        if(!own&&chat.kind!="direct")append(m.optString("sender_name")+"\n")
                        if(!m.isNull("forwarded"))append("↪ "+m.getString("forwarded")+"\n")
                        if(!m.isNull("reply_text"))append("↩ "+m.getString("reply_text")+"\n")
                        if(!m.isNull("sticker"))append(m.getString("sticker")+"\n")
                        append(m.optString("text"))
                        if(file!=null)append("\n📎 "+file.getString("name"))
                        val reactions=m.optJSONArray("reactions")?.objects().orEmpty();if(reactions.isNotEmpty())append("\n"+reactions.joinToString("  "){it.getString("emoji")+" "+it.getInt("count")})
                    }
                    val r=row().apply{gravity=if(own)Gravity.END else Gravity.START;setPadding(dp(12),dp(4),dp(12),dp(4))}
                    val bubble=col().apply{setPadding(dp(14),dp(11),dp(14),dp(8));background=chatBubble(own)}
                    bubble.addView(txt(content.trim(),16).apply{maxWidth=(resources.displayMetrics.widthPixels*.72).toInt()})
                    bubble.addView(txt((if(!m.isNull("edited"))"изм.  " else "")+SimpleDateFormat("HH:mm",Locale.getDefault()).format(Date(m.getLong("created")*1000)),11,secondary).apply{gravity=Gravity.END})
                    if(file!=null)bubble.addView(small("Открыть файл"){download(mid)})
                    val options=mutableListOf("Копировать","Переслать","Реакция","Закрепить")
                    if(canWrite)options.add("Ответить")
                    if(own)options.add("Редактировать")
                    if(own||chat.owner==uid)options.add("Удалить")
                    if(!own)options.add("Пожаловаться")
                    bubble.setOnLongClickListener{AlertDialog.Builder(this).setItems(options.toTypedArray()){_,i->when(options[i]){
                        "Копировать"->copy(m.optString("text"))
                        "Переслать"->forward(mid)
                        "Реакция"->AlertDialog.Builder(this).setItems(EMOJI.toTypedArray()){_,n->messageAction(chat,mid,"reaction",EMOJI[n]){reload()}}.show()
                        "Закрепить"->messageAction(chat,mid,"pin",""){reload()}
                        "Ответить"->{reply=mid;editing=null;context.text="Ответ: "+m.optString("text");context.visibility=View.VISIBLE;input.requestFocus()}
                        "Редактировать"->{editing=mid;reply=null;input.setText(m.optString("text"));context.text="Редактирование  ×";context.visibility=View.VISIBLE}
                        "Удалить"->AlertDialog.Builder(this).setMessage("Удалить сообщение для всех?").setNegativeButton("Отмена",null).setPositiveButton("Удалить"){_,_->messageAction(chat,mid,"delete",""){older=emptyList();reload()}}.show()
                        "Пожаловаться"->reason("Жалоба"){why->request(done={_:String->toast("Жалоба отправлена")}){Api.request("/reports",t,json("message_id" to mid,"reason" to why))}}
                    }}.show();true}
                    r.addView(bubble);list.addView(r)
                    if(!firstTime&&before==0&&mid !in shownIds)enterMotion(r,fromY=7)
                }
                shownIds=all.map{it.getInt("id")}.toSet()
                scroll.post{if(before==0&&q.isEmpty()&&(firstTime||oldY>=scroll.getChildAt(0).height-scroll.height-dp(180)))scroll.fullScroll(View.FOCUS_DOWN)else if(before==0)scroll.scrollTo(0,oldY)}
            }){JSONObject(Api.request(path,t))}
        }
        fun sendContent(extra:JSONObject=JSONObject(),text:String=input.text.toString().trim()){
            if(!canWrite)return
            val b=chat.target().put("text",text);reply?.let{b.put("reply_to",it)}
            extra.keys().forEach{key->b.put(key,extra.get(key))}
            send.isEnabled=false
            request(done={_:String->send.isEnabled=true;input.text.clear();resetContext();reload()}){try{Api.request("/v3/send",t,b)}finally{main.post{if(screen=="modernThread")send.isEnabled=true}}}
        }
        send.setOnClickListener{
            val text=input.text.toString().trim();if(text.isEmpty())return@setOnClickListener
            val target=editing;if(target!=null){messageAction(chat,target,"edit",text){input.text.clear();resetContext();older=emptyList();reload()}}else sendContent()
        }
        pin.setOnClickListener{pinned?.let{messageAction(chat,it,"unpin",""){reload()}}}
        attach.setOnClickListener{AlertDialog.Builder(this).setItems(arrayOf("Файл / фото / видео","Записать видео","Голосовое сообщение","Стикеры")){_,i->
            when(i){
                0->pickFile{sendContent(it)}
                1->captureVideo{sendContent(it)}
                2->voice{sendContent(it)}
                3->AlertDialog.Builder(this).setItems(EMOJI.toTypedArray()){_,n->sendContent(json("sticker" to EMOJI[n]),"")}.show()
            }
        }.show()}
        watch(input){s->if(s.isNotBlank()&&System.currentTimeMillis()-lastTyping>4000){lastTyping=System.currentTimeMillis();workers.execute{runCatching{Api.request("/v3/typing",t,chat.target())}}}}
        watch(query){older=emptyList();reload()}
        title.addView(small("⋯"){
            val opts=mutableListOf("Поиск")
            if(chat.kind in listOf("direct","group"))opts.addAll(listOf("Аудиозвонок","Видеозвонок"))
            if(chat.kind=="direct")opts.add("Заблокировать")
            if(chat.kind=="group")opts.add("Участники")
            if(chat.kind=="group" || chat.kind=="channel"&&chat.owner!=uid)opts.add("Покинуть")
            AlertDialog.Builder(this).setItems(opts.toTypedArray()){_,i->when(opts[i]){
                "Поиск"->{query.visibility=if(query.visibility==View.VISIBLE)View.GONE else View.VISIBLE;if(query.visibility==View.GONE)query.text.clear()}
                "Аудиозвонок"->startCall(chat,false)
                "Видеозвонок"->startCall(chat,true)
                "Заблокировать"->AlertDialog.Builder(this).setMessage("Заблокировать пользователя?").setNegativeButton("Отмена",null).setPositiveButton("Да"){_,_->request(done={_:String->inbox()}){Api.request("/v3/block",t,json("peer" to chat.peer,"blocked" to true))}}.show()
                "Участники"->request(done={g:ChatGroup->showGroupInfo(g)}){ChatGroup.from(JSONObject(Api.request("/groups/${chat.peer}",t)))}
                "Покинуть"->request(done={_:String->inbox()}){Api.request(if(chat.kind=="channel")"/v3/channels/${chat.peer}/leave" else "/groups/${chat.peer}/leave",t,JSONObject())}
            }}.show()
        })
        reload();onlineRefresh={reload();pollCalls()}
    }
    private fun messageAction(c:ChatRef,mid:Int,action:String,value:String,done:()->Unit){
        val t=a.token?:return;request(done={_:String->done()}){Api.request("/v3/action",t,c.target().put("mid",mid).put("action",action).put("value",value))}
    }
    private fun forward(mid:Int){
        val t=a.token?:return
        request(done={chats:List<ChatRef>->AlertDialog.Builder(a).setTitle("Переслать в").setItems(chats.map{it.title}.toTypedArray()){_,i->request(done={_:String->a.toast("Переслано")}){Api.request("/v3/send",t,chats[i].target().put("forward",mid))}}.show()}){JSONArray(Api.request("/v3/inbox",t)).objects().map{ChatRef.from(it)}.filter{it.state=="active"}}
    }
    fun channels():Unit=with(a){
        val t=token?:return;setup("channels","Каналы");root.background=glass()
        val q=edit("Название канала");root.addView(q)
        root.addView(action("Создать канал"){textDialog("Название канала"){name->request(done={c:ChatRef->thread(c)}){ChatRef.from(JSONObject(Api.request("/v3/channels",t,json("title" to name))))}}})
        val (_,list)=scroller(root)
        fun load(){val s=q.text.toString();request(done={rows:List<JSONObject>->list.removeAllViews();rows.forEach{c->item(list,c.getString("title"),if(c.optInt("joined")==1)"Открыть" else "Вступить","◉"){request(done={_:String->thread(ChatRef("channel",c.getInt("id"),c.getString("title"),"Канал",owner=c.getInt("owner")))}){Api.request("/v3/channels/${c.getInt("id")}/join",t,JSONObject())}}}}){JSONArray(Api.request("/v3/channels?q="+URLEncoder.encode(s,"UTF-8"),t)).objects()}}
        root.addView(small("Найти"){load()},2);load()
    }
    fun privacy():Unit=with(a){
        val t=token?:return;setup("chatPrivacy","Конфиденциальность");val (_,list)=scroller(root)
        request(done={j:JSONObject->
            val online=Switch(this).apply{text="Показывать онлайн";isChecked=j.optBoolean("show_online");setTextColor(Color.WHITE)}
            val dm=Switch(this).apply{text="Принимать личные сообщения";isChecked=j.optBoolean("allow_dm");setTextColor(Color.WHITE)}
            list.addView(online);list.addView(dm);list.addView(action("Сохранить"){val b=json("show_online" to online.isChecked,"allow_dm" to dm.isChecked);request(done={_:String->toast("Сохранено")}){Api.request("/v3/privacy",t,b)}})
            if(!j.optBoolean("has_email"))list.addView(action("Привязать почту"){auth("bind")}) else center(list,"Почта подтверждена")
            list.addView(action("Включить уведомления"){enablePush()})
            list.addView(txt("Заблокированные",18,Color.WHITE,true))
            j.getJSONArray("blocked").objects().forEach{p->item(list,p.getString("name"),"Разблокировать","×"){request(done={_:String->privacy()}){Api.request("/v3/block",t,json("peer" to p.getInt("id"),"blocked" to false))}}}
        }){JSONObject(Api.request("/v3/privacy",t))}
    }
    fun auth(purpose:String):Unit=with(a){
        setup("auth",when(purpose){"login"->"Вход";"register"->"Регистрация";"bind"->"Привязать почту";else->"Восстановление пароля"})
        val (_,list)=scroller(root);list.setPadding(dp(20),dp(12),dp(20),dp(20))
        val intro=col().apply{gravity=Gravity.CENTER_HORIZONTAL;background=glassPanel(26);setPadding(dp(18),dp(20),dp(18),dp(20))}
        intro.addView(GlassIcon(this,"profile",accent),LinearLayout.LayoutParams(dp(44),dp(44)))
        space(intro,12)
        intro.addView(txt(if(purpose=="login")"Класс+" else "Электронная почта",23,Color.WHITE,true))
        space(intro,6)
        intro.addView(txt(if(purpose=="login")"Войдите в свой аккаунт" else "Подтвердите адрес шестизначным кодом",14,secondary).apply{gravity=Gravity.CENTER})
        list.addView(intro,LinearLayout.LayoutParams(-1,-2));space(list,20)
        val email=edit("Электронная почта").apply{inputType=android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS}
        val code=edit("Код из письма").apply{inputType=android.text.InputType.TYPE_CLASS_NUMBER}
        val login=edit("@логин");val name=edit("Имя");val pass=edit("Пароль").apply{inputType=android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD}
        if(purpose=="login"){
            list.addView(login);space(list);list.addView(pass);space(list)
            list.addView(action("Войти"){val b=json("login" to login.text.toString().trim(),"password" to pass.text.toString());request(done={j:JSONObject->acceptLogin(j)}){JSONObject(Api.request("/login",body=b))}})
            list.addView(small("Регистрация по почте"){auth("register")});list.addView(small("Забыли пароль?"){auth("reset")})
        }else{
            list.addView(email);space(list);val credentials=col().apply{visibility=View.GONE}
            list.addView(action("Отправить код"){val b=json("email" to email.text.toString(),"purpose" to purpose);request(done={_:String->credentials.visibility=View.VISIBLE;toast("Если адрес доступен, код отправлен")}){Api.request("/v3/email/code",if(purpose=="bind")token else null,b)}})
            credentials.addView(code);space(credentials)
            if(purpose=="register"){credentials.addView(name);space(credentials);credentials.addView(login);space(credentials)}
            if(purpose!="bind"){credentials.addView(pass);space(credentials)}
            credentials.addView(action("Подтвердить"){
                val b=json("email" to email.text.toString(),"purpose" to purpose,"code" to code.text.toString(),"name" to name.text.toString(),"login" to login.text.toString(),"password" to pass.text.toString())
                request(done={j:JSONObject->if(purpose=="register")acceptLogin(j)else if(purpose=="bind")privacy()else auth("login")}){JSONObject(Api.request("/v3/email/verify",if(purpose=="bind")token else null,b))}
            });list.addView(credentials)
        }
    }
    private fun sms(){
        textDialog("Номер телефона"){number->if(number.isNotBlank())textDialog("Текст SMS"){body->
            runCatching{a.startActivity(Intent(Intent.ACTION_SENDTO,Uri.fromParts("smsto",number,null)).putExtra("sms_body",body))}.onFailure{a.alert("На устройстве нет приложения SMS.")}
        }}
    }
    private fun pickFile(send:(JSONObject)->Unit){
        externalEpoch=a.epoch;sendExternal=send
        runCatching{a.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply{type="*/*";addCategory(Intent.CATEGORY_OPENABLE)},801)}.onFailure{a.alert("Не удалось открыть файлы")}
    }
    private fun captureVideo(send:(JSONObject)->Unit){
        externalEpoch=a.epoch;sendExternal=send
        requirePermissions(arrayOf(Manifest.permission.CAMERA,Manifest.permission.RECORD_AUDIO)){
            runCatching{a.startActivityForResult(Intent(MediaStore.ACTION_VIDEO_CAPTURE).putExtra(MediaStore.EXTRA_DURATION_LIMIT,20).putExtra(MediaStore.EXTRA_SIZE_LIMIT,8L*1024*1024),802)}.onFailure{a.alert("Камера недоступна")}
        }
    }
    private fun readUri(uri:Uri):JSONObject{
        val cr=a.contentResolver;val name=cr.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use{if(it.moveToFirst())it.getString(0)else null}?:"file"
        val bytes=cr.openInputStream(uri)?.use{input->val out=java.io.ByteArrayOutputStream();val buffer=ByteArray(32768);while(true){val n=input.read(buffer);if(n<0)break;if(out.size()+n>8*1024*1024)throw Exception("Максимум 8 МБ.");out.write(buffer,0,n)};out.toByteArray()}?:throw Exception("Файл недоступен.")
        if(bytes.isEmpty()||bytes.size>8*1024*1024)throw Exception("Максимум 8 МБ.")
        return json("file_name" to name,"mime" to (cr.getType(uri)?:"application/octet-stream"),"content" to android.util.Base64.encodeToString(bytes,android.util.Base64.NO_WRAP))
    }
    fun activityResult(code:Int,result:Int,data:Intent?){
        if(result!=Activity.RESULT_OK)return
        if(code==801||code==802){
            if(a.epoch!=externalEpoch)return
            val uri=data?.data?:return;val send=sendExternal?:return
            request(done=send){readUri(uri)}
        }else if(code==803){val bytes=pendingSave;pendingSave=null;val uri=data?.data?:return;if(bytes!=null)request(done={_:Unit->a.toast("Файл сохранён")}){a.contentResolver.openOutputStream(uri)?.use{it.write(bytes)};Unit}}
    }
    private fun download(mid:Int){
        val t=a.token?:return
        request(done={j:JSONObject->
            val bytes=android.util.Base64.decode(j.getString("content"),android.util.Base64.DEFAULT);val mime=j.getString("mime");val name=j.getString("name")
            val file=File(a.cacheDir,"chat-"+System.nanoTime()+"-"+File(name).name)
            file.writeBytes(bytes)
            val layout=a.col()
            if(mime.startsWith("image/")){val opts=android.graphics.BitmapFactory.Options().apply{inJustDecodeBounds=true};android.graphics.BitmapFactory.decodeFile(file.path,opts);val sample=(maxOf(opts.outWidth,opts.outHeight)/1500).coerceAtLeast(1);val bitmap=android.graphics.BitmapFactory.decodeFile(file.path,android.graphics.BitmapFactory.Options().apply{inSampleSize=sample});layout.addView(ImageView(a).apply{setImageBitmap(bitmap);adjustViewBounds=true},LinearLayout.LayoutParams(-1,a.dp(260)))}
            var player:android.media.MediaPlayer?=null
            var video:VideoView?=null
            if(mime.startsWith("audio/")){layout.addView(a.action("Воспроизвести"){runCatching{player?.release();player=android.media.MediaPlayer().apply{setDataSource(file.path);prepare();start()}}.onFailure{a.alert("Формат аудио не поддерживается")}})}
            if(mime.startsWith("video/")){video=VideoView(a).apply{setVideoPath(file.path);setMediaController(MediaController(a));setOnPreparedListener{start()}};layout.addView(video,LinearLayout.LayoutParams(-1,a.dp(280)))}
            AlertDialog.Builder(a).setTitle(name).setView(layout).setNegativeButton("Закрыть",null).setPositiveButton("Сохранить"){_,_->pendingSave=bytes;a.startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply{type=mime;putExtra(Intent.EXTRA_TITLE,name);addCategory(Intent.CATEGORY_OPENABLE)},803)}.create().apply{setOnDismissListener{player?.release();video?.stopPlayback();file.delete()};show()}
        }){JSONObject(Api.request("/v3/file/$mid",t))}
    }
    private fun voice(send:(JSONObject)->Unit){
        requirePermissions(arrayOf(Manifest.permission.RECORD_AUDIO)){
            if(recording!=null)return@requirePermissions
            val f=File(a.cacheDir,"voice-"+System.nanoTime()+".m4a")
            try{
                val r=if(Build.VERSION.SDK_INT>=31)MediaRecorder(a)else MediaRecorder()
                r.setAudioSource(MediaRecorder.AudioSource.MIC);r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);r.setAudioEncodingBitRate(48000);r.setAudioSamplingRate(22050);r.setOutputFile(f.path);r.setMaxDuration(300000);r.prepare();r.start();recording=r;recordingFile=f
                AlertDialog.Builder(a).setTitle("Запись голоса").setMessage("Микрофон включён. До 5 минут.").setNegativeButton("Отмена"){_,_->stopRecording()}.setPositiveButton("Отправить"){_,_->
                    val recorder=recording;recording=null;recordingFile=null
                    runCatching{recorder?.stop();recorder?.release();val bytes=f.readBytes();f.delete();if(bytes.isEmpty()||bytes.size>8*1024*1024)throw Exception("Запись слишком большая или пустая.");send(json("file_name" to f.name,"mime" to "audio/mp4","content" to android.util.Base64.encodeToString(bytes,android.util.Base64.NO_WRAP)))}.onFailure{recorder?.release();f.delete();a.alert(it.message?:"Ошибка записи")}
                }.setOnCancelListener{stopRecording()}.show()
            }catch(e:Exception){stopRecording();f.delete();a.alert(e.message?:"Не удалось начать запись")}
        }
    }
    fun stopRecording(){runCatching{recording?.stop()};runCatching{recording?.release()};recording=null;recordingFile?.delete();recordingFile=null}
    private fun requirePermissions(perms:Array<String>,done:()->Unit){
        val missing=perms.filter{a.checkSelfPermission(it)!=PackageManager.PERMISSION_GRANTED}
        if(missing.isEmpty())done()else{permissionAction=done;a.requestPermissions(missing.toTypedArray(),804)}
    }
    fun permissionResult(code:Int,results:IntArray){if(code==804){val f=permissionAction;permissionAction=null;if(results.isNotEmpty()&&results.all{it==PackageManager.PERMISSION_GRANTED})f?.invoke()else a.alert("Разрешение не предоставлено.")}}
    private fun startCall(c:ChatRef,video:Boolean){
        val t=a.token?:return
        requirePermissions(if(video)arrayOf(Manifest.permission.CAMERA,Manifest.permission.RECORD_AUDIO)else arrayOf(Manifest.permission.RECORD_AUDIO)){
            request(done={j:JSONObject->openCall(j)}){JSONObject(Api.request("/v3/calls",t,c.target().put("video",video)))}
        }
    }
    private fun openCall(j:JSONObject){a.startActivity(Intent(a,CallActivity::class.java).putExtra("ticket",j.toString()))}
    private fun pollCalls(){
        if(incomingDialog)return
        val t=a.token?:return
        request(quiet=true,done={rows:List<JSONObject>->val c=rows.firstOrNull()?:return@request;if(incomingDialog)return@request;incomingDialog=true
            val id=c.getString("id");val video=c.optInt("video")==1
            AlertDialog.Builder(a).setTitle("Входящий звонок").setMessage(c.getString("caller_name")).setCancelable(false).setNegativeButton("Отклонить"){_,_->incomingDialog=false;request(quiet=true,done={_:String->}){Api.request("/v3/calls/$id/respond",t,json("accept" to false))}}.setPositiveButton("Принять"){_,_->
                incomingDialog=false;requirePermissions(if(video)arrayOf(Manifest.permission.CAMERA,Manifest.permission.RECORD_AUDIO)else arrayOf(Manifest.permission.RECORD_AUDIO)){request(done={j:JSONObject->openCall(j)}){JSONObject(Api.request("/v3/calls/$id/respond",t,json("accept" to true)))}}
            }.show()
        }){JSONArray(Api.request("/v3/calls/incoming",t)).objects()}
    }
    private fun enablePush(){
        val t=a.token?:return
        val run={registerFirebase(a,t)}
        if(Build.VERSION.SDK_INT>=33)requirePermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),run)else run()
    }
}
