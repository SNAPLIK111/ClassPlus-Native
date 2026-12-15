import SwiftUI

let weekDays = ["Понедельник","Вторник","Среда","Четверг","Пятница","Суббота","Воскресенье"]
struct SchoolView: View {
    @ObservedObject var progress: LocalProgress
    @State private var tasks = false
    @State private var subject = ""
    @State private var text = ""
    @State private var day = (Calendar.current.component(.weekday,from:Date()) + 5) % 7
    @State private var selectedDay = (Calendar.current.component(.weekday,from:Date()) + 5) % 7
    @State private var time = ""
    @State private var deleting:UUID?
    @State private var deletingTask=false
    private var today:Int{(Calendar.current.component(.weekday,from:Date())+5)%7}
    var body: some View {
        ScrollView{
            VStack(alignment:.leading,spacing:10){
                HStack(spacing:6){
                    chip("Расписание",!tasks){tasks=false}
                    chip("Задания",tasks){tasks=true}
                }
                if tasks {homeworkPanel} else {schedulePanel}
                NavigationLink { NotesView(progress:progress) } label:{GlassMenuRow(title:"Личные заметки",subtitle:"На устройстве",icon:"note.text")}.buttonStyle(.plain)
                NavigationLink { FormulaView() } label:{GlassMenuRow(title:"Калькулятор формул",subtitle:"Квадратные уравнения",icon:"function")}.buttonStyle(.plain)
            }.padding(16)
        }.background(GlassBackdrop()).navigationTitle("Школа")
        .onChange(of:tasks){_ in subject=""}
        .onChange(of:selectedDay){value in if value>=0{day=value}}
        .alert("Удалить запись?",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}})){
            Button("Отмена",role:.cancel){deleting=nil}
            Button("Удалить",role:.destructive){
                if let id=deleting {
                    if deletingTask{progress.data.homework.removeAll{$0.id==id}}
                    else{progress.data.lessons.removeAll{$0.id==id}}
                };deleting=nil
            }
        }
    }
    private func chip(_ label:String,_ active:Bool,action:@escaping ()->Void)->some View {
        Button(action:action){
            Text(label).font(.system(size:14,weight:.medium)).foregroundStyle(active ? cpAccent:cpMuted)
                .frame(maxWidth:.infinity,minHeight:44).glassSurface(17,selected:active)
        }.buttonStyle(.plain)
    }
    private var homeworkPanel:some View {
        VStack(alignment:.leading,spacing:10){
            if progress.data.homework.isEmpty{Text("Нет заданий").foregroundStyle(cpMuted).frame(maxWidth:.infinity,alignment:.leading).padding(16).glassSurface(18)}
            ForEach(progress.data.homework){task in
                HStack(spacing:10){
                    Button{if let i=progress.data.homework.firstIndex(where:{$0.id==task.id}){progress.data.homework[i].done.toggle()}}label:{Image(systemName:task.done ? "checkmark.circle.fill":"circle").font(.title2).foregroundStyle(cpAccent)}.buttonStyle(.plain)
                    VStack(alignment:.leading,spacing:3){Text(task.subject).font(.headline);Text(task.text).font(.subheadline).foregroundStyle(cpMuted)}
                    Spacer();Button{deletingTask=true;deleting=task.id}label:{Image(systemName:"trash").foregroundStyle(cpMuted)}.buttonStyle(.plain).accessibilityLabel("Удалить задание")
                }.padding(12).glassSurface(18)
            }
            Text("Добавить задание").font(.headline).padding(.top,6)
            TextField("Предмет",text:$subject).glassField()
            TextField("Что нужно сделать",text:$text,axis:.vertical).glassField()
            Button("Добавить задание"){
                let s=subject.trimmingCharacters(in:.whitespacesAndNewlines),t=text.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !s.isEmpty,!t.isEmpty else{return}
                progress.data.homework.append(Homework(subject:String(s.prefix(70)),text:String(t.prefix(350))));subject="";text=""
            }.buttonStyle(GlassPrimaryStyle()).disabled(subject.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty||text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
    }
    private var schedulePanel:some View {
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:6){chip("Сегодня",selectedDay==today){selectedDay=today};chip("Вся неделя",selectedDay == -1){selectedDay = -1}}
            Picker("День недели",selection:$selectedDay){
                Text("Вся неделя").tag(-1)
                ForEach(0..<7){Text(weekDays[$0]).tag($0)}
            }.pickerStyle(.menu).frame(maxWidth:.infinity,alignment:.leading).glassField()
            ForEach(0..<7){index in
                if selectedDay == -1 || selectedDay==index {
                    let lessons=progress.data.lessons.filter{$0.day==index}.sorted{$0.time<$1.time}
                    Text(weekDays[index]).font(.headline)
                    if lessons.isEmpty{Text("Нет уроков").foregroundStyle(cpMuted).frame(maxWidth:.infinity,alignment:.leading).padding(16).glassSurface(18)}
                    ForEach(lessons){lesson in
                        HStack{
                            VStack(alignment:.leading,spacing:4){Text(lesson.subject).font(.headline);Text(lesson.time).font(.subheadline).foregroundStyle(cpMuted)}
                            Spacer();Button{deletingTask=false;deleting=lesson.id}label:{Image(systemName:"trash").foregroundStyle(cpMuted)}.buttonStyle(.plain).accessibilityLabel("Удалить урок")
                        }.padding(12).glassSurface(18)
                    }
                }
            }
            Text("Добавить урок").font(.headline).padding(.top,6)
            Picker("День",selection:$day){ForEach(0..<7){Text(weekDays[$0]).tag($0)}}.pickerStyle(.menu).frame(maxWidth:.infinity,alignment:.leading).glassField()
            TextField("Предмет",text:$subject).glassField()
            TextField("Время (08:30–09:15)",text:$time).glassField()
            Button("Добавить урок"){
                let s=subject.trimmingCharacters(in:.whitespacesAndNewlines),t=time.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !s.isEmpty,!t.isEmpty else{return}
                progress.data.lessons.append(Lesson(day:day,subject:String(s.prefix(70)),time:String(t.prefix(50))))
                subject="";time="";selectedDay=day
            }.buttonStyle(GlassPrimaryStyle()).disabled(subject.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty||time.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
    }
}
struct NotesView: View {
    @ObservedObject var progress: LocalProgress
    @State private var draft = ""
    var body: some View {
        Form {
            Section("Новая заметка") {
                TextField("Текст",text:$draft,axis:.vertical)
                Button("Сохранить") { progress.data.notes.insert(Note(text:String(draft.prefix(1000))),at:0); draft = "" }
                    .disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            Section("На этом устройстве") {
                ForEach(progress.data.notes) { note in
                    VStack(alignment:.leading) { Text(note.text); Text(note.date,style:.date).font(.caption).foregroundStyle(.secondary) }
                        .swipeActions { Button("Удалить",role:.destructive) { progress.data.notes.removeAll { $0.id == note.id } } }
                }
            }
        }.scrollContentBackground(.hidden).background(GlassBackdrop()).navigationTitle("Заметки")
    }
}
struct FormulaView: View {
    @State private var a = ""
    @State private var b = ""
    @State private var c = ""
    @State private var result = ""
    var body: some View {
        Form {
            Section("ax² + bx + c = 0") {
                TextField("a",text:$a).keyboardType(.numbersAndPunctuation)
                TextField("b",text:$b).keyboardType(.numbersAndPunctuation)
                TextField("c",text:$c).keyboardType(.numbersAndPunctuation)
                Button("Вычислить",action:solve)
            }
            if !result.isEmpty { Text(result).textSelection(.enabled) }
        }.scrollContentBackground(.hidden).background(GlassBackdrop()).navigationTitle("Калькулятор формул")
    }
    private func solve() {
        let values = [a,b,c].compactMap { Double($0.replacingOccurrences(of:",",with:".")) }
        guard values.count == 3, values.allSatisfy({ $0.isFinite && abs($0) <= 1e12 }) else { result = "Введите три числа."; return }
        let aa=values[0],bb=values[1],cc=values[2]
        guard aa != 0 else { result = "Коэффициент a не должен быть нулём."; return }
        let d = bb*bb-4*aa*cc
        if d < 0 { result = "D = \(d). Действительных корней нет." }
        else if d == 0 { result = "D = 0; x = \(-bb/(2*aa))" }
        else { result = "D = \(d)\nx₁ = \((-bb+sqrt(d))/(2*aa))\nx₂ = \((-bb-sqrt(d))/(2*aa))" }
    }
}
