package app.classplus.nativeapp

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.*
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity:Activity() {
    internal val bg=GlassPalette.base; internal val panel=GlassPalette.panel
    internal val accent=GlassPalette.accent; internal val secondary=GlassPalette.muted
    internal val main=Handler(Looper.getMainLooper()); internal val workers=Executors.newFixedThreadPool(3)
    private val aiWorker=Executors.newSingleThreadExecutor()
    private lateinit var storage:SessionStorage;private lateinit var ai:LocalAI
    internal lateinit var progress:LocalProgress
    internal var onlineRefresh:(()->Unit)?=null
    internal var token:String?=null;internal var me:Person?=null
    internal lateinit var root:LinearLayout; internal var screen="";internal var epoch=0
    internal val modern by lazy { ModernChats(this) }
    private var paused=false; internal var activeLoad=false;private var aiBusy=false;private var aiStopped=false;private var consent=false
    private var aiLines=mutableListOf<AILine>()
    private var choice=ModelChoice.STRONG
    private var inbox=emptyList<Person>();private var last=emptyMap<Int,Msg>();private var peer:Person?=null
    private var groupList=emptyList<ChatGroup>();private var groupError="";private var inboxFilter="Все"
    private val poll=object:Runnable{override fun run(){if(aiBusy&&!aiStopped&&ai.device().hot){stopAI();toast("ИИ остановлен: телефон перегрет.")};if(!paused&&!activeLoad){if(screen=="thread")refreshThread();onlineRefresh?.invoke()};main.postDelayed(this,4000)}}
    private var threadList:LinearLayout?=null;private var threadScroll:ScrollView?=null;private var lastMessage:Int?=null
    private var inboxList:LinearLayout?=null;private var inboxQuery:EditText?=null
    private var aiList:LinearLayout?=null;private var aiScroll:ScrollView?=null;private var aiStatus:TextView?=null;private var aiSend:Button?=null
    internal fun dp(v:Int)=(v*resources.displayMetrics.density).toInt()
    internal fun rounded(color:Int,r:Int=16)=GradientDrawable().apply{setColor(color);cornerRadius=dp(r).toFloat()}
    internal fun col()=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL}
    internal fun row()=LinearLayout(this).apply{orientation=LinearLayout.HORIZONTAL;gravity=Gravity.CENTER_VERTICAL}
    internal fun txt(s:String,size:Int=16,color:Int=Color.WHITE,bold:Boolean=false)=TextView(this).apply{text=s;textSize=size.toFloat();setTextColor(color);if(bold)setTypeface(null,Typeface.BOLD)}
    internal fun action(s:String,run:()->Unit)=Button(this).apply{text=s;isAllCaps=false;setTextColor(Color.WHITE);background=glassPrimary();textSize=15f;minHeight=dp(48);setPadding(dp(12),dp(5),dp(12),dp(5));setOnClickListener{run()}}
    internal fun small(s:String,run:()->Unit)=TextView(this).apply{text=s;textSize=16f;setTextColor(accent);gravity=Gravity.CENTER;setPadding(dp(12),dp(13),dp(12),dp(13));setOnClickListener{run()};isClickable=true;isFocusable=true}
    internal fun edit(hint:String)=EditText(this).apply{this.hint=hint;setTextColor(Color.WHITE);setHintTextColor(secondary);textSize=16f;background=glassPanel(17);setPadding(dp(14),dp(10),dp(14),dp(10));minHeight=dp(48)}
    internal fun space(parent:LinearLayout,h:Int=12){parent.addView(View(this),LinearLayout.LayoutParams(1,dp(h)))}
    internal fun weight()=LinearLayout.LayoutParams(-1,0,1f)
    internal fun alert(s:String){if(!isFinishing) AlertDialog.Builder(this).setMessage(s).setPositiveButton("ОК",null).show()}
    internal fun toast(s:String){Toast.makeText(this,s,Toast.LENGTH_SHORT).show()}
    internal fun setup(name:String,title:String,back:Boolean=true):LinearLayout {
        screen=name;epoch++;activeLoad=false;onlineRefresh=null
        root=col().apply{background=glassBackdrop()}
        setContentView(root)
        val bar=row().apply{setPadding(dp(16),dp(4),dp(12),dp(4))}
        if(back)bar.addView(small("‹"){onBackPressed()})
        bar.addView(txt(title,if(name=="modernThread")19 else 28,Color.WHITE,true).apply{gravity=Gravity.CENTER_VERTICAL;maxLines=1;ellipsize=android.text.TextUtils.TruncateAt.END},LinearLayout.LayoutParams(0,dp(54),1f).apply{gravity=Gravity.CENTER_VERTICAL})
        root.addView(bar)
        return bar
    }
    internal fun scroller(parent:LinearLayout):Pair<ScrollView,LinearLayout> {
        val scroll=ScrollView(this).apply{isFillViewport=false;isVerticalScrollBarEnabled=false;clipToPadding=false}
        val list=col();scroll.addView(list)
        parent.addView(scroll,weight());return Pair(scroll,list)
    }
    internal fun center(list:LinearLayout,s:String){list.addView(txt(s,16,secondary).apply{gravity=Gravity.CENTER;setPadding(dp(20),dp(40),dp(20),dp(20))})}
    internal fun item(parent:LinearLayout,name:String,subtitle:String,icon:String,photo:String?=null,run:()->Unit) {
        val r=row().apply{background=glassPanel();setPadding(dp(13),dp(12),dp(13),dp(12));setOnClickListener{run()};isClickable=true;isFocusable=true}
        val image=decodeAvatar(photo)
        val iconView=if(image!=null) ImageView(this).apply{setImageBitmap(image);scaleType=ImageView.ScaleType.CENTER_CROP;background=rounded(panel,17);clipToOutline=true} else txt(icon,22,accent,true).apply{background=glassPanel(14,true);gravity=Gravity.CENTER}
        r.addView(iconView,LinearLayout.LayoutParams(dp(50),dp(50)))
        val c=col().apply{setPadding(dp(13),0,0,0)}
        c.addView(txt(name,17,Color.WHITE,true));c.addView(txt(subtitle,14,secondary).apply{maxLines=1;ellipsize=android.text.TextUtils.TruncateAt.END})
        r.addView(c,LinearLayout.LayoutParams(0,-2,1f));r.addView(txt("›",24,secondary));parent.addView(r,LinearLayout.LayoutParams(-1,-2).apply{setMargins(dp(12),dp(4),dp(12),dp(4))})
    }
    internal fun <T> work(onDone:(T)->Unit, block:()->T) {
        val e=epoch
        workers.execute{
            try{val r=block();main.post{if(epoch==e&&!isFinishing)onDone(r)}}
            catch(t:Throwable){main.post{if(epoch==e&&!isFinishing){activeLoad=false
                if(t is ApiError && t.status==401&& screen!="auth"){storage.clear();token=null;me=null;progress.select(null);showInbox()}
                alert(t.message?:"Ошибка соединения")
            }}}
        }
    }
    override fun onCreate(state:Bundle?){super.onCreate(state);preparePushChannel(this);storage=SessionStorage(this);progress=LocalProgress(this);ai=LocalAI(this);choice=ai.preferredChoice();token=storage.read();if(token==null)progress.select(null);showInbox();main.post(poll)
        token?.let{t->workers.execute {
            try {
                val p=Person.from(JSONObject(Api.request("/me",t)))
                main.post { if(token==t&&!isFinishing){me=p;progress.select(p.login);registerFirebase(this,t,false);if(screen=="inbox")showInbox()else if(screen=="profile")showProfile()} }
            }catch(err:Throwable){
                main.post {if(token==t&&!isFinishing){if(err is ApiError&&err.status==401){storage.clear();token=null;me=null;progress.select(null);if(screen=="inbox")showInbox()else if(screen=="profile")showProfile()}else toast("Сервер пока недоступен. Локальные разделы работают.")}}
            }
        }}
    }
    @Deprecated("Photo picker activity result")
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:android.content.Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode==AVATAR_REQUEST && resultCode==RESULT_OK) data?.data?.let{processAvatar(it)}
        modern.activityResult(requestCode,resultCode,data)
    }
    override fun onRequestPermissionsResult(code:Int,permissions:Array<String>,results:IntArray){super.onRequestPermissionsResult(code,permissions,results);modern.permissionResult(code,results)}
    override fun onResume(){super.onResume();paused=false}
    override fun onPause(){super.onPause();paused=true;if(aiBusy)stopAI();modern.stopRecording()}
    override fun onTrimMemory(level:Int){super.onTrimMemory(level);if(level>=android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW&&aiBusy)stopAI()}
    override fun onDestroy(){main.removeCallbacksAndMessages(null);if(aiBusy)ai.cancel();workers.shutdownNow();aiWorker.shutdown();super.onDestroy()}
    @Deprecated("Native navigation")
    override fun onBackPressed(){when(screen){"inbox"->super.onBackPressed();"ai"->if(aiBusy){stopAI()}else showInbox();"staff","settings","achievements"->showProfile();"board","quiz","onlineGames","memory","tiles","snake","rps","mines","fifteen","four","guess"->showGames();"onlineBoard"->showOnlineGames();"notes","formulas"->showSchool();"school"->showProfile();"newGroup","group","groupInfo","groupInvite"->showInbox();else->showInbox()}}
    internal fun showInbox(){modern.inbox()}
    private fun legacyInbox(){
        val bar=setup("inbox","Чаты",false)
        if(me!=null)bar.addView(small("+"){AlertDialog.Builder(this).setItems(arrayOf("Личное сообщение","Создать группу")){_,i->if(i==0)showPeople()else showCreateGroup()}.show()})
        val q=edit("Поиск по чатам");inboxQuery=q
        if(me!=null){
            root.addView(q,LinearLayout.LayoutParams(-1,-2).apply{setMargins(dp(15),0,dp(15),dp(10))})
            val filters=row()
            for(f in listOf("Все","Личные","Группы")){
                val b=small(f){inboxFilter=f;renderInbox();for(i in 0 until filters.childCount){(filters.getChildAt(i) as TextView).setTextColor(if((filters.getChildAt(i) as TextView).text==f)accent else secondary)}}
                b.setTextColor(if(f==inboxFilter)accent else secondary);filters.addView(b,LinearLayout.LayoutParams(0,-2,1f))
            }
            root.addView(filters)
        }
        val (_,list)=scroller(root);inboxList=list
        q.addTextChangedListener(object:android.text.TextWatcher{override fun beforeTextChanged(s:CharSequence?,start:Int,count:Int,after:Int){};override fun onTextChanged(s:CharSequence?,start:Int,before:Int,count:Int){renderInbox()};override fun afterTextChanged(s:android.text.Editable?){}})
        renderInbox();tabs("inbox")
        if(me!=null){refreshInbox();onlineRefresh={refreshInbox()}}
    }
    private fun renderInbox(){
        val list=inboxList?:return;if(screen!="inbox")return;list.removeAllViews()
        val q=inboxQuery?.text.toString().trim()
        if(me==null){center(list,"Войдите для переписки");list.addView(action("Войти"){showAuth()});return}
        var count=0
        if(inboxFilter!="Личные"){
            if(groupError.isNotEmpty())list.addView(txt(groupError,14,secondary).apply{setPadding(dp(16),dp(8),dp(16),dp(8))})
            val groups=groupList.filter{q.isEmpty()||it.title.contains(q,true)||it.lastText.contains(q,true)}
            if(groups.isNotEmpty())list.addView(txt("Группы",14,secondary,true).apply{setPadding(dp(16),dp(8),dp(16),0)})
            groups.forEach{g->item(list,g.title,if(g.state=="pending")"Приглашение от "+g.ownerName else g.lastText.ifEmpty{"${g.memberCount} участников"},"◎"){showGroup(g)};count++}
        }
        if(inboxFilter!="Группы"){
            val dialogs=inbox.filter{last.containsKey(it.id)&&(q.isEmpty()||it.name.contains(q,true)||it.login.contains(q,true)||last[it.id]!!.text.contains(q,true))}.sortedByDescending{last[it.id]!!.created}
            if(dialogs.isNotEmpty())list.addView(txt("Личные",14,secondary,true).apply{setPadding(dp(16),dp(8),dp(16),0)})
            dialogs.forEach{p->item(list,p.name,last[p.id]!!.text,p.name.take(1).uppercase(),p.avatar){showThread(p)};count++}
        }
        if(count==0)center(list,if(activeLoad)"Загрузка…" else "Пока нет чатов. Нажмите +.")
    }
    private fun refreshInbox(){
        val t=token?:return;if(activeLoad)return;activeLoad=true
        val e=epoch
        workers.execute{
            try {
                val r=loadInbox(t)
                main.post {if(epoch==e&&token==t&&!isFinishing){activeLoad=false;inbox=r.people;last=r.latest;groupList=r.groups;groupError=r.groupError;renderInbox()}}
            } catch(err:Throwable){main.post{if(epoch==e&&!isFinishing){activeLoad=false;groupError=err.message?:"Ошибка соединения";renderInbox()}}}
        }
    }
    internal fun showAuth(register:Boolean=false){modern.auth(if(register)"register" else "login")}
    internal fun acceptLogin(j:JSONObject){storage.save(j.getString("token"));token=j.getString("token");me=Person.from(j.getJSONObject("user"));progress.select(me?.login);showInbox();token?.let{registerFirebase(this,it,false)}}
    internal fun clearLogin(){storage.clear();token=null;me=null;progress.select(null);showInbox()}
    private fun legacyAuth(register:Boolean=false){
        setup("auth",if(register)"Регистрация" else "Вход")
        val (_,c)=scroller(root);c.setPadding(dp(20),dp(10),dp(20),dp(16))
        val name=edit("Имя");val login=edit("Логин");val pass=edit("Пароль").apply{inputType=InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD}
        if(register){c.addView(name);space(c)}
        c.addView(login);space(c);c.addView(pass);space(c,20)
        lateinit var submit:Button
        submit=action(if(register)"Создать аккаунт" else "Войти"){
            if(activeLoad)return@action
            val l=login.text.toString().trim();val p=pass.text.toString();val n=name.text.toString().trim()
            if(l.isEmpty()||p.isEmpty()||(register&&n.length<2)){alert("Заполните все поля.");return@action}
            activeLoad=true
            val body=if(register)json("login" to l,"password" to p,"name" to n)else json("login" to l,"password" to p)
            work({j:JSONObject->activeLoad=false;token=j.getString("token");me=Person.from(j.getJSONObject("user"));progress.select(me?.login);inbox=emptyList();last=emptyMap();groupList=emptyList();groupError="";showInbox();token?.let{registerFirebase(this,it,false)}}){
                JSONObject(Api.request(if(register)"/register" else "/login",body=body)).also{storage.save(it.getString("token"))}
            }
        };c.addView(submit);space(c);c.addView(small(if(register)"У меня есть аккаунт" else "Создать аккаунт"){showAuth(!register)})
    }
    internal fun showPeople(){
        setup("people","Новый чат")
        val q=edit("Поиск по логину");root.addView(q,LinearLayout.LayoutParams(-1,-2).apply{setMargins(dp(15),0,dp(15),0)})
        val (_,list)=scroller(root)
        var version=0
        fun find(){
            val t=token?:return;val query=q.text.toString().trim();val v=++version
            work({p:List<Person>->if(v==version){list.removeAllViews();p.forEach{person->item(list,person.name,"@"+person.login,person.name.take(1).uppercase(),person.avatar){showThread(person)}};if(p.isEmpty())center(list,"Пользователи не найдены")}}){Api.people(t,query)}
        }
        q.addTextChangedListener(object:android.text.TextWatcher{override fun beforeTextChanged(s:CharSequence?,start:Int,count:Int,after:Int){};override fun onTextChanged(s:CharSequence?,start:Int,before:Int,count:Int){};override fun afterTextChanged(s:android.text.Editable?){find()}})
        find()
    }
    internal fun composer(parent:LinearLayout,send:(String,EditText)->Unit):Button {
        val r=row().apply{setPadding(dp(9),dp(7),dp(9),dp(7));background=glassPanel(24)}
        val input=edit("Сообщение").apply{maxLines=5;inputType=InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE;background=glassPanel(19)}
        r.addView(input,LinearLayout.LayoutParams(0,-2,1f))
        val b=action("↑"){val s=input.text.toString().trim();if(s.isNotEmpty())send(s,input)}
        r.addView(b,LinearLayout.LayoutParams(dp(49),dp(48)).apply{leftMargin=dp(8)});parent.addView(r);return b
    }
    internal fun bubble(list:LinearLayout,text:String,own:Boolean,time:String="",hold:(()->Unit)?=null){
        val r=row().apply{gravity=if(own)Gravity.END else Gravity.START;setPadding(dp(13),dp(4),dp(13),dp(4))}
        val b=col().apply{background=glassPanel(19,own);setPadding(dp(13),dp(9),dp(13),dp(7))}
        b.addView(txt(text,16).apply{maxWidth=(resources.displayMetrics.widthPixels*.72).toInt()})
        if(time.isNotEmpty())b.addView(txt(time,11,secondary).apply{gravity=Gravity.END})
        if(hold!=null)b.setOnLongClickListener{hold();true}
        r.addView(b,LinearLayout.LayoutParams(-2,-2));list.addView(r)
    }
    internal fun copy(s:String){(getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Класс+",s));toast("Скопировано")}
    private fun showThread(p:Person){modern.thread(ChatRef("direct",p.id,p.name,"@"+p.login,p.avatar))}
    private fun legacyThread(p:Person){
        peer=p;lastMessage=null;setup("thread",p.name)
        val (scroll,list)=scroller(root);threadScroll=scroll;threadList=list
        var sending=false
        composer(root){text,input->
            if(!sending&&text.length<=1500){
                val t=token?:return@composer;sending=true
                val e=epoch
                workers.execute{try{Api.request("/messages",t,json("recipient" to p.id,"text" to text));main.post{if(epoch==e){sending=false;if(input.text.toString().trim()==text)input.text.clear();refreshThread()}}}
                    catch(err:Throwable){main.post{if(epoch==e){sending=false;alert(err.message?:"Ошибка отправки")}}}}
            }else if(text.length>1500)alert("Не более 1500 символов.")
        }
        refreshThread()
    }
    private fun refreshThread(){
        val p=peer?:return;val t=token?:return;if(activeLoad||screen!="thread")return;activeLoad=true
        work({messages:List<Msg>->activeLoad=false;val list=threadList?:return@work
            if(lastMessage==messages.lastOrNull()?.id&&list.childCount>0)return@work
            lastMessage=messages.lastOrNull()?.id;list.removeAllViews()
            if(messages.isEmpty())center(list,"Начните разговор")
            messages.forEach{m->bubble(list,m.text,m.sender==me?.id,SimpleDateFormat("HH:mm",Locale.getDefault()).format(Date(m.created*1000))){
                val options=if(m.sender==me?.id)arrayOf("Копировать")else arrayOf("Копировать","Пожаловаться")
                AlertDialog.Builder(this).setItems(options){_,i->if(i==0)copy(m.text)else reason("Жалоба"){why->work({_:String->toast("Жалоба отправлена")}){Api.request("/reports",t,json("message_id" to m.id,"reason" to why))}}}.show()
            }}
            threadScroll?.post{threadScroll?.fullScroll(View.FOCUS_DOWN)}
        }){Api.messages(t,p.id)}
    }
    internal fun reason(title:String,send:(String)->Unit){
        val field=edit("Причина")
        AlertDialog.Builder(this).setTitle(title).setView(field).setNegativeButton("Отмена",null).setPositiveButton("Подтвердить"){_,_->if(field.text.toString().trim().length>=3)send(field.text.toString().trim())else toast("Укажите причину")}.show()
    }
    internal fun showProfile(){
        setup("profile","Профиль",false);val (_,list)=scroller(root)
        renderProgressProfile(list)
        val p=me
        if(p==null)item(list,"Войти","Онлайн-аккаунт","→"){showAuth()}
        else {
            center(list,p.name+" · @"+p.login+"\n"+when(p.role){"owner"->"Владелец";"moderator"->"Модератор";else->"Участник"})
            item(list,"Ограничения и апелляции","","!"){showStaff("sanctions")}
            if(p.role=="owner"||p.role=="moderator")item(list,"Жалобы","","!"){showStaff("reports")}
            if(p.role=="owner"){item(list,"Апелляции пользователей","","!"){showStaff("appeals")};item(list,"Журнал действий","","≡"){showStaff("audit")};item(list,"Роли пользователей","","♟"){showStaff("roles")}}
            item(list,"Выйти","","→"){val old=token;token=null;me=null;storage.clear();progress.select(null);inbox=emptyList();last=emptyMap();groupList=emptyList();groupError="";showInbox();workers.execute{runCatching{if(old!=null)Api.request("/logout",old,JSONObject())}}}
        }
        tabs("profile")
    }
    private var previousDockTab=-1
    internal fun tabs(selected:String){
        val dock=FrameLayout(this).apply{background=dockGlass();elevation=dp(12).toFloat();clipChildren=false;clipToPadding=false}
        val indicator=View(this).apply{background=dockGlass(true);importantForAccessibility=View.IMPORTANT_FOR_ACCESSIBILITY_NO}
        val bar=row().apply{setPadding(dp(6),dp(6),dp(6),dp(6))}
        dock.addView(indicator,FrameLayout.LayoutParams(0,dp(56)))
        dock.addView(bar,FrameLayout.LayoutParams(-1,-2))
        val names=listOf("inbox" to "Чаты","ai" to "Помощник","games" to "Игры","world" to "Мир","profile" to "Профиль")
        val dockSelection=if(selected=="school")"profile" else selected
        val selectedIndex=names.indexOfFirst{it.first==dockSelection}
        val oldIndex=previousDockTab
        previousDockTab=selectedIndex
        for((key,label) in names){
            val active=key==dockSelection;val tint=if(active)accent else secondary
            val button=col().apply{
                gravity=Gravity.CENTER;isClickable=true;isFocusable=true;isSelected=active
                contentDescription=label
                setOnClickListener{
                    if(screen!=key){
                        if(aiBusy){toast("Сначала остановите помощника.")}
                        else when(key){"inbox"->showInbox();"ai"->showAI();"games"->showGames();"world"->showWorld();"school"->showSchool();else->showProfile()}
                    }
                }
            }
            pressMotion(button)
            button.addView(GlassIcon(this,key,tint),LinearLayout.LayoutParams(dp(24),dp(24)))
            button.addView(txt(label,10,tint,active).apply{gravity=Gravity.CENTER;maxLines=1;includeFontPadding=false},LinearLayout.LayoutParams(-1,dp(17)))
            bar.addView(button,LinearLayout.LayoutParams(0,dp(56),1f).apply{setMargins(dp(1),0,dp(1),0)})
        }
        root.addView(dock,LinearLayout.LayoutParams(-1,-2).apply{setMargins(dp(15),dp(7),dp(15),dp(9))})
        bar.post{
            if(selectedIndex>=0 && bar.isAttachedToWindow){
                val target=bar.getChildAt(selectedIndex)
                indicator.layoutParams=FrameLayout.LayoutParams(target.width,target.height).apply{topMargin=target.top}
                val finish=target.left.toFloat()
                indicator.translationX=if(oldIndex in names.indices)bar.getChildAt(oldIndex).left.toFloat() else finish
                if(android.animation.ValueAnimator.areAnimatorsEnabled())indicator.animate().translationX(finish).setDuration(340).setInterpolator(android.view.animation.DecelerateInterpolator(1.7f)).start() else indicator.translationX=finish
            }
        }
    }
    internal fun showStaff(mode:String){
        val t=token?:return;setup("staff",when(mode){"reports"->"Жалобы";"appeals"->"Апелляции";"roles"->"Роли";"audit"->"Журнал";else->"Ограничения"})
        val (_,list)=scroller(root);val path=when(mode){"reports"->"/moderation/reports";"appeals"->"/moderation/appeals";"roles"->"/people";"audit"->"/owner/audit";else->"/sanctions"}
        fun send(p:String,body:JSONObject){work({_:String->showStaff(mode)}){Api.request(p,t,body)}}
        work({rows:List<JSONObject>->
            if(rows.isEmpty())center(list,"Нет записей")
            rows.forEach{j->
                val id=j.optInt("id")
                val card=col().apply{setPadding(dp(16),dp(14),dp(16),dp(14))}
                card.addView(txt(when(mode){"roles"->j.optString("name")+" · "+j.optString("role");"audit"->j.optString("action")+" · "+j.optString("login");else->j.optString("text")},17,Color.WHITE,true))
                card.addView(txt(if(mode=="audit")j.optString("detail")else j.optString("reason"),14,secondary))
                if(mode=="reports"){card.addView(small("Отклонить"){reason("Отклонить"){why->send("/moderation/reports/$id",json("action" to "dismiss","reason" to why))}});card.addView(small("Мут на час"){reason("Мут на час"){why->send("/moderation/reports/$id",json("action" to "mute","reason" to why,"minutes" to 60))}})}
                if(mode=="appeals"){for(accept in listOf(true,false))card.addView(small(if(accept)"Принять" else "Отклонить"){reason("Решение"){why->send("/moderation/appeals/$id",json("accept" to accept,"reason" to why))}})}
                if(mode=="roles"&&j.optString("role")!="owner"){val mod=j.optString("role")=="moderator";card.addView(small(if(mod)"Снять роль" else "Назначить модератором"){AlertDialog.Builder(this).setMessage("Изменить роль?").setNegativeButton("Отмена",null).setPositiveButton("Да"){_,_->send("/owner/roles/$id",json("role" to if(mod)"user" else "moderator"))}.show()})}
                if(mode=="sanctions"&&j.optInt("revoked")!=1&&j.isNull("appeal_status"))card.addView(small("Обжаловать"){reason("Обжалование"){why->send("/appeals",json("sanction" to id,"text" to why))}})
                list.addView(card);list.addView(View(this).apply{setBackgroundColor(panel)},LinearLayout.LayoutParams(-1,1))
            }
        }){JSONArray(Api.request(path,t)).objects()}
    }
    internal fun showAI(){
        val bar=setup("ai","ИИ-помощник",false);bar.addView(small("⋮"){if(!aiBusy)AlertDialog.Builder(this).setItems(arrayOf("Выбрать модель","Очистить историю","Удалить модель")){_,i->when(i){0->selectModel();1->{aiLines.clear();ai.save(aiLines);showAI()};else->{ai.remove();consent=false;showAI()}}}.show()})
        aiLines=ai.history().toMutableList()
        val (scroll,list)=scroller(root);aiScroll=scroll;aiList=list
        aiStatus=txt("",13,secondary).apply{setPadding(dp(14),dp(6),dp(14),dp(6))};root.addView(aiStatus)
        val stop=small("Стоп"){stopAI()}.apply{visibility=View.GONE};root.addView(stop)
        if(!ai.installed(choice)){center(list,choice.title+"\nПосле загрузки работает без интернета.");list.addView(small("Выбрать модель"){selectModel()});val b=action("Скачать модель"){checkAI(true){d->startAI(true,d,null,stop)}};root.addView(b,LinearLayout.LayoutParams(-1,dp(48)).apply{setMargins(dp(20),dp(5),dp(20),dp(10))});aiSend=b}
        else {renderAI();aiSend=composer(root){text,input->if(text.length>800){alert("Не более 800 символов.");return@composer}
            checkAI(false){d->aiLines.add(AILine(true,text));ai.save(aiLines);input.text.clear();renderAI();startAI(false,d,text,stop)}
        }}
        tabs("ai")
    }
    private fun selectModel(){
        if(aiBusy)return
        AlertDialog.Builder(this).setTitle("Модель").setSingleChoiceItems(ModelChoice.values().map{it.title}.toTypedArray(),choice.ordinal){dialog,index->
            choice=ModelChoice.values()[index];ai.choose(choice);consent=false;dialog.dismiss();showAI()
        }.setNegativeButton("Отмена",null).show()
    }
    private fun renderAI(){val list=aiList?:return;list.removeAllViews();if(aiLines.isEmpty())center(list,"Задайте вопрос")
        aiLines.forEach{line->bubble(list,line.text,line.own){copy(line.text)}};aiScroll?.post{aiScroll?.fullScroll(View.FOCUS_DOWN)}}
    private fun checkAI(download:Boolean,run:(Device)->Unit){
        if(aiBusy)return;val d=ai.device()
        if(d.blocked(choice,download)){alert("Недостаточно памяти или телефон перегрет. Выберите лёгкую модель или закройте другие приложения и дайте телефону остыть.");return}
        if(download&&d.disk<choice.bytes+250000000){alert("Недостаточно свободного места для загрузки.");return}
        if(!consent||download||d.weak(choice)){AlertDialog.Builder(this).setTitle(if(d.weak(choice))"Телефон может не справиться" else "Локальный ИИ")
            .setMessage("ОЗУ: ${d.total} МБ, свободно ${d.free} МБ. "+(if(download)"Скачать "+choice.title+"? Старая модель будет заменена после проверки. "else "")+"Возможны нагрев, медленные ответы и повышенный расход батареи.")
            .setNegativeButton("Отмена",null).setPositiveButton("Продолжить"){_,_->consent=true;run(d)}.show()}else run(d)
    }
    private fun startAI(download:Boolean,d:Device,text:String?,stop:View){
        if(aiBusy)return;aiBusy=true;aiStopped=false;ai.reset();aiSend?.isEnabled=false;stop.visibility=View.VISIBLE
        aiStatus?.text=if(download)"Скачивание…" else "Думает…";val lines=aiLines.toList()
        aiWorker.execute{
            try {
                if(download){ai.download(choice){p->main.post{if(!aiStopped)aiStatus?.text="Скачивание: $p%"}};main.post{aiBusy=false;if(!isFinishing)showAI()}}
                else {val answer=ai.reply(lines,if(d.weak(choice))2 else 3,choice);main.post{aiBusy=false;if(!aiStopped&&!isFinishing){aiLines.add(AILine(false,answer));runCatching{ai.save(aiLines)};renderAI()};aiStatus?.text="";aiSend?.isEnabled=true;stop.visibility=View.GONE}}
            }catch(t:Throwable){main.post{aiBusy=false;aiStatus?.text=if(aiStopped)"Остановлено"else t.message?:"Ошибка ИИ";aiSend?.isEnabled=true;stop.visibility=View.GONE}}
        }
    }
    private fun stopAI(){aiStopped=true;ai.cancel();aiStatus?.text="Остановка…"}
}
