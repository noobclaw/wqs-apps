import SwiftUI
import StoreKit
import os

enum Panel: String, Identifiable {
    case dimensions, settings, share, unlock, privacy, terms, language, units, cutlist
    var id:String { rawValue }
}
@MainActor final class Studio: ObservableObject {
    @Published var book: Binder
    @Published var plans=[String:Plan]()
    @Published var tab=0
    @Published var panel: Panel?
    @Published var alert=""
    @Published var file: URL?
    @Published var pending: Binder?
    @Published var draft=Room()
    @Published var page=0
    @Published var exporting=false
    private let storage: Storage
    private let queue=DispatchQueue(label:"TileGrid.save")
    private let saveGeneration=OSAllocatedUnfairLock(initialState:0)
    private var revision=0
    private var work:Task<[String:Plan],Never>?
    private var start:Double?
    private var clock: ReviewClock
    private var now:Double { Date().timeIntervalSince1970 }
    var r: Room { book.room }
    var words: Words { Words(book.lang) }
    var plan: Plan? { plans[r.id] }
    var unit: Int { book.unit }
    func dim(_ value:Double)->String { Measure.show(value,unit) }

    init() {
        let root=URL.applicationSupportDirectory.appendingPathComponent("TileGrid")
        storage=Storage(file:root.appendingPathComponent("rooms.json"))
        let lang=Bundle.preferredLocalizations(from:languages).first ?? "en"
        book=storage.recover() ?? Binder(lang:lang)
        clock=(UserDefaults.standard.data(forKey:"review").flatMap { try? JSONDecoder().decode(ReviewClock.self,from:$0) }) ?? ReviewClock(first:Date().timeIntervalSince1970)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fresh") { book=Binder() }
        if ProcessInfo.processInfo.arguments.contains("-large-test") { book.lang="de" }
        #endif
        start=now
        calculate()
    }
    func active(_ isActive:Bool) {
        if let start { clock.active+=max(0,now-start) }
        start=isActive ? now : nil
        UserDefaults.standard.set(try? JSONEncoder().encode(clock),forKey:"review")
    }
    func milestone() {
        active(true)
        guard clock.due(now) else { return }
        clock.last=now; active(true); alert="rate"
    }
    func calculate() {
        revision+=1
        let version=revision, rooms=book.rooms
        let old=plans
        work?.cancel()
        let calculation=Task.detached(priority:.userInitiated) {
            var result=[String:Plan]()
            for room in rooms {
                if Task.isCancelled { break }
                if let p=old[room.id],let reused=p.updated(room) { result[room.id]=reused }
                else { result[room.id]=Geometry.compute(room) }
            }
            return result
        }
        work=calculation
        Task {
            let results=await calculation.value
            if version==revision { plans=results }
        }
    }
    func save(_ b:Binder, milestone:Bool=false) {
        guard b.valid else { alert="invalid"; return }
        book=b; calculate()
        let generation=saveGeneration.withLock { value in
            value+=1
            return value
        }
        queue.async { [storage,saveGeneration,weak self] in
            guard milestone || saveGeneration.withLock({ $0==generation }) else { return }
            do {
                try storage.write(b)
                if milestone && Geometry.compute(b.room).tiles.count>1 {
                    DispatchQueue.main.async { self?.milestone() }
                }
            } catch { DispatchQueue.main.async { self?.alert="error" } }
        }
    }
    func change(_ action:(inout Room)->Void) {
        var b=book, room=r
        action(&room); b.put(room); save(b)
    }
    func edit(_ page:Int,_ modify:(inout Room)->Void = { _ in }) {
        var room=r
        if r.isSample {
            room.id=UUID().uuidString; room.isSample=false; room.name=words.title(r)
        }
        modify(&room); draft=room; self.page=page; panel = .dimensions
    }
    func submit(_ room:Room,_ pro:Bool,finish:Bool=true) {
        var b=book; b.put(room)
        guard b.valid else { alert="invalid"; return }
        guard b.allows(pro) else { panel = .unlock; return }
        if finish { panel=nil; tab=0 }
        save(b,milestone:finish)
    }
    func export(_ pdf:Bool,_ pro:Bool) {
        if pdf && !pro { panel = .unlock; return }
        guard let p=plan,p.room==r,!exporting else { return }
        exporting=true
        let b=book, t=words
        Task {
            defer { exporting=false }
            do {
                file=try await Task.detached {
                    let data=try pdf ? Drawing.pdf(p,t,b.unit) : JSONEncoder().encode(b)
                    var folder=URL.cachesDirectory.appendingPathComponent("TileGrid")
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    var values=URLResourceValues()
                    values.isExcludedFromBackup = true
                    try folder.setResourceValues(values)
                    var url=folder.appendingPathComponent(pdf ? "TileGrid.pdf" : "TileGrid.json")
                    try data.write(to:url,options:.atomic)
                    try url.setResourceValues(values)
                    return url
                }.value
            } catch { alert="error" }
        }
    }
}
