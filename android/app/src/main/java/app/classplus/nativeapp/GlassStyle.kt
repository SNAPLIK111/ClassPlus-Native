package app.classplus.nativeapp

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.LinearGradient
import android.graphics.Shader
import android.animation.ValueAnimator
import android.view.MotionEvent
import android.view.animation.DecelerateInterpolator
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.view.View
import android.widget.LinearLayout

internal object GlassPalette {
    val base=Color.rgb(15,26,38)
    val panel=Color.rgb(26,41,59)
    val accent=Color.rgb(107,219,199)
    val muted=Color.rgb(166,184,204)
    val mint=Color.rgb(107,219,199)
    val top=Color.rgb(27,43,64)
    val bottom=Color.rgb(19,33,51)
    val buttonStart=Color.rgb(43,122,140)
    val buttonEnd=Color.rgb(31,82,117)
}
internal fun MainActivity.glassBackdrop()=GradientDrawable(GradientDrawable.Orientation.TL_BR,intArrayOf(GlassPalette.top,GlassPalette.base,GlassPalette.bottom))
internal fun MainActivity.glassPanel(radius:Int=20,selected:Boolean=false)=GradientDrawable(
    GradientDrawable.Orientation.TL_BR,if(selected)intArrayOf(Color.argb(105,76,197,181),Color.argb(58,43,101,125))
    else intArrayOf(Color.argb(68,145,174,205),Color.argb(38,60,92,130))
).apply{cornerRadius=dp(radius).toFloat();setStroke(dp(1),Color.argb(if(selected)135 else 42,165,226,240))}
internal fun MainActivity.glassPrimary()=RippleDrawable(
    ColorStateList.valueOf(Color.argb(50,255,255,255)),
    GradientDrawable(GradientDrawable.Orientation.TL_BR,intArrayOf(GlassPalette.buttonStart,GlassPalette.buttonEnd)).apply{
        cornerRadius=dp(17).toFloat();setStroke(dp(1),Color.argb(90,170,235,244))
    },null)
internal fun MainActivity.glassSection(parent:LinearLayout,title:String){
    parent.addView(txt(title,15,GlassPalette.muted,true).apply{setPadding(dp(4),dp(10),0,dp(8))})
}
internal class GlassIcon(context:Context,private val kind:String,private val tint:Int):View(context){
    private val p=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=tint;style=Paint.Style.STROKE;strokeWidth=1.7f;strokeCap=Paint.Cap.ROUND;strokeJoin=Paint.Join.ROUND}
    override fun onDraw(canvas:Canvas){
        super.onDraw(canvas)
        val dim=minOf(width,height).toFloat();canvas.save();canvas.translate((width-dim)/2,(height-dim)/2);canvas.scale(dim/24f,dim/24f)
        fun line(x:Float,y:Float,a:Float,b:Float)=canvas.drawLine(x,y,a,b,p)
        fun path(vararg points:Float){val q=Path();q.moveTo(points[0],points[1]);for(i in 2 until points.size step 2)q.lineTo(points[i],points[i+1]);canvas.drawPath(q,p)}
        fun round(x:Float,y:Float,r:Float,b:Float,rad:Float)=canvas.drawRoundRect(RectF(x,y,r,b),rad,rad,p)
        when(kind){
            "inbox"->{round(2.5f,3.5f,19f,15f,4f);path(6f,15f,4.5f,18.5f,11f,15f);path(21f,8f,22f,12f,22f,18f,18f,20f,13f,20f,11f,22f,11f,18f)}
            "ai"->{path(12f,2f,14.4f,9f,22f,12f,14.4f,14.5f,12f,22f,9.5f,14.5f,2f,12f,9.5f,9f,12f,2f)}
            "games"->{round(3f,6f,21f,19f,5f);line(7f,10f,7f,15f);line(4.5f,12.5f,9.5f,12.5f);canvas.drawCircle(15.5f,11f,.8f,p);canvas.drawCircle(18f,14f,.8f,p)}
            "world"->{path(3f,11f,12f,3f,21f,11f);path(5f,10f,5f,21f,10f,21f,10f,15f,14f,15f,14f,21f,19f,21f,19f,10f)}
            "school"->{round(3f,5f,21f,21f,3f);line(3f,10f,21f,10f);line(8f,3f,8f,7f);line(16f,3f,16f,7f);line(8f,14f,16f,14f);line(8f,17f,13f,17f)}
            else->{canvas.drawCircle(12f,7.5f,4f,p);canvas.drawArc(RectF(4f,14f,20f,28f),180f,180f,false,p)}
        }
        canvas.restore()
    }
}

// Translucent custom dock with high-light rim, following the original five-tab iPhone layout.
// No per-frame bitmap capture or unsupported cross-window blur, so it remains fast on Android 8+.
internal fun MainActivity.dockGlass(active:Boolean=false)=GradientDrawable(
    GradientDrawable.Orientation.TL_BR,
    if(active) intArrayOf(Color.argb(150,133,197,214),Color.argb(73,72,126,150),Color.argb(100,77,124,153))
    else intArrayOf(Color.argb(234,74,95,118),Color.argb(230,33,46,66),Color.argb(237,45,63,86))
).apply{
    cornerRadius=dp(if(active)29 else 36).toFloat()
    setStroke(dp(1),Color.argb(if(active)135 else 92,202,229,248))
}
internal fun MainActivity.chatBubble(own:Boolean)=GradientDrawable(GradientDrawable.Orientation.TL_BR,
    if(own) intArrayOf(Color.rgb(38,94,110),Color.rgb(31,74,97))
    else intArrayOf(Color.rgb(26,41,59),Color.rgb(28,48,69))
).apply{
    val r=dp(19).toFloat();val s=dp(5).toFloat()
    cornerRadii=floatArrayOf(r,r,r,r,if(own)s else r,if(own)s else r,if(own)r else s,if(own)r else s)
    setStroke(dp(1),Color.argb(21,255,255,255))
}
internal fun MainActivity.pressMotion(v:View) {
    v.setOnTouchListener { view,event ->
        if(ValueAnimator.areAnimatorsEnabled()) {
            when(event.actionMasked){
                MotionEvent.ACTION_DOWN -> view.animate().scaleX(.96f).scaleY(.96f).setDuration(100).start()
                MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL -> view.animate().scaleX(1f).scaleY(1f).setDuration(175).setInterpolator(DecelerateInterpolator()).start()
            }
        }
        false
    }
}
internal fun MainActivity.enterMotion(v:View,fromX:Int=0,fromY:Int=8) {
    if(!ValueAnimator.areAnimatorsEnabled())return
    v.alpha=.0f;v.translationX=dp(fromX).toFloat();v.translationY=dp(fromY).toFloat()
    v.animate().alpha(1f).translationX(0f).translationY(0f).setDuration(220).setInterpolator(DecelerateInterpolator()).start()
}
