import SwiftUI

struct Comparator: View {
    let job: UUID
    let first, last: Photo?
    let originalVisit, returnVisit: Int
    let side: Bool
    let height: CGFloat
    @EnvironmentObject var store: Journal
    @EnvironmentObject var prefs: Preferences
    @State var fraction: CGFloat = 0.5
    var t: Catalog { prefs.t }
    @ViewBuilder func pane(_ photo: Photo?) -> some View {
        if let photo { Evidence(url:store.disk.url(job,photo),marks:photo.marks,limit:1200) }
        else { Color.rule.overlay(Image(systemName:"camera").font(.title).foregroundStyle(Color.steel)) }
    }
    func badge(_ visit: Int,_ photo: Photo?) -> some View {
        let date = photo.map { " · "+t.visitDay($0.time).uppercased(with:t.locale) } ?? ""
        return Text(t("visit").uppercased()+" \(visit)"+date).font(.mono(11)).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.75).padding(7).background(Color.blackInk,in:RoundedRectangle(cornerRadius:7))
    }
    func stamp(_ key: String,_ p: Photo?) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Label(t(key),systemImage:"lock.fill").font(.subheadline.bold())
            Text(p.map { String(utc($0.time).dropFirst(11).prefix(8))+" UTC" } ?? "—")
                .font(.mono(13)).foregroundStyle(Color.slate)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body: some View {
        VStack(spacing:height < 250 ? 7 : 10) {
            GeometryReader { g in
                ZStack(alignment:.top) {
                    if side {
                        HStack(spacing:2) { pane(first); pane(last) }
                    } else {
                        pane(last)
                        pane(first).mask(alignment:.leading) { Rectangle().frame(width:g.size.width*fraction) }
                        Rectangle().fill(Color.safety).frame(width:3).overlay {
                            Image(systemName:"chevron.left.chevron.right").font(.footnote.bold())
                                .foregroundStyle(Color.blackInk).frame(width:40,height:40)
                                .background(Color.safety,in:Circle()).overlay(Circle().stroke(.white,lineWidth:2))
                        }.position(x:g.size.width*fraction,y:g.size.height/2)
                    }
                    HStack { badge(originalVisit,first); Spacer(); badge(returnVisit,last) }.padding(11)
                }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:4).onChanged { value in
                    fraction = max(0.04,min(0.96,value.location.x/g.size.width))
                },including:side ? .none : .all)
                .accessibilityElement().accessibilityLabel(t("compare")).accessibilityIdentifier("curtain")
                .accessibilityAdjustableAction { direction in fraction = min(0.96,max(0.04,fraction+(direction == .increment ? 0.1 : -0.1))) }
            }.frame(height:height).clipShape(RoundedRectangle(cornerRadius:16))
            HStack { stamp("original",first); Divider(); stamp("follow",last) }.fixedSize(horizontal:false,vertical:true)
        }
    }
}

struct Recheck: View {
    let job: Job
    @Binding var modal: Surface?
    @Binding var editing: Issue?
    @EnvironmentObject var billing: Billing
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var store: Journal
    @State var index = 0
    @State var side = false
    @State var byTrade = false
    @State var adding = false
    @State var requireProof = false
    @State var before = 0
    @State var after = 0
    @State private var noteDraft: (id: UUID, text: String)?
    @State private var writer = DraftWriter()
    @Environment(\.scenePhase) private var phase
    var t: Catalog { prefs.t }
    var groups: [String] { byTrade ? job.trades : job.rooms }
    func group(_ value: String) -> [Issue] {
        job.queue.filter { (byTrade ? $0.trade : $0.room) == value }
    }
    var queue: [Issue] { groups.flatMap(group) }
    var navigator: some View {
        Menu {
            Picker("",selection:Binding(get:{ byTrade },set:{ groupByTrade in
                guard writer.flush() else { return }
                let selected = queue.isEmpty ? nil : queue[position].id
                byTrade = groupByTrade
                index = queue.firstIndex { $0.id == selected } ?? 0
            })) {
                Text(t("room")).tag(false)
                Text(t("trade")).tag(true)
            }.pickerStyle(.inline)
            startVisit
            ForEach(groups,id:\.self) { name in
                let members = group(name)
                if !members.isEmpty {
                    Section(t.field(name)) {
                        ForEach(members) { item in
                            Button(item.tag+"  "+t.field(item.title)) {
                                guard writer.flush() else { return }
                                index = queue.firstIndex(where:{ $0.id == item.id }) ?? 0
                            }
                        }
                    }
                }
            }
        } label: {
            Text("\(queue.isEmpty ? 0 : position+1) / \(queue.count)").font(.mono(14))
                .foregroundStyle(Color.ink).frame(minWidth:44,minHeight:44)
        }
    }
    var allowed: Bool { store.data.canCheck(job,pro:billing.isPro) }
    var position: Int { max(0,min(index,queue.count-1)) }
    func save(_ id: UUID, _ mutate: (inout Round) -> Void) throws {
        guard allowed else { throw FieldError.pro }
        try store.edit(job.id) { try $0.updatePending(id,mutate) }
    }
    func noteBinding(_ item: Issue) -> Binding<String> {
        Binding(get:{
            if let draft = noteDraft, draft.id == item.id { return draft.text }
            return item.pending?.note ?? ""
        },set:{ text in
            noteDraft = (item.id,text)
            writer.schedule { [store, jobID = job.id, id = item.id] in
                store.run { try store.edit(jobID) { current in
                    try current.updatePending(id) { $0.note = text }
                } }
            }
        })
    }
    func finish(_ item: Issue,_ state: StateCode) {
        guard writer.flush() else { return }
        guard allowed else { modal = .pro; return }
        let saved = store.job?.items.first { $0.id == item.id }
        if state == .reopened && saved?.pending?.hasProof != true {
            adding = true
            requireProof = true
            return
        }
        if store.run({ try store.resolve(item.id,job:job.id,state:state,recheck:true,pro:billing.isPro) }) {
            noteDraft = nil
            index = state == .verified ? position : (position+1)%max(1,queue.count)
            adding = false
        }
    }
    var body: some View {
        GeometryReader { viewport in
            let available = viewport.size.height
            workbench(compact:available < 650, photoHeight:min((viewport.size.width-32)/1.16,
                        max(180,available - (available < 650 ? 392 : 418))))
        }
    }

    private func workbench(compact: Bool, photoHeight: CGFloat) -> some View {
        VStack(spacing:compact ? 6 : 9) {
            HStack(spacing:4) {
                Text(t("recheck")).font(.system(size:compact ? 28 : 31,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength:0)
                if !billing.isPro {
                    Button { modal = .pro } label: {
                        Text(allowed ? t("preview") : "Pro").font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
                            .foregroundStyle(Color.steel).padding(.horizontal,10).padding(.vertical,5)
                            .background(Color.steel.opacity(0.09),in:Capsule())
                    }
                }
                Button { if writer.flush() { index = position-1 } } label: { Image(systemName:"chevron.left").frame(width:32,height:44) }.disabled(position == 0)
                navigator
                Button { if writer.flush() { index = position+1 } } label: { Image(systemName:"chevron.right").frame(width:32,height:44) }
                    .disabled(position+1 >= queue.count)
            }.padding(.top,compact ? 2 : 6)
            Divider()
            if !queue.isEmpty {
                let item = queue[position]
                ScrollView {
                    VStack(alignment:.leading,spacing:compact ? 8 : 12) {
                        HStack {
                            VStack(alignment:.leading,spacing:6) {
                                Text(item.tag+"   "+t.field(item.room)+"  /  "+t.field(item.trade))
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.steel)
                                Text(item.title.isEmpty ? t("draft") : t.field(item.title)).font(.system(size:22,weight:.bold))
                            }.onTapGesture {
                                if writer.flush() { editing = store.job?.items.first { $0.id == item.id } }
                            }
                            Spacer()
                            Button { side.toggle() } label: {
                                HStack(spacing:0) {
                                    ForEach([false,true],id:\.self) { value in
                                        Image(systemName:value ? "rectangle.split.2x1" : "rectangle.lefthalf.filled")
                                            .foregroundStyle(value == side ? Color.surface : .slate).frame(width:36,height:34)
                                            .background(value == side ? Color.ink : .surface,in:RoundedRectangle(cornerRadius:7))
                                    }
                                }.panel(3).frame(minHeight:44)
                            }.accessibilityIdentifier("switchMode").accessibilityLabel(t("compare"))
                        }
                        comparison(item,height:photoHeight)
                        VStack(alignment:.leading,spacing:6) {
                            Text("V\(item.first.visit)  /  "+t("note").uppercased()).font(.mono(12)).foregroundStyle(Color.steel)
                            if !item.first.note.isEmpty {
                                Text(t.field(item.first.note)).font(compact ? .footnote : .subheadline)
                                    .fixedSize(horizontal:false,vertical:true).accessibilityIdentifier("inspectionNote")
                            }
                            if !job.archived && allowed {
                                HStack(spacing:8) {
                                    HStack(spacing:6) {
                                        Image(systemName:"pencil").foregroundStyle(Color.steel)
                                        TextField(t("follow"),text:noteBinding(item),axis:.vertical)
                                            .lineLimit(1...5).id(item.id)
                                    }.font(.subheadline).padding(.horizontal,10).frame(minHeight:40)
                                        .background(Color.concrete,in:RoundedRectangle(cornerRadius:10))
                                    if !adding {
                                        Button { adding = true } label: {
                                            Label(t("proof"),systemImage:"plus")
                                                .font(.footnote.bold()).foregroundStyle(Color.steel)
                                                .padding(.horizontal,12).frame(height:34)
                                                .background(Color.steel.opacity(0.10),in:Capsule())
                                                .frame(minHeight:44)
                                        }.fixedSize()
                                    }
                                }
                                if adding {
                                    PhotoTools(job:job.id,photos:item.pending?.photos ?? [],
                                        prepare:{ writer.flush() && store.run { try save(item.id) { _ in } } }) { photos in
                                            try save(item.id) { $0.photos = photos }
                                        }.id(item.id)
                                }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).panel(compact ? 10 : 14)
                    }
                }.scrollDismissesKeyboard(.interactively)
                .onChange(of:item.id) { _,_ in before = 0; after = 0; adding = false; noteDraft = nil }
                if !job.archived {
                    HStack {
                        Button { finish(item,.reopened) } label: { Label(t("reopen"),systemImage:"arrow.uturn.left").action(.rgb(0xd1342f)) }.accessibilityIdentifier("reopen")
                        Button { finish(item,.verified) } label: { Label(t("verify"),systemImage:"checkmark").action(.verifyFill) }
                    }.buttonStyle(.plain).padding(.bottom,compact ? 6 : 10)
                }
            } else {
                ContentUnavailableView(t("empty"),systemImage:"checkmark.seal")
                startVisit
            }
        }.padding(.horizontal,16)
            .onDisappear { writer.flush() }
            .onChange(of:phase) { _,value in if value != .active { writer.flush() } }
            .alert(t("proof"),isPresented:$requireProof) {
                Button(t("ok")) {}
            } message: { Text(t("proofNeeded")) }
    }
    @ViewBuilder var startVisit: some View {
        if !job.archived {
            Button(t("start")+" \(job.visit+1)") {
                guard writer.flush() else { return }
                guard billing.isPro || job.sample || (allowed && job.visit == 1) else { modal = .pro; return }
                store.run { try store.edit(job.id) { $0.visit += 1 } }
            }.frame(minHeight:44)
        }
    }
    func comparison(_ issue: Issue, height: CGFloat) -> some View {
        let first = issue.first.photos, last = issue.proof?.photos ?? []
        return VStack {
            Comparator(job:job.id,first:first.indices.contains(before) ? first[before] : first.first,
                last:last.indices.contains(after) ? last[after] : last.first,originalVisit:issue.first.visit,
                returnVisit:issue.proof?.visit ?? max(job.visit,issue.latest.visit+1),side:side,
                height:side ? min(height,220) : height)
            if first.count > 1 || last.count > 1 {
                HStack {
                    if first.count > 1 { Button("◀  \(before+1)/\(first.count)") { before = (before+1)%first.count } }
                    Spacer()
                    if last.count > 1 { Button("\(after+1)/\(last.count)  ▶") { after = (after+1)%last.count } }
                }
            }
        }
    }
}
