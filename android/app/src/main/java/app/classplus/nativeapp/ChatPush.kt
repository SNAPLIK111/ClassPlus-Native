package app.classplus.nativeapp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

private const val CHANNEL="classplus_chats"
private fun channel(context:Context){
    val m=context.getSystemService(NotificationManager::class.java)
    m.createNotificationChannel(NotificationChannel(CHANNEL,"Сообщения Класс+",NotificationManager.IMPORTANCE_HIGH))
}
private fun initFirebase(context:Context):Boolean{
    if(FirebaseApp.getApps(context).isNotEmpty())return true
    val resources=context.resources
    fun res(name:String):String{val id=resources.getIdentifier(name,"string",context.packageName);return if(id==0)"" else context.getString(id)}
    val id=res("cp_fcm_app_id");val key=res("cp_fcm_api_key");val sender=res("cp_fcm_sender_id");val project=res("cp_fcm_project_id")
    if(listOf(id,key,sender,project).any{it.isBlank()})return false
    FirebaseApp.initializeApp(context,FirebaseOptions.Builder().setApplicationId(id).setApiKey(key).setGcmSenderId(sender).setProjectId(project).build())
    return true
}
internal fun registerFirebase(activity:MainActivity,auth:String){
    channel(activity)
    if(!initFirebase(activity)){activity.alert("Firebase не настроен в этой сборке.");return}
    FirebaseMessaging.getInstance().token.addOnCompleteListener{task->
        if(!task.isSuccessful){activity.alert("Не удалось получить push-токен.");return@addOnCompleteListener}
        val token=task.result
        activity.work({_:String->activity.toast("Push-токен зарегистрирован")}){Api.request("/v3/push/register",auth,json("platform" to "android","token" to token))}
    }
}
class ChatPushService:FirebaseMessagingService(){
    override fun onNewToken(token:String){
        val auth=SessionStorage(this).read()?:return
        Thread{runCatching{Api.request("/v3/push/register",auth,json("platform" to "android","token" to token))}}.start()
    }
    override fun onMessageReceived(message:RemoteMessage){
        if(SessionStorage(this).read()==null)return
        channel(this)
        val pending=PendingIntent.getActivity(this,0,Intent(this,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n=Notification.Builder(this,CHANNEL).setSmallIcon(android.R.drawable.ic_dialog_email).setContentTitle("Класс+").setContentText(message.notification?.body?:"Новое сообщение").setContentIntent(pending).setAutoCancel(true).build()
        runCatching{getSystemService(NotificationManager::class.java).notify(System.currentTimeMillis().toInt(),n)}
    }
}
