package app.classplus.nativeapp

import android.graphics.Color
import android.view.Gravity
import android.view.MotionEvent
import android.app.AlertDialog
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar

internal fun MainActivity.showWorld(message:String=""){
    progress.tick();setup("world","Мой мир",false)
    val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(16))
    list.addView(txt("${progress.petName} · ${progress.coins} монет  ✎",20,Color.WHITE,true).apply{setOnClickListener{val input=edit("Имя питомца");input.setText(progress.petName);AlertDialog.Builder(this@showWorld).setTitle("Имя питомца").setView(input).setPositiveButton("Сохранить"){_,_->val name=input.text.toString().trim().take(30);if(name.isNotEmpty()){progress.set("petName",name);showWorld()}}.setNegativeButton("Отмена",null).show()}});space(list)
    val room=FrameLayout(this).apply{background=glassPanel(22);clipToOutline=true}
    val roomImage=ImageView(this).apply{setImageResource(resources.getIdentifier("room"+progress.room,"drawable",packageName));scaleType=ImageView.ScaleType.CENTER_CROP}
    room.addView(roomImage,FrameLayout.LayoutParams(-1,-1))
    val pet=ImageView(this).apply{setImageResource(resources.getIdentifier("hero"+progress.avatar,"drawable",packageName));scaleType=ImageView.ScaleType.FIT_CENTER
        contentDescription="Питомец";setOnClickListener{animate().translationY(-dp(20).toFloat()).setDuration(150).withEndAction{animate().translationY(0f).setDuration(180).start()}.start()}}
    room.addView(pet,FrameLayout.LayoutParams(dp(140),dp(172),Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))
    if(progress.sleeping){
        roomImage.alpha=0.6f;pet.rotation=-80f;pet.translationY=dp(24).toFloat()
        room.addView(txt("Zzz",28,Color.WHITE,true).apply{gravity=Gravity.CENTER},FrameLayout.LayoutParams(-1,dp(60),Gravity.TOP))
        pet.isClickable=false
    }else{
        var start=0f;var offset=0f
        pet.setOnTouchListener{v,event->
            when(event.actionMasked){
                MotionEvent.ACTION_DOWN->{start=event.rawX;offset=v.translationX;v.parent.requestDisallowInterceptTouchEvent(true);true}
                MotionEvent.ACTION_MOVE->{val bound=((room.width-v.width)/2f).coerceAtLeast(0f);v.translationX=(offset+event.rawX-start).coerceIn(-bound,bound);true}
                MotionEvent.ACTION_UP->{v.parent.requestDisallowInterceptTouchEvent(false);if(kotlin.math.abs(event.rawX-start)<dp(8))v.performClick();true}
                MotionEvent.ACTION_CANCEL->{v.parent.requestDisallowInterceptTouchEvent(false);true}
                else->false
            }
        }
    }
    list.addView(room,LinearLayout.LayoutParams(-1,dp(275)));space(list,18)
    fun meter(name:String,value:Int,color:Int){
        list.addView(row().apply{addView(txt(name,15,Color.WHITE,true),LinearLayout.LayoutParams(0,-2,1f));addView(txt("$value/100",14,secondary))})
        list.addView(ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal).apply{max=100;progress=value;progressTintList=android.content.res.ColorStateList.valueOf(color)},LinearLayout.LayoutParams(-1,dp(12)))
        space(list,10)
    }
    meter("Здоровье",progress.health,Color.rgb(94,210,137));meter("Энергия",progress.energy,Color.rgb(255,209,111));meter("Настроение",progress.mood,accent);meter("Чистота",progress.hygiene,Color.CYAN)
    listOf("Покормить · 5 монет" to "feed",(if(progress.sleeping)"Разбудить" else "Спать") to "rest","Поиграть" to "play","Помыть" to "wash","Сменить комнату" to "room").chunked(2).forEach{pair->
        val r=row()
        pair.forEach{(label,key)->
            val c=col().apply{gravity=Gravity.CENTER;background=glassPanel(18);isClickable=true;isFocusable=true;isEnabled=!progress.sleeping||key=="rest"||key=="room";alpha=if(isEnabled)1f else 0.45f;setOnClickListener{showWorld(progress.care(key))}}
            val icon=when(key){"feed"->"♨";"rest"->"☾";"play"->"◇";"wash"->"♧";else->"⌂"}
            c.addView(txt(icon,24,accent,true));c.addView(txt(label,14,Color.WHITE).apply{gravity=Gravity.CENTER;maxLines=2})
            r.addView(c,LinearLayout.LayoutParams(0,dp(80),1f).apply{setMargins(dp(4),dp(4),dp(4),dp(4))})
        }
        list.addView(r)
    }
    if(message.isNotEmpty())list.addView(txt(message,14,accent))
    tabs("world");onlineRefresh={if(progress.tick())showWorld(message)}
}
