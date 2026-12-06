import SwiftUI

struct EditorFindView: View {
    let snapshot: String
    let path: String
    let jump: (EditorFind.Hit) -> Bool
    let apply: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var replacement = ""
    @State private var options = EditorFind.Options()
    @State private var matches: [EditorFind.Hit] = []
    @State private var selectedRanges:Set<NSRange>=[]
    @State private var limited = false
    @State private var status = ""
    @State private var busy = false
    @State private var candidate: String?
    @State private var task: Task<Void,Never>?
    @State private var revision = UUID()
    var body: some View {
        NavigationStack {
            Form {
                Section(path) {
                    TextField("Find",text:$query).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Toggle("Match case",isOn:$options.caseSensitive)
                    Toggle("Whole word",isOn:$options.wholeWord)
                    Toggle("Regular expression",isOn:$options.regex)
                    TextField("Replace with",text:$replacement).autocorrectionDisabled().textInputAutocapitalization(.never)
                    if options.regex {Text("Capture groups: $1, $2… · Empty matches are ignored.").font(.caption)}
                    HStack {
                        Button("Find"){search()}.disabled(query.isEmpty || busy)
                        Spacer()
                        Button("Preview replace all"){prepare(nil)}.disabled(matches.isEmpty || limited || busy)
                    }.buttonStyle(.borderless)
                    if !matches.isEmpty {
                        Button("Preview \(selectedRanges.count) selected matches"){prepare(nil,selectedRanges:selectedRanges)}.disabled(selectedRanges.isEmpty || busy)
                    }
                }
                if !status.isEmpty {Text(status).font(.caption)}
                if busy {ProgressView();Button("Cancel",role:.cancel){invalidate()}}
                if let candidate {
                    Section("Review replacement") {
                        Text(AgentProtocol.preview(before:snapshot,after:candidate)).font(.caption.monospaced()).textSelection(.enabled)
                        DisclosureGroup("Complete result"){Text(candidate).font(.caption.monospaced()).textSelection(.enabled)}
                        Button("Apply to editor"){if apply(candidate){dismiss()}else{status="File changed. Reopen Find and Replace.";self.candidate=nil}}
                        Button("Discard preview",role:.cancel){self.candidate=nil}
                    }
                }
                Section("Matches (\(matches.count)\(limited ? "+" : ""))") {
                    ForEach(matches){hit in
                        VStack(alignment:.leading,spacing:4){
                            Button {if jump(hit){dismiss()}else{status="File changed. Reopen search."}} label:{
                                VStack(alignment:.leading){Text("Line \(hit.line)").font(.caption).foregroundStyle(.secondary);Text(hit.preview).font(.caption.monospaced()).lineLimit(2)}
                            }.buttonStyle(.borderless)
                            Toggle("Select occurrence",isOn:Binding(get:{selectedRanges.contains(hit.range)},set:{if $0{selectedRanges.insert(hit.range)}else{selectedRanges.remove(hit.range)};candidate=nil})).font(.caption).disabled(busy)
                            Button("Preview replacement here"){prepare(hit.range)}.font(.caption).buttonStyle(.borderless).disabled(busy)
                        }
                    }
                }
            }
            .navigationTitle("Find and Replace")
            .toolbar{Button("Done"){invalidate();dismiss()}}
            .onChange(of:query){_,_ in invalidate()}
            .onChange(of:options){_,_ in invalidate()}
            .onChange(of:replacement){_,_ in candidate=nil}
            .onDisappear{task?.cancel()}
        }
    }
    private func invalidate(){
        task?.cancel();revision=UUID();busy=false;matches=[];selectedRanges=[];limited=false;candidate=nil;status=""
    }
    private func search(){
        invalidate()
        let q=query,settings=options,source=snapshot,id=revision
        busy=true
        task=Task{@MainActor in
            let work=Task.detached(priority:.userInitiated){try EditorFind.search(source,query:q,options:settings)}
            do{
                let result=try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()}
                guard !Task.isCancelled,revision==id else{return}
                matches=result.hits;limited=result.limited;status=result.limited ? "Match limit reached. Narrow your search.":"\(matches.count) matches"
            }catch{if revision==id && !Task.isCancelled{status=error.localizedDescription}}
            if revision==id {busy=false}
        }
    }
    private func prepare(_ range:NSRange?,selectedRanges:Set<NSRange>?=nil){
        guard !busy else{return}
        let q=query,settings=options,source=snapshot,value=replacement,id=revision
        busy=true;candidate=nil
        task=Task{@MainActor in
            let work=Task.detached(priority:.userInitiated){try EditorFind.replace(source,query:q,options:settings,replacement:value,only:range,selectedRanges:selectedRanges)}
            do{
                let result=try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()}
                guard !Task.isCancelled,revision==id,replacement==value else{if revision==id{busy=false};return}
                candidate=result
            }catch{if revision==id && !Task.isCancelled{status=error.localizedDescription}}
            if revision==id {busy=false}
        }
    }
}

struct EditorAction {
    enum Kind {case insert(String), undo, redo, line(EditorLineEdit.Operation,Int)}
    let id=UUID()
    let kind:Kind
}
struct EditorKeyStrip:View {
    @AppStorage("editorIndentWidth") private var indent=4
    let perform:(EditorAction.Kind)->Void
    var canComment=true
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:12){
                Button{perform(.undo)}label:{Image(systemName:"arrow.uturn.backward").accessibilityLabel("Undo")}
                Button{perform(.redo)}label:{Image(systemName:"arrow.uturn.forward").accessibilityLabel("Redo")}
                Menu {
                    Button("Duplicate lines"){perform(.line(.duplicate,indent))}
                    Button("Delete lines",role:.destructive){perform(.line(.delete,indent))}
                    Button("Indent lines"){perform(.line(.indent,indent))}
                    Button("Outdent lines"){perform(.line(.outdent,indent))}
                    Button("Toggle line comment"){perform(.line(.comment,indent))}.disabled(!canComment)
                }label:{Image(systemName:"line.3.horizontal").accessibilityLabel("Line actions")}
                Divider().frame(height:20)
                Button("Tab"){perform(.insert(String(repeating:" ",count:[2,4,8].contains(indent) ? indent:4)))}
                ForEach(["(",")","[","]","{","}","<",">","=",":",";","_","/","\\","\"","'","|","&","#"],id:\.self){key in
                    Button(key){perform(.insert(key))}
                }
            }.font(.system(.footnote,design:.monospaced)).padding(.horizontal,10).padding(.vertical,6)
        }.background(.bar)
    }
}
