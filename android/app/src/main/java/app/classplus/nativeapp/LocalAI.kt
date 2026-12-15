package app.classplus.nativeapp
import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.PowerManager
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean

object NativeAI {
    init { System.loadLibrary("classplus_ai") }
    external fun reset()
    external fun cancel()
    external fun generate(path:ByteArray,prompt:ByteArray,threads:Int):ByteArray?
}
data class AILine(val own:Boolean,val text:String)
enum class ModelChoice(val title:String,val bytes:Long,val hash:String,val url:String,val minimumRAM:Long,val recommendedRAM:Long) {
    STRONG("Qwen3 1.7B · 1,67 ГБ",1673006784L,"0291773ce268bde3399b600674992e2085d828848377808805e149040a7d6578",
        "https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/e8e713d99f327fd01e47f1992a910a9e4cacf312/Qwen3-1.7B-Q6_K.gguf",3500,5500),
    LITE("Qwen2.5 0.5B · 429 МБ",428730208L,"7671c0c304e6ce5a7fc577bcb12aba01e2c155cc2efd29b2213c95b18edaf6ed",
        "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/12145bd1d629190a4d44254073650877954d02c9/qwen2.5-0.5b-instruct-q4_0.gguf",1800,3800)
}
data class Device(val total:Long,val free:Long,val disk:Long,val hot:Boolean) {
    fun blocked(model:ModelChoice, downloading:Boolean)= total<model.minimumRAM || (!downloading && free<(if(model==ModelChoice.STRONG) 1100 else 350)) || hot
    fun weak(model:ModelChoice)=total<model.recommendedRAM || free<(if(model==ModelChoice.STRONG) 2300 else 900)
}
class LocalAI(private val context:Context) {
    private val root=File(context.filesDir,"ai").apply{mkdirs()}
    private val file=File(root,"qwen.gguf")
    private val history=File(root,"history.json")
    private val cancelled=AtomicBoolean(false)
    @Volatile private var downloader:HttpURLConnection?=null
    private val prefs=context.getSharedPreferences("ai_settings",Context.MODE_PRIVATE)
    fun preferredChoice():ModelChoice=runCatching{ModelChoice.valueOf(prefs.getString("model","")?:"")}.getOrElse{if(device().total>=ModelChoice.STRONG.minimumRAM)ModelChoice.STRONG else ModelChoice.LITE}
    fun choose(model:ModelChoice){prefs.edit().putString("model",model.name).apply()}
    fun installedChoice()=ModelChoice.values().firstOrNull{file.length()==it.bytes}
    fun installed(model:ModelChoice)=installedChoice()==model
    fun device():Device {
        val memory=ActivityManager.MemoryInfo()
        (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(memory)
        val power=context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return Device(memory.totalMem/1048576,memory.availMem/1048576,root.usableSpace,
            Build.VERSION.SDK_INT>=29 && power.currentThermalStatus>=PowerManager.THERMAL_STATUS_SEVERE)
    }
    fun reset(){cancelled.set(false)}
    fun cancel(){cancelled.set(true);downloader?.disconnect();runCatching{NativeAI.cancel()}}
    fun download(model:ModelChoice,progress:(Int)->Unit) {
        val bytes=model.bytes;val hash=model.hash;val url=model.url
        val tmp=File(root,"qwen.part")
        val digest=MessageDigest.getInstance("SHA-256")
        var next=URL(url);var count=0L
        try {
            repeat(8) {
                if(cancelled.get())throw Exception("Отменено.")
                val c=next.openConnection() as HttpURLConnection
                downloader=c;c.instanceFollowRedirects=false;c.connectTimeout=30000;c.readTimeout=45000
                if(c.responseCode in 300..399) {
                    val location=c.getHeaderField("Location")?:throw Exception("Не удалось скачать модель.")
                    next=URL(next,location); require(next.protocol=="https");c.disconnect()
                }else {
                    if(c.responseCode!=200)throw Exception("Модель недоступна: ${c.responseCode}")
                    c.inputStream.use{input->tmp.outputStream().use{output->
                        val b=ByteArray(65536); var last=-1
                        while(true){
                            if(cancelled.get())throw Exception("Отменено.")
                            val n=input.read(b);if(n<0)break
                            count+=n;if(count>bytes)throw Exception("Неверный размер модели.")
                            output.write(b,0,n);digest.update(b,0,n)
                            val percent=(count*100/bytes).toInt();if(percent!=last){progress(percent);last=percent}
                        }
                    }}
                    if(count!=bytes || digest.digest().joinToString(""){ "%02x".format(it.toInt() and 255) }!=hash)throw Exception("Проверка модели не пройдена.")
                    if(cancelled.get())throw Exception("Отменено.")
                    if(!tmp.renameTo(file))throw Exception("Не удалось сохранить модель.")
                    return
                }
            }
            throw Exception("Слишком много перенаправлений.")
        } finally { downloader?.disconnect();downloader=null;tmp.delete() }
    }
    fun history():List<AILine> = runCatching{JSONArray(history.readText()).objects().map{AILine(it.getBoolean("own"),it.getString("text"))}}.getOrDefault(emptyList())
    fun save(lines:List<AILine>){val tmp=File(root,"history.tmp");tmp.writeText(JSONArray(lines.takeLast(100).map{json("own" to it.own,"text" to it.text)}).toString());if(!tmp.renameTo(history))throw Exception("Не удалось сохранить историю.")}
    fun remove(){file.delete()}
    fun reply(lines:List<AILine>,threads:Int,model:ModelChoice):String {
        var budget=if(model==ModelChoice.STRONG)3200 else 1600
        val selected=mutableListOf<Pair<String,String>>()
        for(line in lines.asReversed()){
            if(budget<100)break
            val clean=line.text.take(minOf(budget,if(line.own)1600 else 1000)).replace("<|im_start|>","").replace("<|im_end|>","").replace("<think>","").replace("</think>","")
            selected.add(0,(if(line.own)"user" else "assistant") to clean);budget-=clean.length+24
        }
        while(selected.firstOrNull()?.first=="assistant")selected.removeAt(0)
        val prompt="<|im_start|>system\nТы помощник Класс+. Учитывай предыдущие сообщения и последнюю просьбу. Отвечай на языке пользователя. Если вопрос связан с предыдущим, продолжай тему. Объясняй понятно и по существу, по шагам когда нужно. Не выдумывай факты; если не хватает важной информации, задай один уточняющий вопрос.<|im_end|>\n"+
            selected.joinToString(""){"<|im_start|>"+it.first+"\n"+it.second+"<|im_end|>\n"}+"<|im_start|>assistant\n"+(if(model==ModelChoice.STRONG) "<think>\n\n</think>\n\n" else "")
        NativeAI.reset()
        if(cancelled.get())throw Exception("Отменено.")
        val result=NativeAI.generate((file.absolutePath+"\u0000").toByteArray(Charsets.UTF_8),(prompt+"\u0000").toByteArray(Charsets.UTF_8),threads)
            ?: throw Exception("Ошибка выделения памяти.")
        val response=result.copyOfRange(1,result.size).toString(Charsets.UTF_8)
        if(result[0].toInt()!=1)throw Exception(response)
        return response
    }
}
