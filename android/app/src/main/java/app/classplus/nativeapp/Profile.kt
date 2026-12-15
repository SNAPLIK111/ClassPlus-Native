package app.classplus.nativeapp

import android.graphics.Color
import android.view.Gravity
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import org.json.JSONObject

internal fun MainActivity.renderProgressProfile(list:LinearLayout){
    val head=col().apply{background=glassPanel(24);setPadding(dp(16),dp(16),dp(16),dp(16));gravity=Gravity.CENTER_HORIZONTAL}
    fun avatar(index:Int,size:Int):ImageView=ImageView(this).apply{
        setImageResource(resources.getIdentifier("avatar"+index,"drawable",packageName));scaleType=ImageView.ScaleType.FIT_CENTER
        layoutParams=LinearLayout.LayoutParams(dp(size),dp(size));contentDescription="Аватар ${index+1}"
    }
    val photo=me?.avatar?:progress.photo
    head.addView(avatar(progress.avatar,96).apply{decodeAvatar(photo)?.let{setImageBitmap(it);scaleType=ImageView.ScaleType.CENTER_CROP};background=rounded(panel,48);clipToOutline=true})
    space(head,10);head.addView(action("Выбрать свою фотографию"){pickAvatar()},LinearLayout.LayoutParams(-1,dp(48)))
    if(photo.isNotEmpty())head.addView(small("Убрать фотографию"){saveAvatar("")})
    space(head)
    head.addView(txt(progress.nickname.ifEmpty{me?.name?:"Игрок"},24,Color.WHITE,true));space(head)
    head.addView(txt("Уровень ${progress.level} · ${progress.xp%100}/100 XP",15,accent,true))
    val levelProgress=progress.xp%100
    head.addView(ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal).apply{max=100;this.progress=levelProgress;progressTintList=android.content.res.ColorStateList.valueOf(accent)},LinearLayout.LayoutParams(-1,dp(12)))
    val stats=row()
    listOf("${progress.coins}" to "Монеты","${progress.wins}" to "Победы","${progress.xp}" to "XP").forEach{(n,label)->
        val box=col().apply{background=glassPanel(14);gravity=Gravity.CENTER;setPadding(dp(4),dp(9),dp(4),dp(9))}
        box.addView(txt(n,20,Color.WHITE,true));box.addView(txt(label,12,secondary))
        stats.addView(box,LinearLayout.LayoutParams(0,-2,1f).apply{setMargins(dp(3),dp(4),dp(3),dp(4))})
    };head.addView(stats);space(head)
    head.addView(txt("Персонаж для мира",14,secondary))
    val avatars=row().apply{gravity=Gravity.CENTER}
    for(i in 0..2){avatars.addView(avatar(i,62).apply{setOnClickListener{progress.set("avatar",i);showProfile()};if(i==progress.avatar)background=glassPanel(18,true)})}
    head.addView(avatars);space(head)
    val name=edit("Локальное имя").apply{setText(progress.nickname)}
    head.addView(name,LinearLayout.LayoutParams(-1,-2));space(head)
    head.addView(action("Сохранить имя"){val s=name.text.toString().trim();if(s.length in 2..32){progress.set("nickname",s);showProfile()}else alert("Имя: 2–32 символа.")},LinearLayout.LayoutParams(-1,dp(48)))
    list.addView(head,LinearLayout.LayoutParams(-1,-2).apply{setMargins(dp(16),dp(8),dp(16),dp(10))})
    item(list,"Школа и заметки","Расписание и задания","▤"){showSchool()}
    item(list,"Достижения","Ваш прогресс","★"){showAchievements()}
    item(list,"Настройки","Сервер и нейросеть","⚙"){showSettings()}
}
internal fun MainActivity.showAchievements(){
    setup("achievements","Достижения");val (_,list)=scroller(root)
    val awards=listOf(Triple("Первая победа","Победите в одиночной игре",progress.wins>=1),Triple("Пять побед","Выиграйте пять раз",progress.wins>=5),Triple("Уровень 5","Получите 400 XP",progress.level>=5),Triple("Накопления","Соберите 100 монет",progress.coins>=100))
    awards.forEach{(title,detail,done)->val c=col().apply{setPadding(dp(18),dp(14),dp(18),dp(14))};c.addView(txt((if(done)"✓ "else "○ ")+title,18,if(done)accent else Color.WHITE,true));c.addView(txt(detail,14,secondary));list.addView(c)}
}
internal fun MainActivity.showSettings(){
    setup("settings","Настройки");val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(12))
    list.addView(txt("Сервер Класс+ (фиксированный)",19,Color.WHITE,true));list.addView(txt(Api.BASE,14,secondary));space(list)
    val status=txt("",14,accent)
    list.addView(action("Проверить соединение"){if(!activeLoad){activeLoad=true;status.text="Проверка…";work({j:JSONObject->activeLoad=false;status.text=if(j.optBoolean("groups")&&j.optBoolean("avatars"))"Подключено · группы и фото доступны"else "Подключено · нужен сервер 3.0 для групп и фото"}){JSONObject(Api.request("/health"))}}})
    list.addView(status);space(list)
    item(list,"Нейросеть","Модель и локальная история","✦"){showAI()}
    list.addView(txt("Мир, школа и опыт сохраняются локально. Сообщения и онлайн-партии хранятся на сервере.",14,secondary))
    space(list);list.addView(txt("Класс+ · 3.2.0",13,secondary))
}
