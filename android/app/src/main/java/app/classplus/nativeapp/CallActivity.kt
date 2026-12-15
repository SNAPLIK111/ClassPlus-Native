package app.classplus.nativeapp

import android.app.Activity
import android.os.Bundle
import android.graphics.Color
import android.view.Gravity
import android.widget.*
import io.livekit.android.LiveKit
import io.livekit.android.room.Room
import io.livekit.android.room.track.VideoTrack
import io.livekit.android.renderer.SurfaceViewRenderer
import io.livekit.android.events.RoomEvent
import io.livekit.android.events.collect
import kotlinx.coroutines.*
import org.json.JSONObject

/** All media stays in the native WebRTC SDK; Render only authorizes rooms. */
class CallActivity:Activity() {
    private val scope=CoroutineScope(SupervisorJob()+Dispatchers.Main.immediate)
    private var room:Room?=null
    private var ticket:JSONObject?=null
    private var mic=true
    private var camera=false
    private var closing=false
    private var connected=false
    private lateinit var status:TextView
    private lateinit var videos:LinearLayout
    private var micButton:Button?=null
    private var cameraButton:Button?=null
    private val surfaces=mutableMapOf<VideoTrack,SurfaceViewRenderer>()
    override fun onCreate(state:Bundle?){
        super.onCreate(state)
        val t=runCatching{JSONObject(intent.getStringExtra("ticket")?:"")}.getOrNull()
        if(t==null){finish();return};ticket=t
        val root=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;setBackgroundColor(Color.rgb(16,26,39));setPadding(24,30,24,24)}
        status=TextView(this).apply{text="Соединение…";textSize=18f;gravity=Gravity.CENTER;setTextColor(Color.WHITE)}
        root.addView(status)
        val scroll=ScrollView(this);videos=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL};scroll.addView(videos);root.addView(scroll,LinearLayout.LayoutParams(-1,0,1f))
        val r=LinearLayout(this).apply{gravity=Gravity.CENTER}
        micButton=Button(this).apply{text="Микрофон";isEnabled=false;setOnClickListener{scope.launch{runCatching{room?.localParticipant?.setMicrophoneEnabled(!mic)}.onSuccess{if(it==true){mic=!mic;text=if(mic)"Микрофон" else "Вкл. микрофон"}}.onFailure{status.text=it.message}}}}
        r.addView(micButton)
        if(t.optBoolean("video")){cameraButton=Button(this).apply{text="Камера";isEnabled=false;setOnClickListener{scope.launch{runCatching{room?.localParticipant?.setCameraEnabled(!camera)}.onSuccess{if(it==true){camera=!camera;text=if(camera)"Камера" else "Вкл. камеру"}}.onFailure{status.text=it.message}}}};r.addView(cameraButton)}
        r.addView(Button(this).apply{text="Завершить";setOnClickListener{end()}});root.addView(r);setContentView(root)
        val lk=LiveKit.create(applicationContext);room=lk
        scope.launch{
            lk.events.collect{e->
                when(e){
                    is RoomEvent.TrackSubscribed->(e.track as? VideoTrack)?.let{track->addVideo(track)}
                    is RoomEvent.TrackUnsubscribed->(e.track as? VideoTrack)?.let{track->removeVideo(track)}
                    is RoomEvent.Disconnected->if(!closing){connected=false;status.text="Соединение закрыто";micButton?.isEnabled=false;cameraButton?.isEnabled=false}
                    else->Unit
                }
            }
        }
        scope.launch{
            try{
                lk.connect(t.getString("url"),t.getString("token"))
                if(!lk.localParticipant.setMicrophoneEnabled(true))throw Exception("Микрофон недоступен.")
                if(t.optBoolean("video"))camera=lk.localParticipant.setCameraEnabled(true)
                connected=true;micButton?.isEnabled=true;cameraButton?.isEnabled=true
                while(isActive&&!closing){
                    status.text=if(lk.remoteParticipants.isEmpty())"Ожидание участников…" else "Участников: ${lk.remoteParticipants.size+1}"
                    val current=t.getString("id")
                    val result=withContext(Dispatchers.IO){runCatching{Api.request("/v3/calls/$current/status",SessionStorage(this@CallActivity).read())}}
                    val err=result.exceptionOrNull()
                    if(err is ApiError && err.status in listOf(401,403,404)){end();break}
                    delay(4000)
                }
            }catch(e:Exception){if(!closing){status.text=e.message?:"Ошибка звонка";connected=false;lk.disconnect()}}
        }
    }
    private fun addVideo(track:VideoTrack){
        if(closing||surfaces.containsKey(track))return
        val renderer=SurfaceViewRenderer(this)
        room?.initVideoRenderer(renderer);track.addRenderer(renderer);surfaces[track]=renderer
        videos.addView(renderer,LinearLayout.LayoutParams(-1,(240*resources.displayMetrics.density).toInt()))
    }
    private fun removeVideo(track:VideoTrack){val view=surfaces.remove(track)?:return;track.removeRenderer(view);videos.removeView(view);view.release()}
    private fun end(){if(closing)return;closing=true
        val id=ticket?.optString("id");val auth=SessionStorage(this).read()
        // Stop local devices immediately before notifying the service.
        surfaces.keys.toList().forEach{removeVideo(it)}
        room?.disconnect();scope.cancel()
        if(id!=null&&auth!=null)Thread{runCatching{Api.request("/v3/calls/$id/leave",auth,JSONObject())}}.start()
        finish()
    }
    override fun onBackPressed(){end()}
    override fun onStop(){super.onStop();if(!isChangingConfigurations&&!closing)end()}
    override fun onDestroy(){if(!closing){surfaces.keys.toList().forEach{removeVideo(it)};room?.disconnect()};room?.release();scope.cancel();super.onDestroy()}
}
