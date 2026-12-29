import SwiftUI
import UserNotifications
import AVFoundation

private let mint=Color(red:0.12,green:0.96,blue:0.62)
private let ink=Color(red:0.042,green:0.06,blue:0.092)
private let panel=Color(red:0.092,green:0.12,blue:0.16)
private func clock(_ d:Date)->String {
    d.formatted(date:.omitted,time:.standard)
}
@MainActor final class Roster:ObservableObject {
    static let shared=Roster()
    @Published var shifts:[Shift] { didSet { Deadlines.schedule(shifts) } }
    private init(){
        shifts=(try? JSONDecoder().decode([Shift].self,from:UserDefaults.standard.data(forKey:"roster") ?? Data())) ?? []
        Deadlines.schedule(shifts)
    }
}
private struct Session:Codable {
    let kind:Kind
    let start:Date
    var timer:Date?
    var finished=[Date]()
    var index:Int { finished.count }
    var steps:[Step] { kind.practice }
    var complete:Bool { index>=steps.count }
    func deadline(_ i:Int)->Date { start.addingTimeInterval(Double(steps[i].offset)) }
}
private final class Alerts:NSObject,UNUserNotificationCenterDelegate {
    static let shared=Alerts()
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void){
        completionHandler([.banner,.sound,.list])
    }
}
@MainActor private final class Practice:ObservableObject {
    @Published var session:Session?
    @Published var notice=""
    @Published var asking=false
    let center=UNUserNotificationCenter.current()
    var photo:URL { URL.applicationSupportDirectory.appendingPathComponent("practice.jpg") }
    init(){
        center.delegate=Alerts.shared
        session=try? JSONDecoder().decode(Session.self,from:UserDefaults.standard.data(forKey:"practice") ?? Data())
    }
    func persist(){
        UserDefaults.standard.set(try? JSONEncoder().encode(session),forKey:"practice")
    }
    func alert(_ id:String,_ title:String,_ deadline:Date) {
        let content=UNMutableNotificationContent()
        content.title=title
        content.body="Open PH Routine to continue your practice run."
        content.sound = .default
        let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,deadline.timeIntervalSinceNow),repeats:false)
        center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger)){ error in
            if let error { DispatchQueue.main.async { self.notice=error.localizedDescription } }
        }
    }
    func begin(_ kind:Kind) async {
        guard !asking,session==nil else{return}
        asking=true
        notice=""
        if (try? await center.requestAuthorization(options:[.alert,.sound])) != true { notice="Alerts are off. Enable notifications in iPhone Settings for sounds." }
        let s=Session(kind:kind,start:Date())
        session=s
        persist()
        alert("due","Due • "+s.steps[0].name,s.deadline(0))
        asking=false
    }
    func startTimer(){
        guard var s=session,s.timer==nil,!s.complete,case .timer(let seconds)=s.steps[s.index].proof else{return}
        let due=Date().addingTimeInterval(Double(seconds))
        s.timer=due
        session=s
        persist()
        alert("timer","Timer finished",due)
    }
    func advance(_ image:UIImage?=nil) {
        guard var s=session,!s.complete else{return}
        switch s.steps[s.index].proof {
        case .timer: guard let due=s.timer,Date()>=due else{return}
        case .photo:
            guard let bytes=image?.jpegData(compressionQuality:0.75) else {return}
            do {
                var directory=photo.deletingLastPathComponent()
                try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                var values=URLResourceValues()
                values.isExcludedFromBackup=true
                try directory.setResourceValues(values)
                try bytes.write(to:photo,options:[.atomic,.completeFileProtection])
                notice=""
            } catch {notice="Could not save the photo. Try again.";return}
        case .confirm: guard FileManager.default.fileExists(atPath:photo.path) else {notice="Photo missing. Reset this test and retry.";return}
        }
        clearAlerts()
        s.finished.append(Date())
        session=s
        persist()
        if !s.complete && s.deadline(s.index)>Date(){alert("due","Due • "+s.steps[s.index].name,s.deadline(s.index))}
    }
    func clearAlerts(){
        center.removePendingNotificationRequests(withIdentifiers:["timer","due"])
        center.removeDeliveredNotifications(withIdentifiers:["timer","due"])
    }
    func reset(){
        if FileManager.default.fileExists(atPath:photo.path){
            do { try FileManager.default.removeItem(at:photo) } catch {notice="Could not remove photo. Try again.";return}
        }
        clearAlerts()
        session=nil
        notice=""
        UserDefaults.standard.removeObject(forKey:"practice")
    }
}
private struct Camera:UIViewControllerRepresentable {
    let finish:(UIImage?)->Void
    func makeCoordinator()->Delegate {Delegate(finish)}
    func makeUIViewController(context:Context)->UIImagePickerController {
        let picker=UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate=context.coordinator
        return picker
    }
    func updateUIViewController(_ controller:UIImagePickerController,context:Context){}
    final class Delegate:NSObject,UIImagePickerControllerDelegate,UINavigationControllerDelegate {
        let done:(UIImage?)->Void
        init(_ done:@escaping (UIImage?)->Void){self.done=done}
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController){done(nil)}
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]){done(info[.originalImage] as? UIImage)}
    }
}
private extension View {
    func card()->some View { self.frame(maxWidth:.infinity,alignment:.leading).padding(20).background(panel,in:RoundedRectangle(cornerRadius:24)) }
}
private struct Primary:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.headline).foregroundStyle(ink).frame(maxWidth:.infinity,minHeight:52).background(mint,in:RoundedRectangle(cornerRadius:16)).opacity(configuration.isPressed ? 0.6:1)
    }
}
@main struct PHApp:App {
    var body:some Scene { WindowGroup{ MainView().preferredColorScheme(.dark).tint(mint) } }
}
private struct MainView:View {
    @ObservedObject var roster=Roster.shared
    @StateObject private var test=Practice()
    @State private var kind=Kind.open
    @State private var camera=false
    @State private var reset=false
    @State private var tab=3
    var body:some View {
        TabView(selection:$tab) {
            WorkTab().tabItem { Label("Routine",systemImage:"checklist") }.tag(3)
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    HStack {
                        Image(systemName:"checkmark.circle").foregroundStyle(mint)
                        Text("PH Routine")
                    }.font(.largeTitle.bold())
                    if let s=test.session {
                        TimelineView(.periodic(from:.now,by:1)) { t in
                            run(s,t.date)
                        }
                        Button("Reset practice and delete photo",role:.destructive){reset=true}.font(.footnote)
                    } else { welcome }
                    if !test.notice.isEmpty { Text(test.notice).foregroundStyle(.orange) }
                }.padding(20)
            }.background(ink).tabItem { Label("Practice",systemImage:"checkmark.circle.fill") }.tag(0)
            NavigationStack {
                List {
                    if roster.shifts.isEmpty {Text("No imported shifts yet. Connect HotSchedules in Settings.")}
                    ForEach(roster.shifts){ shift in
                        VStack(alignment:.leading,spacing:8){
                            Text(shift.kind.rawValue+" shift").font(.headline).foregroundStyle(mint)
                            Text(shift.start.formatted(date:.abbreviated,time:.shortened)+" – "+shift.end.formatted(date:.abbreviated,time:.shortened))
                            Button("Preview practice routine"){
                                kind=shift.kind
                                tab=0
                            }.disabled(test.session != nil)
                        }.padding(.vertical,6)
                    }
                }.navigationTitle("Schedule")
            }.tabItem {Label("Schedule",systemImage:"calendar")}.tag(1)
            NavigationStack {
                Form {
                    SyncPanel()
                    Section("Practice mode"){
                        Text("Deadlines run from the start of practice. Only the current task sends a due alert. Reset practice to delete its photo.")
                        Link("iPhone settings",destination:URL(string:UIApplication.openSettingsURLString)!)
                    }
                }.navigationTitle("Settings")
            }.tabItem {Label("Settings",systemImage:"gearshape.fill")}.tag(2)
        }
        .fullScreenCover(isPresented:$camera){ Camera { image in
            camera=false
            if let image { test.advance(image) }
        }.ignoresSafeArea() }
        .confirmationDialog("Delete this practice run and its photo?",isPresented:$reset,titleVisibility:.visible){
            Button("Delete practice",role:.destructive){test.reset()}
        }
    }
    var welcome:some View {
        VStack(alignment:.leading,spacing:20){
            TimelineView(.periodic(from:.now,by:60)){ t in
                if let s=roster.shifts.first(where:{$0.end>t.date}){
                    VStack(alignment:.leading,spacing:8){
                        Text(s.start<=t.date ? "ON SHIFT":"UP NEXT").foregroundStyle(mint).font(.caption.bold())
                        Text(s.kind.rawValue+" shift").font(.title.bold())
                        Text(s.start.formatted(date:.abbreviated,time:.shortened)+" – "+s.end.formatted(date:.abbreviated,time:.shortened)).foregroundStyle(.secondary)
                        Button("Use this shift for practice"){kind=s.kind}
                    }.card()
                }
            }
            VStack(alignment:.leading,spacing:16){
                Text("PRACTICE   /   03 TASKS").font(.caption.bold()).foregroundStyle(mint)
                Text("Try a routine").font(.title.bold())
                Picker("Shift",selection:$kind){
                    ForEach(Kind.allCases,id:\.self){k in Text(k.rawValue).tag(k)}
                }.pickerStyle(.segmented)
                Text("Test the timer, take a photo and sign off. Practice is separate from the opening checklist.").foregroundStyle(.secondary)
                Button(test.asking ? "Preparing…" : "Start "+kind.rawValue+" practice"){
                    Task { await test.begin(kind) }
                }.buttonStyle(Primary()).disabled(test.asking)
            }.card()
            queue(kind.practice,nil)
        }
    }
    func run(_ s:Session,_ now:Date)->some View {
        VStack(alignment:.leading,spacing:18){
            HStack {
                VStack(alignment:.leading,spacing:6){
                    Text("PRACTICE").font(.caption.bold()).foregroundStyle(mint)
                    Text(s.kind.rawValue+" shift").font(.title.bold())
                }
                Spacer()
                ZStack {
                    Circle().stroke(panel,lineWidth:7)
                    Circle().trim(from:0,to:CGFloat(s.index)/CGFloat(s.steps.count)).stroke(mint,style:StrokeStyle(lineWidth:7,lineCap:.round)).rotationEffect(.degrees(-90))
                    Text("\(s.index)/\(s.steps.count)").font(.headline.monospacedDigit())
                }.frame(width:66,height:66)
            }
            if s.complete {
                Label("Practice complete",systemImage:"checkmark.seal.fill").font(.title2.bold()).foregroundStyle(mint).card()
            } else {
                current(s,now)
            }
            queue(s.steps,s)
        }
    }
    func current(_ s:Session,_ now:Date)->some View {
        let step=s.steps[s.index]
        let due=s.deadline(s.index)
        return VStack(alignment:.leading,spacing:15){
            Text((now>due ? "OVERDUE  •  ":"DUE  •  ")+clock(due)).font(.caption.bold()).foregroundStyle(now>due ? Color.orange:mint)
            Text(step.name).font(.title2.bold())
            Text(step.detail).foregroundStyle(.secondary)
            switch step.proof {
            case .timer:
                if let end=s.timer {
                    if now>=end {
                        Button("Finish check"){test.advance()}.buttonStyle(Primary())
                    } else {
                        Text(end,style:.timer).font(.system(size:48,weight:.bold,design:.rounded)).monospacedDigit().foregroundStyle(mint)
                    }
                } else {
                    Button("Start timer"){test.startTimer()}.buttonStyle(Primary())
                }
            case .photo:
                Button {
                    Task {
                        guard UIImagePickerController.isSourceTypeAvailable(.camera),await AVCaptureDevice.requestAccess(for:.video) else {
                            test.notice="Camera unavailable. Allow Camera in iPhone Settings."
                            return
                        }
                        camera=true
                    }
                } label:{Label("Take photo",systemImage:"camera.fill")}.buttonStyle(Primary())
            case .confirm:
                if let img=UIImage(contentsOfFile:test.photo.path){
                    Image(uiImage:img).resizable().scaledToFit().frame(maxHeight:160).clipShape(RoundedRectangle(cornerRadius:14))
                }
                Button("Confirm completion"){test.advance()}.buttonStyle(Primary())
            }
        }.card()
    }
    func queue(_ steps:[Step],_ s:Session?)->some View {
        VStack(alignment:.leading,spacing:16){
            Text("Task order").font(.headline)
            ForEach(steps.indices,id:\.self){ i in
                let index=s?.index ?? 0
                HStack(spacing:12){
                    Image(systemName:i<index ? "checkmark.circle.fill":(i==index ? "circle.inset.filled":"lock.fill"))
                        .foregroundStyle(i<=index ? mint:Color.gray)
                    VStack(alignment:.leading,spacing:4){
                        Text(steps[i].name).font(.subheadline.bold())
                        if let s, i<index {
                            Text((s.finished[i]>s.deadline(i) ? "Late • ":"Done • ")+clock(s.finished[i])).font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Due by minute \(steps[i].offset/60)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.card()
    }
}

private enum OpeningPlan {
    static var eastern:Calendar {
        var c=Calendar(identifier:.gregorian)
        c.timeZone=TimeZone(identifier:"America/New_York")!
        return c
    }
    static let route=["Disable alarm","Set 10-minute safe timer","Turn on pizza warmers","Turn on fryer","Turn on proofer","Count dough","Prep demand adjustment","Complete Hut Bot"]
    static let daily=["Pan meats","Prep boneless chicken","Prep bone-in chicken","Prep fries","Prep dessert","Take out trash"]
    static let optional: Set<String> = ["Pan meats","Prep dessert","Take out trash"]
    static let delivery=["Put away dry stock","Put away cooler stock","Put away freezer stock"]
    static let extras=["Extra boxes","Prep table & back wall","Clean proofer","Help on cut table","Help on register"]
    static func isTruck(_ weekday:Int)->Bool { [2,5].contains(weekday) }
    static func available(_ weekday:Int)->Bool { ![3,4].contains(weekday) }
}
private struct OpenProgress:Codable {
    var times=[Date]()
    var prepFinished:Date?
    var safe:Date?
    var truck:Bool
    var included=Set<String>()
    var assigned=false
    var completed=Set<String>()
    var dismissal:Date?
    var extra:String?
    var extraDone=false
    var prep:[String] {
        (truck ? OpeningPlan.delivery:[]) + OpeningPlan.daily.filter { !OpeningPlan.optional.contains($0) || included.contains($0) }
    }
}
private struct OpeningTab:View {
    @ObservedObject var roster=Roster.shared
    var body:some View {
        TimelineView(.periodic(from:.now,by:30)) { context in
            let c=OpeningPlan.eastern
            let day=c.startOfDay(for:context.date)
            let shift=roster.shifts.first { $0.kind == .open && c.isDate($0.start,inSameDayAs:day) }
            OpenDay(day:day,shift:shift).id(day).environment(\.timeZone,c.timeZone)
        }
    }
}
private struct OpenDay:View {
    let day:Date
    let shift:Shift?
    let key:String
    let weekday:Int
    @State private var p:OpenProgress
    @State private var warning=""
    @State private var proofCamera=false
    @State private var preview:UIImage?
    @State private var proofIndex=0
    @State private var manual=false
    @State private var confirmReset=false
    @State private var departure:Date
    @State private var extraChoice=OpeningPlan.extras[0]
    init(day:Date,shift:Shift?){
        self.day=day
        self.shift=shift
        let name="opening-"+String(Int(day.timeIntervalSince1970))
        key=name
        let w=OpeningPlan.eastern.component(.weekday,from:day)
        weekday=w
        let saved=try? JSONDecoder().decode(OpenProgress.self,from:UserDefaults.standard.data(forKey:name) ?? Data())
        _p=State(initialValue:saved ?? OpenProgress(truck:OpeningPlan.isTruck(w)))
        _departure=State(initialValue:saved?.dismissal ?? OpeningPlan.eastern.date(bySettingHour:14,minute:0,second:0,of:day)!)
    }
    func save(){
        UserDefaults.standard.set(try? JSONEncoder().encode(p),forKey:key)
        Deadlines.update(day,p)
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18){
                Text("Opening").font(.largeTitle.bold())
                Text(day,format:.dateTime.weekday(.wide).month().day()).foregroundStyle(.secondary)
                if let shift {
                    Label("Open • 8 AM – " + (OpeningPlan.eastern.component(.hour,from:shift.end)==16 ? "4 PM":"5 PM"),systemImage:"sunrise.fill").foregroundStyle(mint)
                } else if !manual && p.times.isEmpty {
                    VStack(alignment:.leading,spacing:14){
                        Text("No opening shift imported for today.").font(.headline)
                        Button("Start a manual opening"){manual=true}.buttonStyle(Primary())
                    }.card()
                } else { Text("Manual opening").foregroundStyle(.secondary) }
                if shift != nil || manual || !p.times.isEmpty {
                    deadlinePanel.task {
                        ProofFiles.removeOld()
                        let center=UNUserNotificationCenter.current()
                        let ok=try? await center.requestAuthorization(options:[.alert,.sound])
                        if ok==true { Deadlines.schedule(Roster.shared.shifts); Deadlines.update(day,p) }
                        else {warning="Enable notifications in Settings for deadline alerts."}
                    }
                    if let target=p.safe { safePanel(target) }
                    if !warning.isEmpty { Text(warning).foregroundStyle(.orange) }
                    route
                    if p.times.count==OpeningPlan.route.count {
                        if OpeningPlan.available(weekday) { assignments }
                        else { Label("John is off today",systemImage:"calendar").card() }
                    } else {
                        Text(OpeningPlan.available(weekday) ? "John’s prep unlocks after Hut Bot.":"John is off today.").foregroundStyle(.secondary)
                    }
                    if !p.times.isEmpty {
                        Button("Reset today’s opening",role:.destructive){confirmReset=true}.font(.footnote)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(20)
        }.background(ink)
        .fullScreenCover(isPresented:$proofCamera){
            Camera { photo in
                proofCamera=false
                if let photo { finish(proofIndex,photo:photo) }
            }.ignoresSafeArea()
        }
        .sheet(isPresented:Binding(get:{preview != nil},set:{if !$0 {preview=nil}})){
            if let preview {
                VStack {
                    Image(uiImage:preview).resizable().scaledToFit()
                    Button("Done"){self.preview=nil}.padding()
                }
            }
        }
        .confirmationDialog("Delete today’s opening photos and reset the opening, timer and assignments?",isPresented:$confirmReset,titleVisibility:.visible){
            Button("Reset opening",role:.destructive){
                do {try ProofFiles.erase(day)} catch {warning="Unable to delete photos. Reset canceled.";return}
                let center=UNUserNotificationCenter.current()
                center.removePendingNotificationRequests(withIdentifiers:[key])
                center.removeDeliveredNotifications(withIdentifiers:[key])
                p=OpenProgress(truck:OpeningPlan.isTruck(weekday))
                warning=""
                save()
            }
        }
    }
    var deadlinePanel:some View {
        TimelineView(.periodic(from:.now,by:10)){ tick in
            VStack(alignment:.leading,spacing:12){
                deadlineRow("Opening",Deadlines.limit(day,false),p.times.count>=8,p.times.last,tick.date)
                if OpeningPlan.available(weekday){
                    Divider()
                    deadlineRow("John’s prep",Deadlines.limit(day,true),p.assigned && p.completed.count==p.prep.count,p.prepFinished,tick.date)
                }
                Text("Eastern time • Optional extras excluded").font(.caption).foregroundStyle(.secondary)
            }.card()
        }
    }
    func deadlineRow(_ title:String,_ due:Date,_ done:Bool,_ stamp:Date?,_ now:Date)->some View {
        let late=done ? (stamp ?? due)>due : now>due
        let status=done ? (stamp==nil ? "Done":(late ? "Finished late":"On time")):(late ? "Overdue":"Due")
        return HStack {
            Text(title).font(.headline)
            Spacer()
            VStack(alignment:.trailing){
                Text(due,style:.time).bold()
                Text(status).font(.caption).foregroundStyle(late ? Color.orange:mint)
                if done, let stamp { Text(stamp,style:.time).font(.caption2) }
            }
        }
    }
    func safePanel(_ target:Date)->some View {
        TimelineView(.periodic(from:.now,by:1)){ tick in
            HStack {
                Image(systemName:"timer")
                Text("Safe timer").font(.headline)
                Spacer()
                if tick.date<target {Text(target,style:.timer).monospacedDigit().multilineTextAlignment(.trailing)}
                else {Text("10 min elapsed").font(.headline)}
            }.foregroundStyle(.orange).card()
        }
    }
    var route:some View {
        VStack(alignment:.leading,spacing:15){
            HStack {
                Text("Front to back").font(.title2.bold())
                Spacer()
                Text("\(p.times.count) / 8").foregroundStyle(mint)
            }
            ProgressView(value:Double(p.times.count),total:8).tint(mint)
            ForEach(OpeningPlan.route.indices,id:\.self){ i in
                let active=i==p.times.count
                let done=i<p.times.count
                HStack {
                    Image(systemName:done ? "checkmark.circle.fill":(active ? "circle":"lock.fill")).frame(width:24)
                    Text(OpeningPlan.route[i])
                    Spacer()
                    if done {
                        if requiresPhoto(i),FileManager.default.fileExists(atPath:ProofFiles.url(day,i).path){
                            Button { preview=UIImage(contentsOfFile:ProofFiles.url(day,i).path) } label:{
                                Image(systemName:"photo").frame(width:44,height:44)
                            }.accessibilityLabel("View proof for "+OpeningPlan.route[i])
                        }
                        Text(p.times[i],style:.time).font(.caption)
                    }
                }.foregroundStyle(done ? mint:(active ? Color.white:Color.gray))
                if active {
                    if requiresPhoto(i) {
                        Text("Photograph only the completed task. Keep people and private details out of frame.").font(.caption).foregroundStyle(.secondary)
                        Button { takeProof(i) } label:{
                            Label("Take completion photo",systemImage:"camera.fill")
                        }.buttonStyle(Primary())
                    } else {
                        Button(i==1 ? "Done • Start 10 minutes":"Mark complete"){finish(i)}.buttonStyle(Primary())
                    }
                }
            }
        }.card()
    }
    func requiresPhoto(_ i:Int)->Bool { (5...7).contains(i) }
    func takeProof(_ i:Int){
        Task { @MainActor in
            guard UIImagePickerController.isSourceTypeAvailable(.camera),
                  await AVCaptureDevice.requestAccess(for:.video) else {
                warning="Camera required. Allow Camera in iPhone Settings → PH Routine."
                return
            }
            proofIndex=i
            proofCamera=true
        }
    }
    func finish(_ index:Int,photo:UIImage?=nil){
        guard index==p.times.count,OpeningPlan.route.indices.contains(index) else{return}
        if requiresPhoto(index){
            guard let data=photo?.jpegData(compressionQuality:0.78) else {warning="No photo saved. Try again.";return}
            do {try ProofFiles.write(data,day,index)}
            catch {warning="Photo could not be saved. Check storage and retry.";return}
        }
        let now=Date()
        p.times.append(now)
        if index==1 {
            let target=now.addingTimeInterval(600)
            p.safe=target
            Task { @MainActor in
                let center=UNUserNotificationCenter.current()
                let allowed=try? await center.requestAuthorization(options:[.alert,.sound])
                guard p.safe==target else{return}
                guard allowed==true else {warning="Alerts disabled. Check the timer here or enable notifications in Settings.";return}
                guard target>Date() else{return}
                let body=UNMutableNotificationContent()
                body.title="PH Routine"
                body.body="Your 10-minute opening timer is complete."
                body.sound = .default
                let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,target.timeIntervalSinceNow),repeats:false)
                do {try await center.add(UNNotificationRequest(identifier:key,content:body,trigger:trigger))}
                catch {warning="Could not schedule the alert. The countdown is still running."}
            }
        }
        save()
    }
    var assignments:some View {
        VStack(alignment:.leading,spacing:16){
            Text("John’s prep").font(.title2.bold())
            if !p.assigned {
                Picker("Prep list",selection:$p.truck){
                    Text("Daily Prep").tag(false)
                    Text("Delivery Day / Prep").tag(true)
                }.pickerStyle(.menu)
                Text("Include if needed").font(.headline)
                ForEach(OpeningPlan.daily.filter { OpeningPlan.optional.contains($0) },id:\.self){ task in
                    Toggle(task,isOn:Binding(get:{p.included.contains(task)},set:{ yes in
                        if yes { p.included.insert(task) } else { p.included.remove(task) }
                        save()
                    }))
                }
                Divider()
                ForEach(p.prep,id:\.self){ task in Label(task,systemImage:"circle").foregroundStyle(.secondary) }
                Button("Assign \(p.prep.count) tasks to John"){p.assigned=true;save()}.buttonStyle(Primary())
            } else {
                Text(p.truck ? "Delivery Day / Prep":"Daily Prep").foregroundStyle(mint)
                ProgressView(value:Double(p.completed.count),total:Double(p.prep.count))
                ForEach(p.prep,id:\.self){ task in
                    let done=p.completed.contains(task)
                    Button {
                        if done {p.completed.remove(task)} else {p.completed.insert(task)}
                        p.prepFinished=p.completed.count==p.prep.count ? Date():nil
                        save()
                    } label:{
                        Label(task,systemImage:done ? "checkmark.circle.fill":"circle")
                            .foregroundStyle(done ? mint:Color.white).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(p.extra != nil)
                }
                if p.completed.isEmpty {
                    Button("Change prep list"){p.assigned=false;save()}
                }
                Divider()
                extras
            }
        }.card().onChange(of:p.truck){_,_ in save()}
    }
    @ViewBuilder var extras:some View {
        Text("Extras").font(.headline)
        if let extra=p.extra {
            Label(extra,systemImage:p.extraDone ? "checkmark.circle.fill":"circle")
            if !p.extraDone {
                Button("Finish extra"){p.extraDone=true;save()}.buttonStyle(Primary())
            }
        } else {
            DatePicker("John’s dismissal",selection:$departure,displayedComponents:.hourAndMinute)
            if p.dismissal != departure {
                Button("Save dismissal time"){p.dismissal=departure;save()}
            }
            if p.completed.count != p.prep.count {
                Text("Finish the assigned list to unlock one extra.").foregroundStyle(.secondary)
            } else if let limit=p.dismissal, limit==departure {
                TimelineView(.periodic(from:.now,by:5)){ tick in
                    if tick.date<limit {
                        VStack(alignment:.leading,spacing:12){
                            Picker("Choose an extra",selection:$extraChoice){
                                ForEach(OpeningPlan.extras,id:\.self){ name in Text(name).tag(name) }
                            }.pickerStyle(.menu)
                            Button("Assign one extra"){
                                guard Date()<limit else{return}
                                p.extra=extraChoice
                                save()
                            }.buttonStyle(Primary())
                        }
                    } else {Text("Dismissal time has passed.").foregroundStyle(.secondary)}
                }
            } else { Text("Confirm John’s dismissal time to assign an extra.").foregroundStyle(.secondary) }
        }
    }
}

private enum WorkLists {
    static let mid = [
        "Clean Wing Street",
        "Filter fryer",
        "Clean and wipe out make-table",
        "Sweep area",
        "Empty dish can",
        "Refill window"
    ]
    static let close = [
        "Shut down oven",
        "Turn off fryer",
        "Turn off fans",
        "Turn off warmers",
        "Turn off proofer",
        "Move all dishes to the back",
        "Throw away all old dough",
        "Move trash and boxes to the back of the store",
        "Sweep floors",
        "Finish prep",
        "Wipe down all prep tables",
        "Wipe down all cut, make and Wing Street tables",
        "Wipe down front counter",
        "Count down register and drop money",
        "Mop floors",
        "Finish dishes",
        "Turn off all lights",
        "Final safety walk",
        "Arm alarm",
        "Lock front door"
    ]
}

private struct WorkTab:View {
    @ObservedObject var roster=Roster.shared
    @State private var overrideKind:Kind?
    var body:some View {
        TimelineView(.periodic(from:.now,by:30)){ tick in
            content(tick.date)
        }.environment(\.timeZone,OpeningPlan.eastern.timeZone)
    }
    func content(_ now:Date)->some View {
        let cal=OpeningPlan.eastern
        let today=cal.startOfDay(for:now)
        let active=roster.shifts.first{$0.start<=now && $0.end>now}
        let previous=roster.shifts.last{$0.start<today && $0.end>=today && $0.end<=now && now.timeIntervalSince($0.end)<7200}
        let todays=roster.shifts.filter{cal.isDate($0.start,inSameDayAs:today)}
        let suggested=active ?? previous ?? todays.first(where:{$0.end>now}) ?? todays.last
        let kind=overrideKind ?? suggested?.kind
        return VStack(spacing:0){
            HStack{
                Text("PH ROUTINE").font(.caption.bold()).foregroundStyle(mint)
                Spacer()
                Menu {
                    Button("Use schedule"){overrideKind=nil}
                    ForEach(Kind.allCases,id:\.self){ option in
                        Button(option.rawValue){overrideKind=option}
                    }
                } label:{
                    HStack {
                        Text(overrideKind == nil ? "Schedule":(overrideKind?.rawValue ?? "Manual"))
                        Image(systemName:"chevron.down")
                    }.font(.subheadline.bold()).frame(minHeight:44)
                }
            }.padding(.horizontal,20)
            if let kind {
                if kind == .open { OpeningTab() }
                else {
                    let matching=roster.shifts.filter{$0.kind==kind && ($0.start>=today || $0.end>=today)}
                    let running=matching.first { $0.start<=now && $0.end>now }
                    let recent=matching.last { $0.start<today && $0.end<=now && now.timeIntervalSince($0.end)<7200 }
                    let sameDay=matching.filter { cal.isDate($0.start,inSameDayAs:today) }
                    let next=sameDay.first { $0.end>now }
                    let shift=running ?? recent ?? next ?? sameDay.last
                    let afterMidnight=kind == .close && cal.component(.hour,from:now)<3
                    let fallback=afterMidnight ? today.addingTimeInterval(-3600):today
                    let day=cal.startOfDay(for:shift?.start ?? fallback)
                    let key="tasks-"+kind.rawValue+"-"+String(Int(day.timeIntervalSince1970))+"-"+(shift?.id ?? "manual")
                    ShiftBoard(kind:kind,shift:shift,day:day,key:key).id(key)
                }
            } else {
                VStack(alignment:.leading,spacing:18){
                    Text("Choose a shift").font(.largeTitle.bold())
                    Text("No shift imported for today. Start a checklist manually.").foregroundStyle(.secondary)
                    ForEach(Kind.allCases,id:\.self){ option in
                        Button(option.rawValue){overrideKind=option}.buttonStyle(Primary())
                    }
                    Spacer()
                }.padding(20)
            }
        }.background(ink)
    }
}
private struct TaskRecord:Codable {
    let date:Date
    let skipped:Bool
}
private struct ShiftBoard:View {
    let kind:Kind
    let shift:Shift?
    let day:Date
    let key:String
    let tasks:[String]
    @State private var records:[TaskRecord]
    @State private var undo=false
    @State private var manualEnd:Date?
    @State private var draftEnd:Date
    @State private var alertNote=""
    var midEnd:Date? {shift?.end ?? manualEnd}
    init(kind:Kind,shift:Shift?,day:Date,key:String){
        self.kind=kind
        self.shift=shift
        self.day=day
        self.key=key
        tasks=kind == .mid ? WorkLists.mid:WorkLists.close
        let saved=try? JSONDecoder().decode([TaskRecord].self,from:UserDefaults.standard.data(forKey:key) ?? Data())
        let end=UserDefaults.standard.object(forKey:key+".end") as? Date
        _manualEnd=State(initialValue:end)
        _draftEnd=State(initialValue:end ?? OpeningPlan.eastern.date(bySettingHour:17,minute:0,second:0,of:day)!)
        _records=State(initialValue:Array((saved ?? []).prefix(tasks.count)))
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18){
                Text(kind == .mid ? "Mid-Shift":"Closing").font(.largeTitle.bold())
                Text(day,format:.dateTime.weekday(.wide).month().day()).foregroundStyle(.secondary)
                if let shift {
                    HStack {
                        Text(shift.start,style:.time)
                        Text("–")
                        Text(shift.end,style:.time)
                        if !OpeningPlan.eastern.isDate(shift.start,inSameDayAs:shift.end){Text("next day")}
                    }.font(.subheadline).foregroundStyle(mint)
                } else {Text("Manual shift").foregroundStyle(.secondary)}
                if kind == .mid { midPanel }
                let index=records.count
                VStack(alignment:.leading,spacing:14){
                    ProgressView(value:Double(index),total:Double(tasks.count)).tint(mint)
                    if index<tasks.count {
                        Text("TASK \(index+1) OF \(tasks.count)").font(.caption.bold()).foregroundStyle(mint)
                        Text(tasks[index]).font(.title2.bold())
                        Button("Mark complete"){advance(index,false)}.buttonStyle(Primary()).disabled(kind == .mid && midEnd==nil)
                        if kind == .mid && index==tasks.count-1 {
                            Button("Not applicable"){advance(index,true)}.disabled(midEnd==nil).frame(maxWidth:.infinity,minHeight:44)
                        }
                    } else {
                        Label("Checklist complete",systemImage:"checkmark.circle.fill").font(.title2.bold()).foregroundStyle(mint)
                        Text("\(records.filter{!$0.skipped}.count) done • \(records.filter{$0.skipped}.count) not applicable")
                    }
                    if index>0 {
                        Button("Undo last entry"){undo=true}.font(.subheadline)
                    }
                }.card()
                VStack(alignment:.leading,spacing:16){
                    ForEach(tasks.indices,id:\.self){ i in
                        HStack(alignment:.top,spacing:12){
                            Text(String(format:"%02d",i+1)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(tasks[i]).frame(maxWidth:.infinity,alignment:.leading)
                            if i<records.count {
                                if records[i].skipped { Text("N/A").font(.caption) }
                                else {Text(records[i].date,style:.time).font(.caption)}
                            } else {Image(systemName:i==index ? "circle":"lock.fill").font(.caption)}
                        }.foregroundStyle(i<index ? mint:(i==index ? Color.white:Color.gray))
                    }
                }.card()
            }.frame(maxWidth:.infinity,alignment:.leading).padding(20)
        }.confirmationDialog("Reopen the last task?",isPresented:$undo,titleVisibility:.visible){
            Button("Undo last entry",role:.destructive){
                if !records.isEmpty {records.removeLast();save()}
            }
        }
    }
    func advance(_ index:Int,_ skip:Bool){
        guard records.count==index,index<tasks.count,!skip || (kind == .mid && index==tasks.count-1) else{return}
        records.append(TaskRecord(date:Date(),skipped:skip))
        save()
    }
    func save(){
        UserDefaults.standard.set(try? JSONEncoder().encode(records),forKey:key)
        refreshMid()
    }
    func refreshMid(){
        if kind == .mid,let end=midEnd {
            MidDeadline.update(key,end,records.count)
        }
    }
    var midPanel:some View {
        VStack(alignment:.leading,spacing:10){
            if shift == nil {
                DatePicker("Shift ends",selection:$draftEnd,in:day...day.addingTimeInterval(36*3600),displayedComponents:[.date,.hourAndMinute])
                if manualEnd != draftEnd {
                    Button("Save end time"){
                        let c=OpeningPlan.eastern
                        let end=c.dateInterval(of:.minute,for:draftEnd)?.start ?? draftEnd
                        draftEnd=end
                        manualEnd=end
                        UserDefaults.standard.set(end,forKey:key+".end")
                        MidDeadline.update(key,end,records.count)
                    }
                }
            }
            if let end=midEnd {
                let due=MidDeadline.due(end)
                TimelineView(.periodic(from:.now,by:5)){ tick in
                    let complete=records.count==tasks.count
                    let last=records.last(where:{!$0.skipped})?.date ?? tick.date
                    let late=(complete ? last:tick.date)>due
                    HStack {
                        VStack(alignment:.leading){
                            Text("CHECKLIST DUE").font(.caption.bold())
                            Text(due,format:.dateTime.weekday(.abbreviated).hour().minute()).font(.title3.bold())
                        }
                        Spacer()
                        Text(complete ? (late ? "Finished late":"On time") : (late ? "Overdue":"Pending"))
                            .foregroundStyle(late ? Color.orange:mint)
                    }
                }
                Text("One hour before shift end • No photos").font(.caption).foregroundStyle(.secondary)
            } else {Text("Save the end time to set the deadline.").font(.footnote)}
            if !alertNote.isEmpty {Text(alertNote).foregroundStyle(.orange).font(.footnote)}
        }.card().task {
            let center=UNUserNotificationCenter.current()
            let ok=try? await center.requestAuthorization(options:[.alert,.sound])
            if ok==true {
                MidDeadline.refresh(Roster.shared.shifts)
                refreshMid()
                alertNote=""
            } else {alertNote="Enable notifications for deadline alerts."}
        }
    }
}

private enum ProofFiles {
    static var root:URL {URL.applicationSupportDirectory.appendingPathComponent("OpeningProof",isDirectory:true)}
    static func folder(_ day:Date)->URL {root.appendingPathComponent(String(Int(day.timeIntervalSince1970)),isDirectory:true)}
    static func url(_ day:Date,_ i:Int)->URL {folder(day).appendingPathComponent("task-\(i).jpg")}
    static func write(_ bytes:Data,_ day:Date,_ i:Int)throws{
        var dir=folder(day)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var values=URLResourceValues()
        values.isExcludedFromBackup=true
        try dir.setResourceValues(values)
        try bytes.write(to:url(day,i),options:[.atomic,.completeFileProtection])
    }
    static func erase(_ day:Date)throws{
        if FileManager.default.fileExists(atPath:folder(day).path){try FileManager.default.removeItem(at:folder(day))}
    }
    static func removeOld(){
        let cal=OpeningPlan.eastern
        guard let cutoff=cal.date(byAdding:.day,value:-7,to:cal.startOfDay(for:Date())),
              let dirs=try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) else{return}
        for dir in dirs {
            if let t=Double(dir.lastPathComponent), t<=cutoff.timeIntervalSince1970 {try? FileManager.default.removeItem(at:dir)}
        }
    }
}
private enum Deadlines {
    static func limit(_ day:Date,_ john:Bool)->Date {
        OpeningPlan.eastern.date(bySettingHour:john ? 14:10,minute:john ? 0:30,second:0,of:day)!
    }
    static func schedule(_ shifts:[Shift]){
        MidDeadline.refresh(shifts)
        ProofFiles.removeOld()
        let c=OpeningPlan.eastern
        let today=c.startOfDay(for:Date())
        let days=Set(shifts.filter{$0.kind == .open && $0.start>=today}.map{c.startOfDay(for:$0.start)})
        let prefs=UserDefaults.standard
        let old=prefs.array(forKey:"deadlineDays") as? [Date] ?? []
        for d in old where !days.contains(d) {
            let key="opening-"+String(Int(d.timeIntervalSince1970))
            if d==today,let data=prefs.data(forKey:key),let saved=try? JSONDecoder().decode(OpenProgress.self,from:data),!saved.times.isEmpty {continue}
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[key+"-prep",key+"-route"])
        }
        prefs.set(Array(days),forKey:"deadlineDays")
        for d in days {
            let key="opening-"+String(Int(d.timeIntervalSince1970))
            let saved=try? JSONDecoder().decode(OpenProgress.self,from:prefs.data(forKey:key) ?? Data())
            update(d,saved ?? OpenProgress(truck:OpeningPlan.isTruck(c.component(.weekday,from:d))))
        }
    }
    static func update(_ day:Date,_ p:OpenProgress){
        let center=UNUserNotificationCenter.current()
        let c=OpeningPlan.eastern
        let key="opening-"+String(Int(day.timeIntervalSince1970))
        for john in [false,true] {
            let id=key+(john ? "-prep":"-route")
            let done=john ? (!OpeningPlan.available(c.component(.weekday,from:day)) || (p.assigned && p.completed.count==p.prep.count)) : p.times.count>=OpeningPlan.route.count
            if done {
                center.removePendingNotificationRequests(withIdentifiers:[id])
                center.removeDeliveredNotifications(withIdentifiers:[id])
                continue
            }
            let due=limit(day,john)
            guard due>Date() else{continue}
            let content=UNMutableNotificationContent()
            content.title=john ? "John’s prep is due":"Opening checklist is due"
            content.body=john ? "Check the assigned prep list.":"Review unfinished opening tasks."
            content.sound = .default
            let components=c.dateComponents([.calendar,.timeZone,.year,.month,.day,.hour,.minute,.second],from:due)
            let trigger=UNCalendarNotificationTrigger(dateMatching:components,repeats:false)
            center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger),withCompletionHandler:nil)
        }
    }
}

private enum MidDeadline {
    static func due(_ end:Date)->Date { end.addingTimeInterval(-3600) }
    static func refresh(_ shifts:[Shift]){
        let prefs=UserDefaults.standard
        let previous=prefs.stringArray(forKey:"midAlertKeys") ?? []
        var keys=[String]()
        for s in shifts where s.kind == .mid && s.end>Date() {
            let d=OpeningPlan.eastern.startOfDay(for:s.start)
            let k="tasks-"+Kind.mid.rawValue+"-"+String(Int(d.timeIntervalSince1970))+"-"+s.id
            keys.append(k)
            let saved=try? JSONDecoder().decode([TaskRecord].self,from:prefs.data(forKey:k) ?? Data())
            update(k,s.end,saved?.count ?? 0)
        }
        let stale=previous.filter{!keys.contains($0)}.map{"midDue-"+$0}
        if !stale.isEmpty {UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:stale)}
        prefs.set(keys,forKey:"midAlertKeys")
    }
    static func update(_ key:String,_ end:Date,_ count:Int){
        let id="midDue-"+key
        let center=UNUserNotificationCenter.current()
        let deadline=due(end)
        if count>=WorkLists.mid.count || deadline<=Date() {
            center.removePendingNotificationRequests(withIdentifiers:[id])
            if count>=WorkLists.mid.count {center.removeDeliveredNotifications(withIdentifiers:[id])}
            return
        }
        let content=UNMutableNotificationContent()
        content.title="Mid-Shift checklist due"
        content.body="One hour left in your shift. Review unfinished tasks."
        content.sound = .default
        let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,deadline.timeIntervalSinceNow),repeats:false)
        center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger),withCompletionHandler:nil)
    }
}
