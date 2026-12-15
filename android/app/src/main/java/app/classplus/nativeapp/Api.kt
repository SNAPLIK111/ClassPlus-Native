package app.classplus.nativeapp

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class ApiError(val status:Int, message:String): Exception(message)
data class Person(val id:Int,val login:String,val name:String,val role:String,val avatar:String="") {
    companion object { fun from(j:JSONObject)=Person(j.getInt("id"),j.getString("login"),j.getString("name"),j.getString("role"),j.optString("avatar","")) }
}
data class Msg(val id:Int,val sender:Int,val recipient:Int,val text:String,val created:Long) {
    companion object { fun from(j:JSONObject)=Msg(j.getInt("id"),j.getInt("sender"),j.getInt("recipient"),j.getString("text"),j.getLong("created")) }
}
fun JSONArray.objects():List<JSONObject> = (0 until length()).map { getJSONObject(it) }
fun json(vararg entries:Pair<String,Any>):JSONObject = JSONObject().apply { entries.forEach { put(it.first,it.second) } }
object Api {
    const val BASE="https://classplus-api.onrender.com"
    fun request(path:String, token:String?=null, body:JSONObject?=null):String {
        val c = URL(BASE+path).openConnection() as HttpURLConnection
        try {
            c.connectTimeout=80000;c.readTimeout=80000;c.instanceFollowRedirects=false
            c.setRequestProperty("Accept","application/json")
            if(token!=null)c.setRequestProperty("Authorization","Bearer "+token)
            if(body!=null){c.requestMethod="POST";c.doOutput=true;c.setRequestProperty("Content-Type","application/json"); c.outputStream.use{it.write(body.toString().toByteArray(Charsets.UTF_8))}}
            val code=c.responseCode
            val result=(if(code in 200..299)c.inputStream else c.errorStream)?.bufferedReader(Charsets.UTF_8)?.use{it.readText()} ?: ""
            if(code !in 200..299)throw ApiError(code, runCatching { JSONObject(result).optString("detail","Ошибка сервера ($code)") }.getOrDefault("Ошибка сервера ($code)"))
            return result
        }finally{c.disconnect()}
    }
    fun people(token:String,q:String="")=JSONArray(request("/people?q="+java.net.URLEncoder.encode(q,"UTF-8"),token)).objects().map { Person.from(it) }
    fun messages(token:String,peer:Int)=JSONArray(request("/messages/$peer",token)).objects().map { Msg.from(it) }
}
class SessionStorage(context:Context) {
    private val prefs=context.getSharedPreferences("secure_session",Context.MODE_PRIVATE)
    private val alias="ClassPlusSession"
    private fun key():SecretKey {
        val store=KeyStore.getInstance("AndroidKeyStore").apply {load(null)}
        (store.getKey(alias,null) as? SecretKey)?.let{return it}
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply{
            init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }
    fun save(token:String) {
        val c=Cipher.getInstance("AES/GCM/NoPadding");c.init(Cipher.ENCRYPT_MODE,key())
        prefs.edit().putString("iv",Base64.encodeToString(c.iv,Base64.NO_WRAP)).putString("cipher",Base64.encodeToString(c.doFinal(token.toByteArray(Charsets.UTF_8)),Base64.NO_WRAP)).apply()
    }
    fun read():String?=runCatching {
        val iv=prefs.getString("iv",null)?:return null
        val data=prefs.getString("cipher",null)?:return null
        val c=Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,Base64.decode(iv,Base64.NO_WRAP)))
        c.doFinal(Base64.decode(data,Base64.NO_WRAP)).toString(Charsets.UTF_8)
    }.getOrNull()
    fun clear(){prefs.edit().clear().apply()}
}
