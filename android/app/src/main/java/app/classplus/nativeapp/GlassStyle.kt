package app.classplus.nativeapp

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.view.View
import android.widget.LinearLayout

internal object GlassPalette {
    val base=Color.rgb(13,17,32)
    val panel=Color.rgb(32,39,62)
    val accent=Color.rgb(191,178,255)
    val muted=Color.rgb(166,177,200)
    val mint=Color.rgb(113,221,203)
    val top=Color.rgb(35,34,72)
    val bottom=Color.rgb(14,32,49)
    val buttonStart=Color.rgb(91,70,169)
    val buttonEnd=Color.rgb(49,88,133)
}
internal fun MainActivity.glassBackdrop()=GradientDrawable(GradientDrawable.Orientation.TL_BR,intArrayOf(GlassPalette.top,GlassPalette.base,GlassPalette.bottom))
internal fun MainActivity.glassPanel(radius:Int=20,selected:Boolean=false)=GradientDrawable(
    GradientDrawable.Orientation.TL_BR,if(selected)intArrayOf(Color.argb(105,144,122,241),Color.argb(58,90,160,197))
    else intArrayOf(Color.argb(75,150,158,195),Color.argb(38,88,114,155))
).apply{cornerRadius=dp(radius).toFloat();setStroke(dp(1),Color.argb(if(selected)135 else 42,205,202,255))}
internal fun MainActivity.glassPrimary()=RippleDrawable(
    ColorStateList.valueOf(Color.argb(50,255,255,255)),
    GradientDrawable(GradientDrawable.Orientation.TL_BR,intArrayOf(GlassPalette.buttonStart,GlassPalette.buttonEnd)).apply{
        cornerRadius=dp(17).toFloat();setStroke(dp(1),Color.argb(90,220,210,255))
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
            "inbox"->{round(3f,4f,21f,17f,5f);path(7f,17f,5f,21f,12f,17f);for(x in listOf(8f,12f,16f))canvas.drawCircle(x,10.5f,.5f,p)}
            "ai"->{path(12f,2f,14.4f,9f,22f,12f,14.4f,14.5f,12f,22f,9.5f,14.5f,2f,12f,9.5f,9f,12f,2f)}
            "games"->{round(3f,6f,21f,19f,5f);line(7f,10f,7f,15f);line(4.5f,12.5f,9.5f,12.5f);canvas.drawCircle(15.5f,11f,.8f,p);canvas.drawCircle(18f,14f,.8f,p)}
            "world"->{path(3f,11f,12f,3f,21f,11f);path(5f,10f,5f,21f,10f,21f,10f,15f,14f,15f,14f,21f,19f,21f,19f,10f)}
            "school"->{round(3f,5f,21f,21f,3f);line(3f,10f,21f,10f);line(8f,3f,8f,7f);line(16f,3f,16f,7f);line(8f,14f,16f,14f);line(8f,17f,13f,17f)}
            else->{canvas.drawCircle(12f,7.5f,4f,p);canvas.drawArc(RectF(4f,14f,20f,28f),180f,180f,false,p)}
        }
        canvas.restore()
    }
}
