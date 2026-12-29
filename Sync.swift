import SwiftUI
import AppIntents
import Security

private struct Feed: Decodable {
    struct Week: Decodable {
        struct Row: Decodable { let key:String; let start,end:Date }
        let from,until:Date
        let shifts:[Row]
    }
    let weeks:[Week]?
    let error:String?
}
private struct Problem: LocalizedError {
    let errorDescription:String?
    init(_ message:String){errorDescription=message}
}
private enum Credential {
    static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"PHRoutineSync",kSecAttrAccount as String:"hot"]
    }
    static func save(_ key:String) throws {
        guard key.count >= 32 else {throw Problem("Enter at least 32 random characters.")}
        var q=query
        let attrs:[String:Any]=[kSecValueData as String:Data(key.utf8),kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        q.merge(attrs){ _,new in new }
        let result=SecItemAdd(q as CFDictionary,nil)
        if result == errSecDuplicateItem {
            guard SecItemUpdate(query as CFDictionary,attrs as CFDictionary)==errSecSuccess else {throw Problem("Key update failed.")}
        } else if result != errSecSuccess {throw Problem("Keychain unavailable.")}
    }
    static func read() throws -> Data {
        var q=query
        q[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data else {throw Problem("Save the sync key in Settings first.")}
        return data
    }
}
@MainActor private enum Importer {
    static var busy=false
    static func endpoint(_ value:String) throws -> URL {
        guard value.range(of:"^https://script[.]google[.]com/macros/s/[A-Za-z0-9_-]+/exec$",options:.regularExpression) != nil, let u=URL(string:value) else {throw Problem("Enter the Google deployment URL ending in /exec.")}
        return u
    }
    static func run() async throws {
        guard !busy else {throw Problem("Already syncing.")}
        busy=true
        defer {busy=false}
        let prefs=UserDefaults.standard
        do {
            var req=URLRequest(url:try endpoint(prefs.string(forKey:"syncURL") ?? ""),timeoutInterval:22)
            req.httpMethod="POST"
            req.httpBody=try Credential.read()
            req.setValue("text/plain",forHTTPHeaderField:"Content-Type")
            let (data,_)=try await URLSession.shared.data(for:req)
            let dec=JSONDecoder()
            dec.dateDecodingStrategy = .millisecondsSince1970
            guard let feed=try? dec.decode(Feed.self,from:data) else {throw Problem("Check the web app deployment and access settings.")}
            guard let weeks=feed.weeks else {throw Problem(feed.error ?? "No recent schedule found. Existing shifts kept.")}
            if weeks.isEmpty {
                prefs.set("Checked \(Date().formatted()) • No new schedules",forKey:"syncNote")
                return
            }
            var rows=Roster.shared.shifts.filter{$0.end > Date()}
            for week in weeks {
                guard (590000...620000).contains(week.until.timeIntervalSince(week.from)),
                      week.shifts.allSatisfy({$0.key.hasPrefix("hs-") && $0.start >= week.from && $0.start < week.until && $0.end > $0.start}) else {throw Problem("Invalid week. Existing shifts kept.")}
                rows.removeAll { $0.start >= week.from && $0.start < week.until }
                rows += week.shifts.filter{$0.end>Date()}.map{Shift(id:$0.key,start:$0.start,end:$0.end)}
            }
            guard Set(rows.map{$0.id}).count == rows.count else {throw Problem("Duplicate shift IDs.")}
            rows.sort{$0.start<$1.start}
            prefs.set(try JSONEncoder().encode(rows),forKey:"roster")
            Roster.shared.shifts=rows
            prefs.set("Synced \(Date().formatted()) • \(rows.count) shifts",forKey:"syncNote")
        } catch {
            prefs.set("Sync failed • "+error.localizedDescription,forKey:"syncNote")
            throw error
        }
    }
}
struct SyncPHRoutine: AppIntent {
    static var title: LocalizedStringResource = "Sync PH Routine"
    static var openAppWhenRun: Bool = false
    @MainActor func perform() async throws -> some IntentResult {
        try await Importer.run()
        return .result()
    }
}
struct SyncPanel: View {
    @State private var url=UserDefaults.standard.string(forKey:"syncURL") ?? ""
    @AppStorage("syncNote") var note="No sync yet"
    @State private var secret=""
    @State private var working=false
    var body: some View {
        Section("HotSchedules • Gmail") {
            TextField("Google web app URL",text:$url).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("Sync key • leave blank to reuse",text:$secret)
            Button(working ? "Syncing…" : "Save settings") {
                working=true
                Task { @MainActor in
                    defer { working=false }
                    do {
                        url=url.trimmingCharacters(in:.whitespacesAndNewlines)
                        _ = try Importer.endpoint(url)
                        if !secret.isEmpty {try Credential.save(secret);secret=""}
                        _ = try Credential.read()
                        UserDefaults.standard.set(url,forKey:"syncURL")
                        note="Saved • Schedule Monday 11:59 PM Eastern in Shortcuts"
                    } catch { note=error.localizedDescription }
                }
            }.disabled(working)
            Text(note).font(.footnote)
        }
    }
}
