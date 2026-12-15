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
data class Device(val total:Long,val free:Long,val disk:Long,val hot:Boolean) {
    val blocked get()= total<1800 || free<350 || hot
    val weak get()=total<3800 || free<900
}
class LocalAI(private val context:Context) {
    private val root=File(context.filesDir,"ai").apply{mkdirs()}
    private val file=File(root,"qwen.gguf")
    private val history=File(root,"history.json")
    private val cancelled=AtomicBoolean(false)
    @Volatile private var downloader:HttpURLConnection?=null
    companion object {
        const val bytes=428730208L
        const val hash="7671c0c304e6ce5a7fc577bcb12aba01e2c155cc2efd29b2213c95b18edaf6ed"
        const val url="https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/12145bd1d629190a4d44254073650877954d02c9/qwen2.5-0.5b-instruct-q4_0.gguf"
    }
    fun installed()=file.length()==bytes
    fun device():Device {
        val memory=ActivityManager.MemoryInfo()
        (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(memory)
        val power=context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return Device(memory.totalMem/1048576,memory.availMem/1048576,root.usableSpace,
            Build.VERSION.SDK_INT>=29 && power.currentThermalStatus>=PowerManager.THERMAL_STATUS_SEVERE)
    }
    fun reset(){cancelled.set(false)}
    fun cancel(){cancelled.set(true);downloader?.disconnect();runCatching{NativeAI.cancel()}}
    fun download(progress:(Int)->Unit) {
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
    fun reply(lines:List<AILine>,threads:Int):String {
        var budget=1000
        val selected=mutableListOf<AILine>()
        for(line in lines.asReversed()){if(line.text.length>budget)break;selected.add(0,line);budget-=line.text.length}
        val prompt="<|im_start|>system\nТы школьный помощник Класс+. Отвечай на языке пользователя. Если не знаешь ответ, скажи об этом.<|im_end|>\n"+
            selected.joinToString(""){"<|im_start|>"+(if(it.own)"user" else "assistant")+"\n"+it.text.replace("<|im_start|>","").replace("<|im_end|>","")+"<|im_end|>\n"}+"<|im_start|>assistant\n"
        NativeAI.reset()
        if(cancelled.get())throw Exception("Отменено.")
        val result=NativeAI.generate((file.absolutePath+"\u0000").toByteArray(Charsets.UTF_8),(prompt+"\u0000").toByteArray(Charsets.UTF_8),threads)
            ?: throw Exception("Ошибка выделения памяти.")
        val response=result.copyOfRange(1,result.size).toString(Charsets.UTF_8)
        if(result[0].toInt()!=1)throw Exception(response)
        return response
    }
}
