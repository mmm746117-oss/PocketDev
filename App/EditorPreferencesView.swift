import SwiftUI

enum PocketDevAppearance {
    static func accent(_ name:String) -> Color? {
        switch name {
        case "blue": return .blue
        case "purple": return .purple
        case "mint": return .mint
        case "orange": return .orange
        case "pink": return .pink
        default: return nil
        }
    }
}

struct EditorPreferencesView:View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("editorAppearance") private var appearance="system"
    @AppStorage("workspaceAccent") private var accent="system"
    @AppStorage("workspaceInterfaceScale") private var interfacePercent = 100
    @AppStorage("assistantFontSize") private var assistantFontSize = 15.0
    @AppStorage("terminalFontSize") private var terminalFontSize = 13.0
    @AppStorage("editorFontSize") private var fontSize=15.0
    @AppStorage("editorWrap") private var wrap=true
    @AppStorage("editorLineNumbers") private var lineNumbers=true
    @AppStorage("editorPageGuide") private var pageGuide=false
    @AppStorage("editorIndentWidth") private var indent=4
    @AppStorage("editorKeyStrip") private var keys=true
    @AppStorage("editorOverview") private var overview=false
    @AppStorage("editorSyntaxPalette") private var palette="default"
    @AppStorage("editorKeywordHex") private var keyword=""
    @AppStorage("editorStringHex") private var string=""
    @AppStorage("editorCommentHex") private var comment=""
    var body:some View {
        NavigationStack {
            Form {
                Picker("Workspace appearance",selection:$appearance){
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                Section("Interface") {
                    Picker("Interface zoom", selection: $interfacePercent) {
                        ForEach(WorkspaceScale.allCases) { scale in
                            Text("\(scale.rawValue)% · \(scale.label)").tag(scale.rawValue)
                        }
                    }
                    LabeledContent("AI text size", value: String(Int(assistantFontSize)))
                    Slider(value: $assistantFontSize, in: 12...24, step: 1)
                    LabeledContent("Terminal text size", value: String(Int(terminalFontSize)))
                    Slider(value: $terminalFontSize, in: 11...24, step: 1)
                }
                Section("Theme") {
                    Picker("Accent color", selection:$accent) {
                        ForEach(["system","blue","purple","mint","orange","pink"],id:\.self) { value in
                            Text(value.capitalized).tag(value)
                        }
                    }
                    Menu("Apply theme preset", systemImage:"paintpalette") {
                        Button("Classic Light") { appearance="light";palette="default";accent="blue" }
                        Button("Classic Dark") { appearance="dark";palette="default";accent="blue" }
                        Button("Ocean") { appearance="dark";palette="ocean";accent="mint" }
                        Button("Violet") { appearance="dark";palette="violet";accent="purple" }
                        Button("Forest") { appearance="dark";palette="forest";accent="mint" }
                        Button("Amber") { appearance="dark";palette="amber";accent="orange" }
                        Button("Paper") { appearance="light";palette="forest";accent="orange" }
                    }
                }
                Section("Editor"){
                    LabeledContent("Font size",value:String(Int(fontSize)))
                    Slider(value:$fontSize,in:11...24,step:1)
                    Toggle("Wrap long lines (Runestone)",isOn:$wrap)
                    Toggle("Line numbers (Runestone)",isOn:$lineNumbers)
                    Toggle("80-column guide (Runestone)",isOn:$pageGuide)
                    Picker("Indent key / JSON format",selection:$indent){
                        ForEach([2,4,8],id:\.self){Text("\($0) spaces").tag($0)}
                    }
                    Toggle("Coding key strip",isOn:$keys)
                    Toggle("Code overview (wide editor)",isOn:$overview)
                }
                Section("Runestone syntax colors"){
                    Picker("Palette",selection:$palette){
                        Text("Default").tag("default")
                        Text("Ocean").tag("ocean")
                        Text("Violet").tag("violet")
                        Text("Forest").tag("forest")
                        Text("Amber").tag("amber")
                        Text("Custom").tag("custom")
                    }
                    if palette=="custom"{
                        TextField("Keyword hex (e.g. #8755CC)",text:$keyword).autocorrectionDisabled().textInputAutocapitalization(.never)
                        TextField("String hex",text:$string).autocorrectionDisabled().textInputAutocapitalization(.never)
                        TextField("Comment hex",text:$comment).autocorrectionDisabled().textInputAutocapitalization(.never)
                        Text("Use six hexadecimal digits; invalid or empty values fall back to the default. Custom colors are the same in both appearances.").font(.caption)
                    }
                }
                Section("Preview"){
                    let theme=PocketDevEditorTheme(size:fontSize,palette:palette,keyword:keyword,string:string,comment:comment)
                    VStack(alignment:.leading,spacing:4) {
                        Text("# Preview").foregroundStyle(Color(uiColor:theme.textColor(for:"comment") ?? theme.textColor))
                        (Text("def ").foregroundColor(Color(uiColor:theme.textColor(for:"keyword") ?? theme.textColor)) +
                         Text("hello():").foregroundColor(Color(uiColor:theme.textColor(for:"function") ?? theme.textColor)))
                        (Text("    print(") + Text("\"Hello, PocketDev\"").foregroundColor(Color(uiColor:theme.textColor(for:"string") ?? theme.textColor)) + Text(")"))
                    }.font(.system(size:CGFloat(fontSize),design:.monospaced))
                }
                Button("Restore defaults"){interfacePercent=100;assistantFontSize=15;terminalFontSize=13;appearance="system";accent="system";fontSize=15;wrap=true;lineNumbers=true;pageGuide=false;indent=4;keys=true;overview=false;palette="default";keyword="";string="";comment=""}
            }.navigationTitle("Appearance & Editor").toolbar{Button("Done"){dismiss()}}
        }.preferredColorScheme(appearance=="light" ? .light:appearance=="dark" ? .dark:nil)
            .tint(PocketDevAppearance.accent(accent))
    }
}

struct EditorSnippetsView:View {
    let insert:(String)->Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("editorSnippets") private var encoded="[]"
    @State private var name=""
    @State private var bodyText=""
    @State private var error=""
    @State private var editingName:String?
    private var rows:[EditorProductivity.Snippet]{EditorProductivity.decodeSnippets(encoded)}
    private let builtins:[EditorProductivity.Snippet]=[
        .init(name:"Python main",body:"def main():\n    pass\n\nif __name__ == \"__main__\":\n    main()\n"),
        .init(name:"Python function",body:"def function():\n    pass\n"),
        .init(name:"JavaScript function",body:"function main() {\n    \n}\n"),
        .init(name:"Rust main",body:"fn main() {\n    println!(\"Hello\");\n}\n"),
        .init(name:"HTML skeleton",body:"<!DOCTYPE html>\n<html lang=\"en\">\n<head><meta charset=\"utf-8\"><title>Page</title></head>\n<body>\n</body>\n</html>\n")
    ]
    var body:some View {
        NavigationStack {
            Form {
                Section("My snippets"){
                    ForEach(rows){row in
                        VStack(alignment:.leading){
                            Button(row.name){insert(row.body);dismiss()}
                            Text(row.body).font(.caption.monospaced()).lineLimit(2)
                            HStack{
                                Button("Edit"){editingName=row.name;name=row.name;bodyText=row.body}
                                Button("Delete",role:.destructive){store(rows.filter{$0.name != row.name})}
                            }.buttonStyle(.borderless)
                        }.buttonStyle(.borderless)
                    }
                }
                Section(editingName==nil ? "Create snippet":"Edit snippet"){
                    TextField("Name",text:$name)
                    TextEditor(text:$bodyText).font(.body.monospaced()).frame(minHeight:100)
                    Button("Save snippet"){
                        let next=rows.filter{$0.name != editingName}+[.init(name:name,body:bodyText)]
                        if store(next){name="";bodyText="";editingName=nil}
                    }
                    if editingName != nil {Button("Cancel edit"){name="";bodyText="";editingName=nil}}
                    if !error.isEmpty{Text(error).font(.caption).foregroundStyle(.red)}
                    Text("Up to 64 local snippets, each up to 4 KiB. Do not store credentials or secrets.").font(.caption)
                }
                Section("Built-in examples"){
                    ForEach(builtins){row in Button(row.name){insert(row.body);dismiss()}}
                }
            }.navigationTitle("Snippets").toolbar{Button("Done"){dismiss()}}
        }
    }
    @discardableResult private func store(_ rows:[EditorProductivity.Snippet])->Bool{
        do{encoded=try EditorProductivity.encodeSnippets(rows);error="";return true}
        catch{self.error=error.localizedDescription;return false}
    }
}

struct JSONFormatView:View {
    let source:String
    let indent:Int
    let apply:(String)->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var candidate:String?
    @State private var error=""
    var body:some View {
        NavigationStack{
            Form{
                if let candidate {
                    Section("Review JSON formatting"){
                        Text(AgentProtocol.preview(before:source,after:candidate)).font(.caption.monospaced()).textSelection(.enabled)
                        DisclosureGroup("Full result"){Text(candidate).font(.caption.monospaced()).textSelection(.enabled)}
                        Button("Apply to editor"){if apply(candidate){dismiss()}else{error="File changed. Reopen formatter."}}
                    }
                }else if error.isEmpty{ProgressView("Validating and formatting…")}
                if !error.isEmpty{Text(error).foregroundStyle(.red)}
                Text("Formats whitespace outside strings only. Key order, duplicate keys, number spelling and escapes remain unchanged.").font(.caption)
            }.navigationTitle("Format JSON").toolbar{Button("Done"){dismiss()}}
            .task{
                let work=Task.detached(priority:.userInitiated){try EditorProductivity.formatJSON(source,indent:indent)}
                do{
                    let value=try await withTaskCancellationHandler{try await work.value}onCancel:{work.cancel()}
                    if !Task.isCancelled{candidate=value}
                }catch{if !Task.isCancelled{self.error=error.localizedDescription}}
            }
        }
    }
}
