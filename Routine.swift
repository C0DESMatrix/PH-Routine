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
    @Published var shifts:[Shift]
    private init(){
        shifts=(try? JSONDecoder().decode([Shift].self,from:UserDefaults.standard.data(forKey:"roster") ?? Data())) ?? []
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
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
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
    @State private var tab=0
    var body:some View {
        TabView(selection:$tab) {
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
            }.background(ink).tabItem { Label("Routine",systemImage:"checkmark.circle.fill") }.tag(0)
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
                Text("Test the timer, take a photo and sign off. All three shifts use this sample until your real routines are ready.").foregroundStyle(.secondary)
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
