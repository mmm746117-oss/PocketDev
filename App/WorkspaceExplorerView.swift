import UIKit
import SwiftUI

enum WorkspaceEntryAction: String {
    case rename = "Rename"
    case move = "Move"
    case copy = "Duplicate"
}

struct WorkspaceExplorerView:View {
    let entries:[WorkspaceFiles.Entry]
    let tree: WorkspaceFiles.ExplorerTree
    let selectedPath:String?
    let limited:Bool
    @Binding var targetFolder:String
    let select:(String)->Void
    let create:(String,Bool)->Void
    let relocate: (WorkspaceFiles.Entry, WorkspaceEntryAction) -> Void
    let remove:(WorkspaceFiles.Entry)->Void
    @Environment(\.workspaceScale) private var scale
    @ScaledMetric(relativeTo: .caption) private var labelSize = 12.0
    @State private var expanded:Set<String>=[]
    @State private var filter=""
    private var rows:[WorkspaceFiles.Entry] {
        if filter.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            return tree.visibleEntries(expanded: expanded)
        }
        return Array(entries.filter{!$0.directory && $0.path.localizedCaseInsensitiveContains(filter)}.prefix(500))
    }
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter files",text:$filter).autocorrectionDisabled().textInputAutocapitalization(.never)
                if !filter.isEmpty {
                    Button { filter = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Clear file filter")
                }
                Menu {
                    Button("Expand all folders"){ expanded = tree.folders }
                    Button("Collapse all folders"){ expanded=[] }
                } label:{Image(systemName:"ellipsis.circle").accessibilityLabel("Explorer actions")}
            }.font(.system(size: scale.points(labelSize))).padding(scale.points(10))
            Divider()
            List {
                if limited { Text("Explorer limited to 20,000 entries / 64 levels.").font(.caption).foregroundStyle(.secondary) }
                let visible = rows
                if visible.isEmpty {
                    ContentUnavailableView(filter.isEmpty ? "No project files" : "No matching files",
                                           systemImage: filter.isEmpty ? "folder" : "magnifyingglass")
                }
                ForEach(visible) { item in
                    Button {
                        if item.directory {
                            targetFolder=item.path
                            if expanded.contains(item.path){expanded.remove(item.path)}else{expanded.insert(item.path)}
                        } else {
                            targetFolder=item.path.split(separator:"/").dropLast().joined(separator:"/")
                            select(item.path)
                        }
                    } label:{
                        HStack(spacing:scale.points(5)) {
                            if item.directory { Image(systemName:expanded.contains(item.path) ? "chevron.down":"chevron.right").font(.system(size:9)).frame(width:12) }
                            else { Color.clear.frame(width:12,height:1) }
                            Image(systemName:item.directory ? "folder.fill":icon(item.name)).foregroundStyle(item.directory ? Color.accentColor:Color.secondary)
                            Text(filter.isEmpty ? item.name:item.path).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength:0)
                        }.padding(.leading,filter.isEmpty ? CGFloat(min(12,item.path.filter{$0=="/"}.count))*10:0)
                        .font(.system(size: scale.points(labelSize + 2)))
                        .frame(minHeight: scale.target(40))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top:0,leading:10,bottom:0,trailing:8))
                    .listRowSeparator(.hidden)
                    .listRowBackground(selectedPath==item.path ? Color.accentColor.opacity(0.18):item.directory && targetFolder==item.path ? Color.accentColor.opacity(0.08):Color.clear)
                    .accessibilityIdentifier("explorer.entry."+item.path)
                    .contextMenu {
                        if item.directory {
                            Button("New file here",systemImage:"doc.badge.plus"){targetFolder=item.path;expanded.insert(item.path);create(item.path,false)}
                            Button("New folder here",systemImage:"folder.badge.plus"){targetFolder=item.path;expanded.insert(item.path);create(item.path,true)}
                        }
                        Button("Rename", systemImage: "pencil") { relocate(item, .rename) }
                        Button("Move…", systemImage: "folder") { relocate(item, .move) }
                        if !item.directory {
                            Button("Duplicate…", systemImage: "plus.square.on.square") { relocate(item, .copy) }
                        }
                        Button("Copy relative path",systemImage:"doc.on.doc"){UIPasteboard.general.string=item.path}
                        Button(item.directory ? "Move empty folder to Trash":"Move file to Trash",systemImage:"trash",role:.destructive){remove(item)}
                    }
                }
            }.listStyle(.plain)
        }
        .onChange(of:selectedPath,initial:true){_,path in
            guard let path else{return}
            targetFolder=path.split(separator:"/").dropLast().joined(separator:"/")
            revealAncestors(targetFolder,includingFolder:true)
        }
        .onChange(of:targetFolder){_,folder in
            // Reveal ancestors without reopening a folder the user just collapsed.
            revealAncestors(folder,includingFolder:false)
        }
        .onChange(of:tree.folders){old,new in
            if !targetFolder.isEmpty && !new.contains(targetFolder) { targetFolder="" }
            if new.contains(targetFolder) && !old.contains(targetFolder) {
                revealAncestors(targetFolder,includingFolder:true)
            }
        }
    }
    private func revealAncestors(_ folder:String,includingFolder:Bool) {
        let parts=folder.split(separator:"/")
        let count=includingFolder ? parts.count : max(0,parts.count-1)
        guard count>0 else{return}
        for i in 1...count { expanded.insert(parts.prefix(i).joined(separator:"/")) }
    }
    private func icon(_ name:String)->String {
        switch (name as NSString).pathExtension.lowercased() {
        case "py","swift","rs","js","ts","c","cpp","h","hpp","json","html","css":return "doc.text"
        case "png","jpg","jpeg","gif","webp":return "photo"
        case "wasm":return "cpu"
        default:return "doc"
        }
    }
}

struct WorkspaceTabsView:View {
    @Environment(\.workspaceScale) private var scale
    @ScaledMetric(relativeTo: .caption) private var labelSize = 12.0
    let tabs:[URL]
    let selected:URL?
    let dirty:Bool
    let select:(URL)->Void
    let close:(URL)->Void
    var body:some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:1) {
                    ForEach(tabs,id:\.self){ file in
                        HStack(spacing:8){
                            Button {select(file)} label:{
                                HStack(spacing:5){Image(systemName:"doc.text");Text(file.lastPathComponent).lineLimit(1);if dirty && selected==file{Circle().frame(width:6,height:6)}}
                            }.buttonStyle(.plain)
                            Button {close(file)} label:{Image(systemName:"xmark").font(.caption2).padding(5)}.buttonStyle(.plain).accessibilityLabel("Close "+file.lastPathComponent)
                        }.font(.system(size: scale.points(labelSize))).padding(.horizontal, scale.points(8)).frame(minHeight: scale.target(38)).background(selected==file ? Color.accentColor.opacity(0.17):Color.secondary.opacity(0.07)).id(file)
                    }
                }
            }.frame(height:44).onChange(of:selected,initial:true){_,value in if let value{proxy.scrollTo(value,anchor:.center)}}
        }
    }
}

struct QuickOpenView: View {
    let paths: [String]
    var recent: [String] = []
    let open: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [String] = []
    @State private var appliedQuery: String?

    private var recentFiles: [String] { Array(recent.prefix(8)) }
    private var matches: [String] {
        guard query.isEmpty else { return appliedQuery == query ? results : [] }
        let seen = Set(recentFiles)
        return Array(paths.lazy.filter { !seen.contains($0) }.prefix(200))
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty, !recentFiles.isEmpty {
                    Section("Recent files") { ForEach(recentFiles, id: \.self, content: row) }
                }
                if !query.isEmpty && appliedQuery != query {
                    ProgressView("Searching files…")
                } else if matches.isEmpty && (recentFiles.isEmpty || !query.isEmpty) {
                    ContentUnavailableView("No matching files", systemImage: "magnifyingglass")
                } else if !matches.isEmpty {
                    Section(query.isEmpty ? "Files" : "Results") { ForEach(matches, id: \.self, content: row) }
                }
            }
            .searchable(text: $query, prompt: "File name or path")
            .navigationTitle("Quick Open")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task(id: query) { await search(query) }
        }
    }

    private func row(_ path: String) -> some View {
        Button { open(path); dismiss() } label: { Label(path, systemImage: "doc.text").lineLimit(2) }
    }

    private func search(_ term: String) async {
        let finder = WorkspaceFuzzyQuery(term)
        guard !finder.isEmpty else {
            appliedQuery = term
            results = term.isEmpty ? [] : Array(paths.prefix(200))
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(120))
            let work = Task.detached(priority: .userInitiated) { [paths] in finder.rankPaths(paths) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            try Task.checkCancellation()
            results = found
            appliedQuery = term
        } catch {}
    }
}
