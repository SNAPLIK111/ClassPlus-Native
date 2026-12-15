package app.classplus.nativeapp

import android.graphics.Color
import android.view.Gravity
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar

internal fun MainActivity.showWorld(message:String=""){
    progress.tick();setup("world","Мой мир",false)
    val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(16))
    list.addView(txt("Мой питомец · ${progress.coins} монет",20,Color.WHITE,true));space(list)
    val room=FrameLayout(this)
    val roomImage=ImageView(this).apply{setImageResource(resources.getIdentifier("room"+progress.room,"drawable",packageName));scaleType=ImageView.ScaleType.CENTER_CROP}
    room.addView(roomImage,FrameLayout.LayoutParams(-1,-1))
    val pet=ImageView(this).apply{setImageResource(resources.getIdentifier("hero"+progress.avatar,"drawable",packageName));scaleType=ImageView.ScaleType.FIT_CENTER
        contentDescription="Питомец";setOnClickListener{animate().translationY(-dp(20).toFloat()).setDuration(150).withEndAction{animate().translationY(0f).setDuration(180).start()}.start()}}
    room.addView(pet,FrameLayout.LayoutParams(dp(160),dp(172),Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))
    list.addView(room,LinearLayout.LayoutParams(-1,dp(235)));space(list,18)
    fun meter(name:String,value:Int,color:Int){
        list.addView(txt("$name  $value/100",15,Color.WHITE,true))
        list.addView(ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal).apply{max=100;progress=value;progressTintList=android.content.res.ColorStateList.valueOf(color)},LinearLayout.LayoutParams(-1,dp(12)))
        space(list,10)
    }
    meter("Здоровье",progress.health,Color.rgb(94,210,137));meter("Энергия",progress.energy,Color.YELLOW);meter("Настроение",progress.mood,accent)
    listOf("Покормить · 5 монет" to "feed","Отдых" to "rest","Поиграть" to "play","Сменить комнату" to "room").chunked(2).forEach{pair->
        val r=row()
        pair.forEach{(label,key)->r.addView(action(label){showWorld(progress.care(key))},LinearLayout.LayoutParams(0,dp(54),1f).apply{setMargins(dp(3),dp(4),dp(3),dp(4))})}
        list.addView(r)
    }
    if(message.isNotEmpty())list.addView(txt(message,14,accent))
    tabs("world")
}
