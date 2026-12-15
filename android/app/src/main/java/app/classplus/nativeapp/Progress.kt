package app.classplus.nativeapp

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

class LocalProgress(context:Context) {
    private val prefs=context.getSharedPreferences("classplus_progress",Context.MODE_PRIVATE)
    private var scope=prefs.getString("scope","guest")?:"guest"
    private var state=load(scope)
    private fun load(s:String)=runCatching{JSONObject(prefs.getString("data."+s,"{}")?:"{}")}.getOrDefault(JSONObject())
    fun select(login:String?){
        val next=login?.let{"account."+it}?:"guest"
        if(next==scope)return
        scope=next;state=load(next);prefs.edit().putString("scope",scope).apply()
    }
    fun int(key:String,default:Int=0)=state.optInt(key,default)
    val avatar get()=int("avatar").coerceIn(0,2)
    val room get()=int("room").coerceIn(0,1)
    val coins get()=int("coins",25)
    val xp get()=int("xp")
    val wins get()=int("wins")
    val level get()=1+xp/100
    val health get()=int("health",80)
    val energy get()=int("energy",80)
    val mood get()=int("mood",80)
    val nickname get()=state.optString("nickname","")
    fun set(key:String,value:Any){state.put(key,value);save()}
    private fun save(){prefs.edit().putString("data."+scope,state.toString()).apply()}
    fun rows(key:String):MutableList<JSONObject> = (state.optJSONArray(key)?:JSONArray()).objects().toMutableList()
    fun saveRows(key:String,rows:List<JSONObject>){set(key,JSONArray(rows))}
    fun reward(experience:Int,money:Int=0,win:Int=0){
        state.put("xp",xp+experience);state.put("coins",coins+money);state.put("wins",wins+win);save()
    }
    fun tick(){
        val now=System.currentTimeMillis()
        val previous=state.optLong("lastCare",now)
        val hours=((now-previous)/3600000).coerceIn(0,24).toInt()
        if(!state.has("lastCare")){set("lastCare",now);return}
        if(hours==0)return
        state.put("health",(health-hours*2).coerceAtLeast(0))
        state.put("energy",(energy-hours*3).coerceAtLeast(0))
        state.put("mood",(mood-hours*2).coerceAtLeast(0))
        state.put("lastCare",now);save()
    }
    fun care(action:String):String{
        tick()
        val result=when(action){
            "feed"->{
                if(health>=100)return "Питомец уже сыт."
                if(coins<5)return "Не хватает монет."
                state.put("coins",coins-5);state.put("health",(health+25).coerceAtMost(100));"Питомец сыт!"
            }
            "rest"->{if(energy>=100)return "Питомец уже отдохнул.";state.put("energy",(energy+30).coerceAtMost(100));"Энергия восстановлена."}
            "play"->{
                if(energy<10)return "Сначала отдохните."
                if(mood>=100)return "Питомец уже счастлив."
                state.put("energy",energy-10);state.put("mood",(mood+20).coerceAtMost(100));"Питомец рад!"
            }
            else->{state.put("room",1-room);"Комната изменена."}
        };save();return result
    }
}
