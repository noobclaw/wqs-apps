import SwiftUI

struct Ruler: View {
    @EnvironmentObject var s:Studio
    let title:String
    @Binding var value:Double
    @State private var text=""
    @FocusState private var focus:Bool
    private var editableValue:String { s.unit==2 ? Measure.decimal(value*25.4) : s.dim(value) }
    var body:some View {
        let delta=s.unit==2 ? 1/25.4 : 1/16.0
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                TextField("",text:$text,prompt:Text(s.dim(value)).foregroundColor(.primary)).multilineTextAlignment(.trailing)
                    .font(.headline.monospaced()).keyboardType(s.unit==2 ? .decimalPad : .numbersAndPunctuation)
                    .autocorrectionDisabled().focused($focus)
                    .frame(minWidth:100).onChange(of:focus) { _,v in
                        text=v ? editableValue : ""
                    }.onChange(of:text) { _,v in
                        if focus,v != editableValue,let n=Measure.parse(v,s.unit), n.isFinite, n>=0,n<=10000 { value=n }
                    }
            }
            HStack {
                Button { value=max(0,value-delta); focus=false } label:{ Image(systemName:"minus.circle") }
                Canvas { c,size in
                    for i in 0...32 {
                        let x=size.width*CGFloat(i)/32
                        let h:CGFloat=i%8==0 ? 20 : (i%4==0 ? 14 : 8)
                        c.fill(Path(CGRect(x:x,y:0,width:i==16 ? 3 : 1,height:h)),with:.color(i==16 ? .blue : .secondary))
                    }
                }.frame(height:22)
                Text("±"+s.dim(delta)).font(.caption.monospaced())
                Button { value=min(10000,value+delta); focus=false } label:{ Image(systemName:"plus.circle") }
            }.font(.title3).buttonStyle(.borderless)
        }.padding(.vertical,5)
    }
}
struct Dimensions:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var store:Store
    @State private var preview:Plan?
    var t:Words { s.words }
    var draft:Binding<Room> { $s.draft }
    var body:some View {
        NavigationStack {
            Form {
                Picker("",selection:$s.page) {
                    ForEach(0..<3,id:\.self) { i in Text(t(["tile","grout","room"][i])).tag(i) }
                }.pickerStyle(.segmented)
                if s.page==0 {
                    Ruler(title:t("width"),value:draft.b)
                    Ruler(title:t("length"),value:draft.l)
                    Ruler(title:t("depth"),value:draft.depth)
                } else if s.page==1 {
                    Ruler(title:t("joint"),value:draft.g)
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:88))]) {
                        ForEach(joints,id:\.self) { v in
                            Button(s.dim(v)) { s.draft.g=v }.buttonStyle(.bordered).monospaced()
                        }
                    }
                } else { roomFields }
                if let p=preview {
                    if p.slivers>0 {
                        Label("\(p.slivers) \(t("slivers")) < 25%",systemImage:"exclamationmark.triangle")
                            .listRowBackground(Color.orange.opacity(0.18))
                    }
                } else if !s.draft.valid { Text(t("invalid")).foregroundStyle(.red) }
                if s.r.isSample { Label(t("sample")+" → "+t("duplicate"),systemImage:"doc.on.doc") }
            }
            .navigationTitle(t("dimensions")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button(t("cancel")) { s.panel=nil } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(t("done")) { s.submit(s.draft,store.pro) }.disabled(!s.draft.valid)
                }
                ToolbarItemGroup(placement:.keyboard) {
                    Spacer(); Button(t("done")) { dismissKeyboard() }
                }
            }
            .task(id:s.draft) {
                let r=s.draft
                guard r.valid else { preview=nil; return }
                let p=await Task.detached { Geometry.compute(r) }.value
                if !Task.isCancelled { preview=p }
            }
        }
    }
    private func vertexBinding(_ i:Int)->Binding<P> {
        Binding(get:{
            guard s.draft.vertices.indices.contains(i) else { return P(0,0) }
            return s.draft.vertices[i]
        },set:{ point in
            guard s.draft.vertices.indices.contains(i) else { return }
            s.draft.vertices[i]=point
        })
    }
    private func holeBinding(_ i:Int)->Binding<Hole> {
        Binding(get:{
            guard s.draft.holes.indices.contains(i) else { return Hole(name:"",x:0,y:0,w:0,h:0) }
            return s.draft.holes[i]
        },set:{ hole in
            guard s.draft.holes.indices.contains(i) else { return }
            s.draft.holes[i]=hole
        })
    }
    @ViewBuilder var roomFields:some View {
        TextField(t("name"),text:draft.name)
        if s.draft.shape==3 {
            ForEach(s.draft.vertices.indices,id:\.self) { i in
                let vertex=vertexBinding(i)
                Section("\(t("vertex")) \(i+1)") {
                    Ruler(title:"X",value:vertex.x)
                    Ruler(title:"Y",value:vertex.y)
                    Button(t("delete"),role:.destructive) {
                        dismissKeyboard()
                        guard s.draft.vertices.count>3, s.draft.vertices.indices.contains(i) else { return }
                        s.draft.vertices.remove(at:i)
                    }.disabled(s.draft.vertices.count<=3)
                }
            }
            Button("+ "+t("vertex")) { s.draft.vertices.append(P(0,s.draft.h/2)) }
            .onChange(of:s.draft.vertices) {
                s.draft.w=s.draft.vertices.map(\.x).max() ?? 0
                s.draft.h=s.draft.vertices.map(\.y).max() ?? 0
            }
        } else {
            Ruler(title:t("width"),value:draft.w)
            Ruler(title:t("length"),value:draft.h)
            if s.draft.shape != 0 {
                Ruler(title:t("hole")+" · "+t("width"),value:draft.notchW)
                Ruler(title:t("hole")+" · "+t("length"),value:draft.notchH)
            }
        }
        ForEach(s.draft.holes.indices,id:\.self) { i in
            let hole=holeBinding(i)
            Section(t("hole")) {
                TextField(t("name"),text:hole.name)
                Ruler(title:"X",value:hole.x)
                Ruler(title:"Y",value:hole.y)
                Ruler(title:t("width"),value:hole.w)
                Ruler(title:t("length"),value:hole.h)
                Button(t("delete"),role:.destructive) {
                    dismissKeyboard()
                    guard s.draft.holes.indices.contains(i) else { return }
                    s.draft.holes.remove(at:i)
                }
            }
        }
    }
}
func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
}
