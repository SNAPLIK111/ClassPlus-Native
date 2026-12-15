package app.classplus.nativeapp

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.util.Base64
import java.io.ByteArrayOutputStream

internal const val AVATAR_REQUEST=712
internal fun decodeAvatar(value:String?):Bitmap? {
    if(value.isNullOrEmpty()||value.length>180000)return null
    return runCatching{val bytes=Base64.decode(value,Base64.DEFAULT);BitmapFactory.decodeByteArray(bytes,0,bytes.size)}.getOrNull()
}
internal fun MainActivity.pickAvatar(){
    val intent=Intent(Intent.ACTION_OPEN_DOCUMENT).apply{type="image/*";addCategory(Intent.CATEGORY_OPENABLE)}
    runCatching{startActivityForResult(intent,AVATAR_REQUEST)}.onFailure{alert("Не удалось открыть галерею.")}
}
internal fun MainActivity.processAvatar(uri:Uri){
    if(activeLoad)return
    activeLoad=true
    work({photo:String->activeLoad=false;saveAvatar(photo)}){
        val bitmap=if(Build.VERSION.SDK_INT>=28){
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(contentResolver,uri)){decoder,info,_->
                decoder.allocator=ImageDecoder.ALLOCATOR_SOFTWARE
                val max=info.size.width.coerceAtLeast(info.size.height)
                val ratio=(384.0/max).coerceAtMost(1.0)
                decoder.setTargetSize((info.size.width*ratio).toInt().coerceAtLeast(1),(info.size.height*ratio).toInt().coerceAtLeast(1))
            }
        }else{
            val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
            contentResolver.openInputStream(uri)?.use{BitmapFactory.decodeStream(it,null,bounds)}
            require(bounds.outWidth>0&&bounds.outHeight>0){"Не удалось открыть фото."}
            var sample=1
            while(bounds.outWidth/sample>768||bounds.outHeight/sample>768)sample*=2
            val opts=BitmapFactory.Options().apply{inSampleSize=sample}
            contentResolver.openInputStream(uri)?.use{BitmapFactory.decodeStream(it,null,opts)}?:throw Exception("Не удалось открыть фото.")
        }
        val size=minOf(bitmap.width,bitmap.height)
        val square=Bitmap.createBitmap(bitmap,(bitmap.width-size)/2,(bitmap.height-size)/2,size,size)
        val thumb=Bitmap.createScaledBitmap(square,192,192,true)
        val out=ByteArrayOutputStream();thumb.compress(Bitmap.CompressFormat.JPEG,82,out)
        Base64.encodeToString(out.toByteArray(),Base64.NO_WRAP)
    }
}
internal fun MainActivity.saveAvatar(photo:String){
    if(activeLoad)return
    val t=token
    if(t==null){progress.set("photo",photo);showProfile();return}
    if(me==null){alert("Для изменения сетевой фотографии подключитесь к серверу.");return}
    activeLoad=true
    work({p:Person->activeLoad=false;me=p;showProfile();toast(if(photo.isEmpty())"Фото удалено"else "Фото сохранено")}){
        Person.from(org.json.JSONObject(Api.request("/profile/avatar",t,json("image" to photo))))
    }
}
