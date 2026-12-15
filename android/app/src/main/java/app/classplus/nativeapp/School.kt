package app.classplus.nativeapp

import android.app.AlertDialog
import android.graphics.Color
import android.widget.ArrayAdapter
import android.widget.LinearLayout
import android.widget.Spinner
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Calendar
import java.util.Locale
import kotlin.math.sqrt

private val days=listOf("Понедельник","Вторник","Среда","Четверг","Пятница","Суббота","Воскресенье")
private fun schoolToday()=(Calendar.getInstance().get(Calendar.DAY_OF_WEEK)+5)%7
internal fun MainActivity.showSchool(homework:Boolean=false,selectedDay:Int=schoolToday()){
    setup("school","Школа",false)
    val (_,list)=scroller(root);list.setPadding(dp(16),dp(8),dp(16),dp(16))
    fun chip(label:String,selected:Boolean,run:()->Unit)=small(label,run).apply{background=glassPanel(17,selected);setTextColor(if(selected)accent else secondary);textSize=14f}
    fun choiceRow(a:android.view.View,b:android.view.View){
        val r=row();listOf(a,b).forEach{r.addView(it,LinearLayout.LayoutParams(0,dp(44),1f).apply{setMargins(dp(3),dp(3),dp(3),dp(3))})};list.addView(r);space(list,8)
    }
    choiceRow(chip("Расписание",!homework){showSchool(false,selectedDay)},chip("Задания",homework){showSchool(true,selectedDay)})
    if(homework){
        val rows=progress.rows("homework")
        if(rows.isEmpty())center(list,"Нет заданий")
        rows.forEachIndexed{i,j->
            val r=row().apply{background=glassPanel(18);setPadding(dp(8),dp(8),dp(8),dp(8))}
            val button=small(if(j.optBoolean("done"))"✓" else "○"){j.put("done",!j.optBoolean("done"));progress.saveRows("homework",rows);showSchool(true,selectedDay)}
            r.addView(button)
            val col=col();col.addView(txt(j.optString("subject"),17,Color.WHITE,true));col.addView(txt(j.optString("text"),14,secondary))
            r.addView(col,LinearLayout.LayoutParams(0,-2,1f));r.addView(small("Удалить"){confirmDelete{rows.removeAt(i);progress.saveRows("homework",rows);showSchool(true,selectedDay)}});list.addView(r);space(list)
        }
        val subject=edit("Предмет");val text=edit("Что нужно сделать")
        list.addView(subject);space(list);list.addView(text);space(list)
        list.addView(action("Добавить задание"){val s=subject.text.toString().trim();val t=text.text.toString().trim();if(s.isNotEmpty()&&t.isNotEmpty()){rows.add(json("subject" to s.take(70),"text" to t.take(350),"done" to false));progress.saveRows("homework",rows);showSchool(true,selectedDay)}else alert("Заполните предмет и задание.")})
    }else{
        val rows=progress.rows("lessons")
        choiceRow(chip("Сегодня",selectedDay==schoolToday()){showSchool(false,schoolToday())},chip("Вся неделя",selectedDay==-1){showSchool(false,-1)})
        val dayLabels=listOf("Вся неделя")+days
        val dayFilter=Spinner(this).apply{
            adapter=ArrayAdapter(this@showSchool,android.R.layout.simple_spinner_dropdown_item,dayLabels)
            setSelection(selectedDay+1,false)
            onItemSelectedListener=object:android.widget.AdapterView.OnItemSelectedListener{
                override fun onNothingSelected(parent:android.widget.AdapterView<*>?) {}
                override fun onItemSelected(parent:android.widget.AdapterView<*>?,view:android.view.View?,position:Int,id:Long){
                    if(position-1!=selectedDay&&screen=="school")showSchool(false,position-1)
                }
            }
        }
        list.addView(dayFilter);space(list,8)
        days.forEachIndexed{d,day->
            if(selectedDay!=-1&&selectedDay!=d)return@forEachIndexed
            val matching=rows.withIndex().filter{it.value.optInt("day")==d}.sortedBy{it.value.optString("time")}
            list.addView(txt(day,18,Color.WHITE,true))
            if(matching.isEmpty())list.addView(txt("Нет уроков",14,secondary).apply{background=glassPanel(18);setPadding(dp(15),dp(18),dp(15),dp(18))})
            matching.forEach{(i,j)->
                val r=row().apply{background=glassPanel(18);setPadding(dp(12),dp(9),dp(8),dp(9))};val col=col();col.addView(txt(j.optString("subject"),16,Color.WHITE,true));col.addView(txt(j.optString("time"),14,secondary))
                r.addView(col,LinearLayout.LayoutParams(0,-2,1f));r.addView(small("Удалить"){confirmDelete{rows.removeAt(i);progress.saveRows("lessons",rows);showSchool(false,selectedDay)}});list.addView(r);space(list)
            }
        }
        val day=Spinner(this).apply{adapter=ArrayAdapter(this@showSchool,android.R.layout.simple_spinner_dropdown_item,days);setSelection(if(selectedDay<0)schoolToday() else selectedDay)}
        val subject=edit("Предмет");val time=edit("Время (08:30–09:15)")
        space(list,12);list.addView(txt("Добавить урок",18,Color.WHITE,true));list.addView(day);list.addView(subject);space(list);list.addView(time);space(list)
        list.addView(action("Добавить урок"){val s=subject.text.toString().trim();val t=time.text.toString().trim();if(s.isNotEmpty()&&t.isNotEmpty()){rows.add(json("day" to day.selectedItemPosition,"subject" to s.take(70),"time" to t.take(50)));progress.saveRows("lessons",rows);showSchool(false,day.selectedItemPosition)}else alert("Заполните поля.")})
    }
    space(list,20);item(list,"Личные заметки","На устройстве","≡"){showNotes()};item(list,"Калькулятор формул","Квадратные уравнения","∑"){showFormula()}
    tabs("school")
}
private fun MainActivity.confirmDelete(run:()->Unit){AlertDialog.Builder(this).setMessage("Удалить запись?").setNegativeButton("Отмена",null).setPositiveButton("Удалить"){_,_->run()}.show()}
internal fun MainActivity.showNotes(){
    setup("notes","Заметки");val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(12))
    val rows=progress.rows("notes");val draft=edit("Новая заметка")
    list.addView(draft);space(list);list.addView(action("Сохранить"){val t=draft.text.toString().trim();if(t.isNotEmpty()){rows.add(0,json("text" to t.take(1000),"date" to SimpleDateFormat("dd.MM.yyyy",Locale.getDefault()).format(Date())));progress.saveRows("notes",rows);showNotes()}else alert("Введите текст.")});space(list)
    rows.forEachIndexed{i,j->val r=row();val c=col();c.addView(txt(j.optString("text")));c.addView(txt(j.optString("date"),12,secondary));r.addView(c,LinearLayout.LayoutParams(0,-2,1f));r.addView(small("Удалить"){confirmDelete{rows.removeAt(i);progress.saveRows("notes",rows);showNotes()}});list.addView(r);space(list)}
}
internal fun MainActivity.showFormula(){
    setup("formulas","Калькулятор формул");val (_,list)=scroller(root);list.setPadding(dp(16),dp(12),dp(16),dp(12))
    list.addView(txt("ax² + bx + c = 0",24,Color.WHITE,true));space(list)
    val fields=listOf(edit("a"),edit("b"),edit("c"));fields.forEach{list.addView(it);space(list)}
    val result=txt("",17)
    list.addView(action("Вычислить"){
        val v=fields.map{it.text.toString().replace(',','.').toDoubleOrNull()}
        if(v.any{it==null||!it.isFinite()||kotlin.math.abs(it)>1e12}){result.text="Введите три числа.";return@action}
        val a=v[0]!!;val b=v[1]!!;val c=v[2]!!
        if(a==0.0){result.text="Коэффициент a не должен быть нулём.";return@action}
        val d=b*b-4*a*c
        result.text=when{d<0->"D = $d. Действительных корней нет.";d==0.0->"D = 0; x = ${-b/(2*a)}";else->"D = $d\nx₁ = ${(-b+sqrt(d))/(2*a)}\nx₂ = ${(-b-sqrt(d))/(2*a)}"}
    });space(list);list.addView(result)
}
