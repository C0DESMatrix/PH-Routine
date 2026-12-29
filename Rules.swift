import Foundation

enum Kind:String, Codable, CaseIterable {
    case open = "Open", mid = "Mid", close = "Close"
    static func classify(_ start:Date,_ end:Date) -> Kind {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(identifier:"America/New_York")!
        func minutes(_ d:Date)->Int {cal.component(.hour,from:d)*60+cal.component(.minute,from:d)}
        let a=minutes(start), b=minutes(end)
        let days=cal.dateComponents([.day],from:cal.startOfDay(for:start),to:cal.startOfDay(for:end)).day
        if days == 0 && a == 480 && [960,1020].contains(b) {return .open}
        if days == 1 && [960,1020].contains(a) && b == 15 {return .close}
        return .mid
    }
}
struct Shift: Codable,Identifiable {
    let id:String
    let start,end:Date
    var kind:Kind { Kind.classify(start,end) }
}
struct Step {
    enum Proof { case timer(Int),photo,confirm }
    let name,detail:String
    let offset:Int
    let proof:Proof
}
extension Kind {
    var practice:[Step] {
        [
          Step(name:"Check your station",detail:"Start a 30-second timer. Wait for it to finish before continuing.",offset:60,proof:.timer(30)),
          Step(name:"Capture a test photo",detail:"Photograph a clear surface. Keep people, receipts and screens out of the picture.",offset:120,proof:.photo),
          Step(name:"Confirm the check",detail:"Review your test photo and confirm the station check is complete.",offset:180,proof:.confirm)
        ]
    }
}
