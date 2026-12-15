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
    var body: some View {
        Form {
            Picker("Раздел",selection: $tasks) { Text("Расписание").tag(false); Text("Домашние задания").tag(true) }.pickerStyle(.segmented)
            if tasks {
                Section("Задания") {
                    if progress.data.homework.isEmpty { Text("Нет заданий").foregroundStyle(.secondary) }
                    ForEach(progress.data.homework) { task in
                        Button {
                            if let i = progress.data.homework.firstIndex(where: { $0.id == task.id }) { progress.data.homework[i].done.toggle() }
                        } label: {
                            HStack {
                                Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading) { Text(task.subject).font(.headline); Text(task.text).font(.subheadline).foregroundStyle(.secondary) }
                            }
                        }.buttonStyle(.plain)
                        .swipeActions { Button("Удалить",role: .destructive) { progress.data.homework.removeAll { $0.id == task.id } } }
                    }
                }
                Section("Добавить задание") {
                    TextField("Предмет",text: $subject)
                    TextField("Что нужно сделать",text: $text,axis: .vertical)
                    Button("Добавить") {
                        progress.data.homework.append(Homework(subject: String(subject.prefix(70)), text: String(text.prefix(350))))
                        subject = ""; text = ""
                    }.disabled(subject.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            } else {
                Section {
                    Picker("День недели",selection:$selectedDay) {
                        Text("Вся неделя").tag(-1)
                        ForEach(0..<7) { Text(weekDays[$0]).tag($0) }
                    }
                    Button("Сегодня") { selectedDay=(Calendar.current.component(.weekday,from:Date()) + 5) % 7 }
                }
                ForEach(0..<7) { index in
                    let lessons = progress.data.lessons.filter { $0.day == index }.sorted { $0.time < $1.time }
                    if selectedDay == -1 || selectedDay == index {
                        Section(weekDays[index]) {
                            if lessons.isEmpty { Text("Нет уроков").foregroundStyle(.secondary) }
                            ForEach(lessons) { lesson in
                                VStack(alignment: .leading) { Text(lesson.subject).font(.headline); Text(lesson.time).foregroundStyle(.secondary) }
                                    .swipeActions { Button("Удалить",role:.destructive) { progress.data.lessons.removeAll { $0.id == lesson.id } } }
                            }
                        }
                    }
                }
                Section("Добавить урок") {
                    Picker("День",selection:$day) { ForEach(0..<7) { Text(weekDays[$0]).tag($0) } }
                    TextField("Предмет",text:$subject)
                    TextField("Время (08:30–09:15)",text:$time)
                    Button("Добавить") {
                        progress.data.lessons.append(Lesson(day:day,subject:String(subject.prefix(70)),time:String(time.prefix(50))))
                        subject = ""; time = ""; selectedDay = day
                    }.disabled(subject.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || time.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
            NavigationLink("Личные заметки") { NotesView(progress: progress) }
            NavigationLink("Калькулятор формул") { FormulaView() }
        }.navigationTitle("Школа").scrollContentBackground(.hidden).background(cpBackground)
            .onChange(of:tasks) { _ in subject = "" }
            .onChange(of:selectedDay) { value in if value >= 0 { day=value } }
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
        }.navigationTitle("Заметки")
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
        }.navigationTitle("Калькулятор формул")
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
