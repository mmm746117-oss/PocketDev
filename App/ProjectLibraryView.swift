import SwiftUI
import UniformTypeIdentifiers

struct ProjectLibraryView:View {
    let documents:URL
    let current:String
    let open:(String)->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var names:[String]=[]
    @State private var name=""
    @State private var error=""
    @State private var importing=false
    @State private var busy=false
    var body:some View {
        NavigationStack {
            Form {
                Section("Projects") {
                    ForEach(names,id:\.self){item in
                        Button {
                            if open(item){dismiss()}
                            else {error="Save your changes and stop any running program before switching."}
                        } label:{
                            HStack{Label(item,systemImage:"folder");Spacer();if item==current{Image(systemName:"checkmark").foregroundStyle(.secondary)}}
                        }.disabled(item==current || busy)
                    }
                }
                Section("New project") {
                    TextField("Project name",text:$name).autocorrectionDisabled()
                    Button("Create empty project"){create()}.disabled(!ProjectLibrary.validName(name) || busy)
                    Button("Import folder from Files"){importing=true}.disabled(!ProjectLibrary.validName(name) || busy)
                    Text("Import creates a separate copy. Up to 2,000 visible entries and 64 MiB; individual files up to 16 MiB. Hidden files, including Git metadata, are omitted. Symbolic links are rejected.").font(.caption)
                }
                if busy{ProgressView("Importing project…")}
                if !error.isEmpty {Text(error).foregroundStyle(.red).font(.caption)}
            }.navigationTitle("Projects").toolbar{Button("Done"){dismiss()}.disabled(busy)}
            .task{reload()}
            .interactiveDismissDisabled(busy)
            .fileImporter(isPresented:$importing,allowedContentTypes:[.folder]){result in
                do{
                    let source=try result.get(), label=name, base=documents
                    busy=true;error=""
                    Task{@MainActor in
                        defer{busy=false}
                        do {
                            try await Task.detached(priority:.utility){
                                let access=source.startAccessingSecurityScopedResource()
                                defer{if access{source.stopAccessingSecurityScopedResource()}}
                                try ProjectLibrary.importFolder(source,documents:base,name:label)
                            }.value
                            name="";reload()
                        }catch{self.error=error.localizedDescription}
                    }
                }catch{self.error=error.localizedDescription}
            }
        }
    }
    private func reload(){
        do{names=try ProjectLibrary.names(documents:documents)}catch{self.error=error.localizedDescription}
    }
    private func create(){
        do{try ProjectLibrary.create(documents:documents,name:name);name="";reload()}catch{self.error=error.localizedDescription}
    }
}

struct CommandPaletteView:View {
    struct Action:Identifiable {
        let title:String
        let icon:String
        let shortcut:String
        let perform:()->Void
        var id:String{title}
        init(_ title:String,_ icon:String,_ shortcut:String="",perform:@escaping ()->Void){
            self.title=title;self.icon=icon;self.shortcut=shortcut;self.perform=perform
        }
    }
    let actions:[Action]
    @Environment(\.dismiss) private var dismiss
    @State private var query=""
    var body:some View {
        NavigationStack {
            List(actions.filter{query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)}){action in
                Button {
                    dismiss()
                    // Allow the palette sheet to dismiss before another sheet is presented.
                    Task{@MainActor in try? await Task.sleep(for:.milliseconds(350));action.perform()}
                }label:{
                    HStack{Label(action.title,systemImage:action.icon);Spacer();Text(action.shortcut).font(.caption.monospaced()).foregroundStyle(.secondary)}
                }
            }.searchable(text:$query,prompt:"Type a command")
            .navigationTitle("Command Palette").toolbar{Button("Done"){dismiss()}}
        }
    }
}
