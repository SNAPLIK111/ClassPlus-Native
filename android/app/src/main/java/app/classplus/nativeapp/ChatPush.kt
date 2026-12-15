package app.classplus.nativeapp

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONObject

private const val CHANNEL="classplus_chats"
private const val PREFS="classplus_push"
private const val ENABLED="enabled"
internal fun preparePushChannel(context:Context){
    val m=context.getSystemService(NotificationManager::class.java)
    m.createNotificationChannel(NotificationChannel(CHANNEL,"Сообщения Класс+",NotificationManager.IMPORTANCE_HIGH))
}
private fun permitted(c:Context)=
    (Build.VERSION.SDK_INT<33 || c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED) &&
    c.getSystemService(NotificationManager::class.java).areNotificationsEnabled()
private fun optedIn(c:Context)=c.getSharedPreferences(PREFS,Context.MODE_PRIVATE).getBoolean(ENABLED,false)
private fun initFirebase(context:Context):Boolean{
    if(FirebaseApp.getApps(context).isNotEmpty())return true
    val resources=context.resources
    fun res(name:String):String{val id=resources.getIdentifier(name,"string",context.packageName);return if(id==0)"" else context.getString(id)}
    val id=res("cp_fcm_app_id");val key=res("cp_fcm_api_key");val sender=res("cp_fcm_sender_id");val project=res("cp_fcm_project_id")
    if(listOf(id,key,sender,project).any{it.isBlank()})return false
    FirebaseApp.initializeApp(context,FirebaseOptions.Builder().setApplicationId(id).setApiKey(key).setGcmSenderId(sender).setProjectId(project).build())
    return true
}
internal fun registerFirebase(activity:MainActivity,auth:String,interactive:Boolean=true){
    preparePushChannel(activity)
    if(!permitted(activity)){if(interactive)activity.alert("Разрешите уведомления в настройках Android.");return}
    if(!interactive&&!optedIn(activity))return
    if(!initFirebase(activity)){if(interactive)activity.alert("Firebase не настроен в этой сборке.");return}
    if(interactive)activity.getSharedPreferences(PREFS,Context.MODE_PRIVATE).edit().putBoolean(ENABLED,true).apply()
    FirebaseMessaging.getInstance().token.addOnCompleteListener{task->
        if(!task.isSuccessful){if(interactive)activity.alert("Не удалось получить push-токен.");return@addOnCompleteListener}
        val token=task.result
        if(activity.token!=auth)return@addOnCompleteListener
        if(!interactive){
            activity.workers.execute{runCatching{Api.request("/v3/push/register",auth,json("platform" to "android","token" to token))}}
            return@addOnCompleteListener
        }
        activity.work({configured:Boolean->
            if(interactive){
                if(configured)activity.toast("Устройство подключено к уведомлениям")
                else activity.alert("Устройство подключено, но сервер Firebase ещё не настроен.")
            }
        }){
            Api.request("/v3/push/register",auth,json("platform" to "android","token" to token))
            JSONObject(Api.request("/v3/push/config")).optBoolean("android")
        }
    }
}
class ChatPushService:FirebaseMessagingService(){
    override fun onNewToken(token:String){
        if(!optedIn(this)||!permitted(this))return
        val auth=SessionStorage(this).read()?:return
        Thread{runCatching{Api.request("/v3/push/register",auth,json("platform" to "android","token" to token))}}.start()
    }
    override fun onMessageReceived(message:RemoteMessage){
        if(SessionStorage(this).read()==null||!optedIn(this)||!permitted(this))return
        preparePushChannel(this)
        val pending=PendingIntent.getActivity(this,0,Intent(this,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n=Notification.Builder(this,CHANNEL).setSmallIcon(android.R.drawable.ic_dialog_email).setContentTitle(message.notification?.title?:"Класс+").setContentText(message.notification?.body?:"Новое сообщение").setContentIntent(pending).setAutoCancel(true).build()
        runCatching{getSystemService(NotificationManager::class.java).notify(System.currentTimeMillis().toInt(),n)}
    }
}
