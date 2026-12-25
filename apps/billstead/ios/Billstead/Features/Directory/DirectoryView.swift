import SwiftUI
import UniformTypeIdentifiers

struct DirectoryView: View {
    @Environment(DocumentStore.self) private var repo
    @Environment(StoreManager.self) private var store
    @State private var clients = true
    @State private var search = ""
    @State private var paywall = false
    @State private var importing = false
    @State private var file: SharedFile?
    @State private var entry: Entry?
    private struct Entry: Identifiable {
        var id = UUID()
        var client = ClientRecord()
        var item = CatalogItem()
    }
    var body: some View {
        List {
            Picker(tr("Clients & items"),selection:$clients) {
                Text(tr("Clients")).tag(true)
                Text(tr("Items")).tag(false)
            }.pickerStyle(.segmented)
            if clients {
                ForEach(repo.data.clients.filter { matches($0.name + " " + $0.email) }) { c in
                    Button { entry = Entry(client:c) } label: { LabeledContent(c.name,value:c.email) }
                        .swipeActions {
                            Button(tr("Delete"),role:.destructive) { repo.update { $0.clients.removeAll { $0.id == c.id } } }
                        }
                }
            } else {
                ForEach(repo.data.catalog.filter { matches($0.name) }) { item in
                    Button { entry = Entry(item:item) } label: {
                        LabeledContent(item.name,value:item.rate.money(repo.data.profile.currency) + " " + item.unit)
                    }.swipeActions {
                        Button(tr("Delete"),role:.destructive) { repo.update { $0.catalog.removeAll { $0.id == item.id } } }
                    }
                }
            }
            Section {
                Button(tr("Export CSV")) {
                    do { file = try SharedFile(CSV.directory(repo.data,clients:clients),name:clients ? "clients.csv" : "catalog.csv") }
                    catch { repo.problem = .storage }
                }
                Button(tr("Import CSV")) { if store.unlocked { importing = true } else { paywall = true } }
            }
        }.navigationTitle(tr("Clients & items")).navigationBarTitleDisplayMode(.inline)
            .searchable(text:$search)
            .toolbar {
                Button {
                    if !store.unlocked && (clients ? repo.data.clients.count >= 5 : repo.data.catalog.count >= 10) {
                        paywall = true
                    } else { entry = Entry() }
                } label: { Image(systemName:"plus") }.accessibilityLabel(tr(clients ? "Add client" : "Add item"))
            }
            .sheet(isPresented:$paywall) { PaywallView() }
            .sheet(item:$file) { ActivitySheet(item:$0.url) }
            .sheet(item:$entry) { value in
                EntryForm(value:value,clients:clients) { edited in
                    repo.update { ledger in
                        if clients {
                            ledger.clients.removeAll { $0.id == edited.client.id }
                            ledger.clients.insert(edited.client,at:0)
                        } else {
                            ledger.catalog.removeAll { $0.id == edited.item.id }
                            ledger.catalog.insert(edited.item,at:0)
                        }
                    }
                    entry = nil
                }
            }
            .fileImporter(isPresented:$importing,allowedContentTypes:[.commaSeparatedText]) { result in
                if case .success(let url) = result {
                    repo.update { try CSV.merge(readExternal(url),clients:clients,into:&$0) }
                }
            }
    }
    private func matches(_ text:String) -> Bool { search.blank || text.localizedCaseInsensitiveContains(search) }
    private struct EntryForm: View {
        @State var value: Entry
        let clients: Bool
        var save: (Entry) -> Void
        var body: some View {
            NavigationStack {
                Form {
                    if clients {
                        TextField(tr("Client"),text:$value.client.name)
                        TextField(tr("Email"),text:$value.client.email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                        TextField(tr("Address"),text:$value.client.address,axis:.vertical)
                    } else {
                        TextField(tr("Description"),text:$value.item.name)
                        NumberField(title:"Rate",value:$value.item.rate)
                        TextField(tr("Unit"),text:$value.item.unit)
                    }
                }.toolbar {
                    Button(tr("Save")) { save(value) }.disabled(clients ? value.client.name.blank : value.item.name.blank)
                }
            }
        }
    }
}
