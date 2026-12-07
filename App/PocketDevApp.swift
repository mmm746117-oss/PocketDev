import SwiftUI
import WebKit
import UniformTypeIdentifiers

@main struct PocketDevApp: App {
    var body: some Scene { WindowGroup { ProjectWorkspaceHost() } }
}

struct ProjectWorkspaceHost:View {
    @SceneStorage("activeProject") private var project=ProjectLibrary.legacy
    private var documents:URL { FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0] }
    var body:some View {
        WorkspaceView(projectName:project,documents:documents,switchProject:{project=$0})
            .id(project)
    }
}

struct WorkspaceView: View {
    let projectName:String
    let documents:URL
    let switchProject:(String)->Void
    @State private var showProjects=false
    @State private var trust = WorkspaceTrust.restricted
    @State private var showTrust = false
    @State private var trustAction: String?
    @State private var showEditorSettings=false
    @State private var showSnippets=false
    @State private var snippetFile:URL?
    @State private var snippetSnapshot=""
    @State private var pendingSnippet:String?
    @State private var showJSONFormat=false
    @State private var formatFile:URL?
    @State private var formatSnapshot=""
    @AppStorage("editorAppearance") private var editorAppearance="system"
    @AppStorage("workspaceAccent") private var workspaceAccent="system"
    @AppStorage("workspaceInterfaceScale") private var interfacePercent = WorkspaceScale.standard.rawValue
    private var interfaceScale: WorkspaceScale { WorkspaceScale(rawValue: interfacePercent) ?? .standard }
    @AppStorage("editorFontSize") private var editorFontSize=15.0
    @AppStorage("editorWrap") private var editorWrap=true
    @AppStorage("editorLineNumbers") private var editorLineNumbers=true
    @AppStorage("editorPageGuide") private var editorPageGuide=false
    @AppStorage("editorIndentWidth") private var editorIndentWidth=4
    @AppStorage("editorOverview") private var editorOverview=false
    @AppStorage("editorSyntaxPalette") private var editorSyntaxPalette="default"
    @AppStorage("editorKeywordHex") private var editorKeywordHex=""
    @AppStorage("editorStringHex") private var editorStringHex=""
    @AppStorage("editorCommentHex") private var editorCommentHex=""
    @State private var showFind=false
    @State private var showWorkspaceReplace=false
    @SceneStorage("projectEditorSessionsV1") private var sessionJSON="[]"
    @State private var sessionRestored=false
    @State private var findSnapshot=""
    @State private var findFile:URL?
    @State private var showGoTo=false
    @State private var lineInput=""
    @State private var showSplitPicker=false
    @State private var splitFile:URL?
    @State private var splitSource=""
    @State private var splitOriginal=""
    @State private var splitCursor=0
    @State private var splitJump: EditorJump?
    @State private var primaryAction:EditorAction?
    @State private var secondaryAction:EditorAction?
    @AppStorage("editorKeyStrip") private var showKeyStrip=true
    @AppStorage("splitVertical") private var legacySplitVertical = false
    @State private var splitVertical = false
    @State private var showPalette=false
    @State private var pendingPaletteAction:CommandPaletteView.Action?
    @State private var showImport=false
    @State private var importingFile=false
    @State private var resolvedRoot:URL?
    @State private var files: [URL] = []
    @State private var pathsByName: [String: URL] = [:]
    @State private var orderedPaths: [String] = []
    @State private var explorerTree = WorkspaceFiles.ExplorerTree()
    @State private var explorerEntries:[WorkspaceFiles.Entry]=[]
    @State private var explorerLimited=false
    @State private var tabs:[URL]=[]
    @State private var showQuickOpen=false
    @State private var showChat=false
    @State private var chatSession=AgentChatArchive.Session()
    @State private var showCompactChat=false
    @State private var pendingChatDestination: ChatDestination?
    @AppStorage("workspaceChatWidth") private var legacyChatWidth: Double = 320
    @State private var layout = WorkspaceLayout()
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var explorerDragStart: Double?
    @State private var viewports = WorkspaceViewportCache()
    @State private var detailWidth:CGFloat=0
    @State private var dragStartWidth:Double?
    @State private var createFolderMode=false
    @State private var createParent=""
    @State private var explorerFolder=""
    @State private var overviewViewport=EditorOverviewViewport()
    @State private var relocationEntry: WorkspaceFiles.Entry?
    @State private var relocationPath = ""
    @State private var entryAction: WorkspaceEntryAction = .rename
    @State private var showRelocation = false
    @State private var copyingEntry = false
    @State private var deleteEntry:WorkspaceFiles.Entry?
    @State private var showDelete=false
    @State private var showTrash = false
    @State private var trashStorage: URL?
    @State private var selected: URL?
    @State private var source = ""
    @State private var name = ""
    @State private var error: String?
    @State private var preview = false
    @State private var showCommands = false
    @State private var terminalInitialized = false
    @State private var terminalInputFocused = false
    @State private var requestedRun: LocalFileRun?
    @State private var commandDragStart:CGFloat?
    @State private var showDiagnostics = false
    @State private var showOutline = false
    @State private var showSearch = false
    @State private var showSymbols = false
    @State private var showInspection = false
    @State private var showLiveIntelligence = false
    @State private var showAgent = false
    @State private var showProjectAgent=false
    @State private var showAgentTasks=false
    @State private var showProjectTasks = false
    @State private var completionRequest:AgentCompletionRequest?
    @State private var showRemote = false
    @State private var showExecutionBackends = false
    @State private var nextExecutionBackend: ExecutionRouter.Backend?
    @State private var showGitHubActions = false
    @State private var showCodespaces = false
    @State private var compactColumn = NavigationSplitViewColumn.sidebar
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var cursorOffset = 0
    @State private var indexRevision = UUID()
    @State private var fileRevision = UUID()
    @State private var workspaceReady = false
    @State private var indexStatus = "Index pending"
    private var indexDatabase: URL { WorkspaceIndex.cacheURL().deletingLastPathComponent().appendingPathComponent("project-"+projectName+".sqlite") }
    @State private var pendingSearchJump: WorkspaceSearch.Match?
    @State private var editorJump: EditorJump?
    @AppStorage("smartIndent") private var smartIndent = true
    @AppStorage("pairBrackets") private var pairBrackets = true
    #if NATIVE_GIT
    @State private var showGit = false
    #endif
    @AppStorage("advancedEditor") private var advancedEditor = false
    @State private var showCreate = false
    @State private var loaded: URL?
    @State private var original = ""
    @Environment(\.scenePhase) private var scenePhase
    private var root:URL {
        resolvedRoot ?? documents.appendingPathComponent(".unavailable-project",isDirectory:true)
    }
    var body:some View {
        Group {
            if resolvedRoot != nil { workspace }
            else { ContentUnavailableView("Project unavailable",systemImage:"folder.badge.questionmark",description:Text(error ?? "Opening project…"))
                .task {
                    do {resolvedRoot=try ProjectLibrary.root(documents:documents,name:projectName)}
                    catch {self.error=error.localizedDescription}
                }
                .overlay(alignment:.bottom){Button("Open default workspace"){switchProject(ProjectLibrary.legacy)}.padding()}
            }
        }
    }
    private var workspaceNavigation:some View {
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $compactColumn) {
            explorerColumn
            .navigationSplitViewColumnWidth(min: 180, ideal: CGFloat(min(380, max(180, interfaceScale.points(layout.explorerWidth)))), max: 380)
            .navigationTitle(projectName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Menu {
                    Button("New file", systemImage:"doc.badge.plus") { prepareCreate(explorerFolder,false) }.accessibilityIdentifier("workspace.new-file")
                    Button("New folder", systemImage:"folder.badge.plus") { prepareCreate(explorerFolder,true) }
                    if !explorerFolder.isEmpty {
                        Button("Use project root",systemImage:"folder") { explorerFolder="" }
                    }
                    Button("Import file", systemImage:"square.and.arrow.down") { showImport=true }
                } label: { Image(systemName:"plus").accessibilityLabel("Create or import") }
                .accessibilityIdentifier("workspace.create-menu")
                .accessibilityHint(explorerFolder.isEmpty ? "Create in project root" : "Create in "+explorerFolder)
                Button { showPalette=true } label: { Image(systemName:"command").accessibilityLabel("Command Palette") }.accessibilityIdentifier("workspace.command-palette").keyboardShortcut("p",modifiers:[.command,.shift])
                Menu {
                    Button("Switch project",systemImage:"folder"){showProjects=true}
                    Button(trust == .trusted ? "Workspace trusted…" : "Trust workspace…",
                           systemImage: trust == .trusted ? "checkmark.shield" : "lock.shield") {
                        trustAction = nil
                        showTrust = true
                    }
                    Button("Refresh files",systemImage:"arrow.clockwise"){refresh()}
                    if horizontalSizeClass == .compact { Button("Execution backends", systemImage:"point.3.connected.trianglepath.dotted") { showExecutionBackends=true } }
                    Button("Project Tasks", systemImage: "checklist") { if allow(.runProjectCode), save() { showProjectTasks = true } }
                    Button("Project Trash", systemImage: "trash") { openTrash() }
                } label:{Image(systemName:"folder.badge.gearshape").accessibilityLabel("Project management")}
                Button { showQuickOpen = true } label: { Image(systemName:"doc.text.magnifyingglass").accessibilityLabel("Quick Open") }.keyboardShortcut("p",modifiers:.command)
                if horizontalSizeClass == .compact { Button { if save() { showSearch=true } } label: { Image(systemName:"magnifyingglass").accessibilityLabel("Search workspace") } }
                if horizontalSizeClass == .compact {
                    Menu {
                        Button("Terminal",systemImage:"terminal") { toggleTerminal() }
                        Button("Diagnostics",systemImage:"stethoscope") { if save() { showDiagnostics = true } }
                        #if NATIVE_GIT
                        Button("Source Control",systemImage:"arrow.triangle.branch") { if save() { showGit = true } }
                        #endif
                    } label: { Image(systemName:"ellipsis.circle").accessibilityLabel("Workspace actions") }
                }
            }
        } detail: {
            workspaceDetail
        }
    }

    private var workspaceEditorSheets: some View {
        workspaceNavigation
        .confirmationDialog("Workspace trust", isPresented: $showTrust, titleVisibility: .visible) {
            if trust == .restricted {
                Button("Trust this workspace for this session") { trust = .trusted }
            } else {
                Button("Return to Restricted Mode") { trust = .restricted; preview = false }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(trustAction ?? "Restricted Mode allows inspection and editing. Trust enables interactive project execution and reviewed project uploads. Trust only a project you have inspected.")
        }
        .sheet(isPresented: $showCompactChat, onDismiss: openPendingChatDestination) { NavigationStack { chatPane.navigationTitle("AI Chat").toolbar{Button("Done"){showCompactChat=false}} } }
        .sheet(isPresented:$showQuickOpen) { QuickOpenView(paths:orderedPaths,recent:Array(tabs.reversed()).map{relativeName($0)},open:openPath) }
        .preferredColorScheme(editorAppearance=="light" ? .light:editorAppearance=="dark" ? .dark:nil)
        .tint(PocketDevAppearance.accent(workspaceAccent))
        .sheet(isPresented:$showEditorSettings){EditorPreferencesView()}
        .background(alignment: .topLeading) { zoomKeyboardCommands }
        .sheet(isPresented:$showSnippets,onDismiss:{
            let value=pendingSnippet;pendingSnippet=nil
            if let value,let file=snippetFile,loaded==file,selected==file,!preview,
               Data(source.utf8)==Data(snippetSnapshot.utf8){
                primaryAction=EditorAction(kind:.insert(value))
            }else if value != nil{error="File changed. Open snippets again."}
            snippetFile=nil;snippetSnapshot=""
        }){EditorSnippetsView(insert:{pendingSnippet=$0})}
        .sheet(isPresented:$showJSONFormat){
            if let file=formatFile{
                JSONFormatView(source:formatSnapshot,indent:[2,4,8].contains(editorIndentWidth) ? editorIndentWidth:4,apply:{replacement in
                    guard loaded==file,selected==file,Data(source.utf8)==Data(formatSnapshot.utf8) else{return false}
                    source=replacement;cursorOffset=0;editorJump=EditorJump(line:1);return true
                })
            }
        }
        .sheet(isPresented:$showSplitPicker){QuickOpenView(paths:orderedPaths.filter{pathsByName[$0] != selected && ($0 as NSString).pathExtension.lowercased() != "wasm"},open:{openSplitPath($0)})}
        .sheet(isPresented:$showFind){
            if let file=findFile {
                EditorFindView(snapshot:findSnapshot,path:relativeName(file),jump:{hit in
                    guard loaded==file,selected==file,Data(source.utf8)==Data(findSnapshot.utf8) else{return false}
                    preview=false;editorJump=EditorJump(line:hit.line,offset:hit.range.location,length:hit.range.length);return true
                },apply:{replacement in
                    guard loaded==file,selected==file,Data(source.utf8)==Data(findSnapshot.utf8) else{return false}
                    source=replacement;cursorOffset=0;editorJump=EditorJump(line:1);return true
                })
            }
        }
        .alert("Go to line",isPresented:$showGoTo){
            TextField("Line number",text:$lineInput).keyboardType(.numberPad)
            Button("Go"){if let line=Int(lineInput),let offset=EditorFind.lineOffset(source,line:line){preview=false;editorJump=EditorJump(line:line,offset:offset)}else{error="Line does not exist."}}
            Button("Cancel",role:.cancel){}
        }
    }

    private var workspaceProjectSheets: some View {
        workspaceEditorSheets
        .sheet(isPresented: $showExecutionBackends, onDismiss: openExecutionBackend) {
            ExecutionBackendsView(file: loaded == selected && !preview ? loaded : nil,
                                  projectTools: ExecutionCapabilities.projectTools(paths: orderedPaths)) { nextExecutionBackend = $0 }
        }
        .sheet(isPresented: $showGitHubActions) { GitHubActionsView(allowDispatch: trust == .trusted) }
        .sheet(isPresented: $showCodespaces) { GitHubCodespacesView() }
        .sheet(isPresented: $showProjectTasks) {
            WorkspaceTasksView(root: root, save: save, refresh: refresh, openManifest: openFile)
        }
        .sheet(isPresented: $showTrash) {
            if let trashStorage {
                WorkspaceTrashView(storage: trashStorage, restore: { entry in
                    try mutateWorkspace {
                        try WorkspaceTrash.restore(entry, root: root, storage: trashStorage)
                        refresh()
                    }
                }, purge: { entry in
                    try mutateWorkspace { try WorkspaceTrash.purge(entry, storage: trashStorage) }
                })
            }
        }
        .sheet(isPresented:$showProjects){ProjectLibraryView(documents:documents,current:projectName,open:openProject)}
        .sheet(isPresented:$showPalette,onDismiss:{let action=pendingPaletteAction;pendingPaletteAction=nil;action?.perform()}){CommandPaletteView(actions:commands,select:{pendingPaletteAction=$0;showPalette=false})}
        .fileImporter(isPresented:$showImport,allowedContentTypes:[.item]){result in
            do{try importFile(result.get())}catch{self.error=error.localizedDescription}
        }
        .overlay(alignment:.top){if importingFile || copyingEntry{ProgressView(copyingEntry ? "Duplicating file…" : "Importing file…").padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))}}
        .onChange(of: showCommands) { _, visible in
            if visible { terminalInitialized = true }
            else { requestedRun = nil }
            persistSession()
        }
    }

    private var workspaceFileSheets: some View {
        workspaceProjectSheets
        .alert(createFolderMode ? "New folder":"New file", isPresented: $showCreate) {
            TextField(createFolderMode ? "src" : "main.js", text: $name)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("workspace.new-path")
            Button("Create") { create() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Location: " + (createParent.isEmpty ? "Project root" : createParent))
        }
        .alert(entryAction.rawValue + " item", isPresented: $showRelocation) {
            TextField(entryAction == .rename ? "New name" : "New relative path", text: $relocationPath)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(entryAction.rawValue) { relocateSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if entryAction != .rename { Text("Enter the destination path within this project, including the item name. The destination folder must already exist.") }
        }
        .confirmationDialog("Move \(deleteEntry?.path ?? "item") to Trash?",isPresented:$showDelete,titleVisibility:.visible){
            Button("Move to Trash",role:.destructive){deleteSelected()}
            Button("Cancel",role:.cancel){}
        } message:{Text("Restore files and empty folders from Project Trash.")}
        #if NATIVE_GIT
        .sheet(isPresented: $showGit) {
            SourceControlView(root: root, selectedPath: selected.map { relativeName($0) }, beforeRun: { save() }, afterSwitch: { selected = nil; loaded = nil; original = ""; source = ""; tabs=[]; clearSplit(); refresh() })
        }
        #endif
        .sheet(isPresented:$showWorkspaceReplace){
            WorkspaceReplaceView(root:root,apply:applyWorkspaceReplace)
        }
        .sheet(isPresented: $showSearch) {
            WorkspaceSearchView(root: root) { match in
                guard save() else { return }
                preview = false
                if selected == match.file { editorJump = EditorJump(line: match.line) }
                else { pendingSearchJump = match; selected = match.file }
            }
        }
        .sheet(isPresented: $showDiagnostics) { DiagnosticsView() }
        .sheet(isPresented: $showOutline) {
            if let loaded { CodeOutlineView(source: source, file: loaded) { line in
                preview = false
                editorJump = EditorJump(line: line)
            } }
        }
        .sheet(isPresented:$showRemote) {
            if let loaded {
                RemoteRunView(path:relativeName(loaded),source:source,root:root,availablePaths:orderedPaths)
            } else {
                ContentUnavailableView("No file to run", systemImage: "doc", description: Text("Close this sheet and open a supported source file."))
            }
        }
        .sheet(item:$completionRequest){request in
            AgentCompletionView(context:request.context,apply:{value in
                guard loaded==request.file,selected==request.file,!preview else{return false}
                do{
                    let result=try AgentCompletion.insert(expected:request.source,current:source,expectedCursor:request.cursor,currentCursor:cursorOffset,value:value)
                    source=result.text;cursorOffset=result.cursor;editorJump=EditorJump(line:1,offset:result.cursor)
                    return true
                }catch{return false}
            })
        }
    }

    private var workspaceAgentSheets: some View {
        workspaceFileSheets
        .sheet(isPresented:$showAgentTasks){
            AgentTaskView(root:root,paths:orderedPaths,beforeRun:{allow(.runAgentTools) && save()},afterRun:{refresh();indexRevision=UUID()},applyRepairPlan:applyProjectAgent)
        }
        .sheet(isPresented:$showProjectAgent){
            ProjectAgentView(root: root, paths: orderedPaths, apply: applyProjectAgent, applyFileOperation: applyAgentFileOperation)
        }
        .sheet(isPresented:$showAgent) {
            if let loaded {
                let snapshot = source
                CodingAgentView(path:relativeName(loaded),source:snapshot,root:root,availablePaths:orderedPaths,apply: { replacement in
                    try await applyAgentBufferEdit(file: loaded, expected: snapshot, replacement: replacement)
                },applyBatch: { plan,snapshots in
                    try trust.require(.runAgentTools)
                    let entries = try AgentEditBatch.entries(plan, allowed: snapshots)
                    for entry in entries {
                        try await AgentEditSyntax.validate(path: entry.id, replacement: entry.after.replacement)
                    }
                    guard self.loaded == loaded, selected == loaded,
                          Data(source.utf8) == Data(snapshot.utf8),
                          Data(original.utf8) == Data(snapshot.utf8) else {
                        throw AgentEditBatch.Failure(message:"Save the active file before opening multi-file mode. No changes applied.")
                    }
                    guard let lease = RuntimeGate.shared.acquire() else {
                        throw AgentEditBatch.Failure(message:"Another runtime is busy. No changes applied.")
                    }
                    defer { RuntimeGate.shared.release(lease) }
                    try AgentEditBatch.apply(root:root,plan:plan,allowed:snapshots)
                    if let change = plan.changes.first(where:{$0.path == relativeName(loaded)}) {
                        source = change.replacement; original = change.replacement
                        cursorOffset = 0; editorJump = EditorJump(line:1)
                    }
                    refresh()
                })
            }
        }
        .sheet(isPresented: $showLiveIntelligence) {
            if let loaded {
                let snapshot = source, offset = cursorOffset
                LiveIntelligenceView(source:snapshot,cursor:offset,path:relativeName(loaded),language:.detect(loaded)) { candidate in
                    guard self.loaded == loaded, source == snapshot, cursorOffset == offset else {
                        error = "The editor changed; completion was not applied."; return
                    }
                    let prefix = CompletionPrefix.extract(snapshot,cursor:offset) ?? ""
                    guard candidate.hasPrefix(prefix), candidate != prefix,
                          let index = String.Index(utf16Offset:offset,in:snapshot).samePosition(in:snapshot) else { return }
                    let suffix = String(candidate.dropFirst(prefix.count))
                    source.insert(contentsOf:suffix,at:index)
                    editorJump = EditorJump(line:1,offset:offset + suffix.utf16.count)
                }
            }
        }
        .sheet(isPresented: $showInspection) {
            if let loaded { SymbolInspectionView(source: source, cursor: cursorOffset, file: loaded) { line in
                preview = false; editorJump = EditorJump(line: line)
            } }
        }
        .sheet(isPresented: $showSymbols) {
            WorkspaceSymbolsView(database: indexDatabase, status: indexStatus) { declaration in
                guard save() else { return }
                let file = root.appendingPathComponent(declaration.path).standardizedFileURL
                guard (try? WorkspaceFiles.safeFile(root: root, file: file)) == true,
                      (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else {
                    error = "Declaration file is no longer available."; return
                }
                preview = false
                if selected == file { editorJump = EditorJump(line: declaration.line) }
                else {
                    pendingSearchJump = WorkspaceSearch.Match(file: file, line: declaration.line, preview: declaration.name)
                    selected = file
                }
            }
        }
    }

    private var workspaceLifecycle: some View {
        workspaceAgentSheets
        .task(id: fileRevision) {
            guard scenePhase == .active else { return }
            let base = root
            let scan = Task.detached(priority: .utility) {
                let listing = try WorkspaceFiles.explorer(root: base)
                return (listing, WorkspaceFiles.ExplorerTree(listing.entries))
            }
            do {
                let (listing, tree) = try await withTaskCancellationHandler {
                    try await scan.value
                } onCancel: { scan.cancel() }
                try Task.checkCancellation()
                let basePath = base.path + "/"
                let pathPairs = listing.files.map { file -> (String, URL) in
                    let path = file.path
                    return (path.hasPrefix(basePath) ? String(path.dropFirst(basePath.count)) : relativeName(file), file)
                }
                pathsByName = Dictionary(pathPairs, uniquingKeysWith: { first, _ in first })
                orderedPaths = pathPairs.map(\.0)
                files = listing.files
                explorerTree = tree
                explorerEntries=listing.entries;explorerLimited=listing.limited
                workspaceReady = true
                if !sessionRestored {
                    let paths = pathsByName
                    let state = EditorSession.restore(sessionJSON, project: projectName, available: Set(paths.keys))
                    restoreLayout(state.layout)
                    viewports.positions = state.positions ?? [:]
                    splitVertical = state.splitVertical ?? legacySplitVertical
                    sessionRestored = true
                    if selected == nil && tabs.isEmpty && !listing.limited {
                        tabs = state.tabs.compactMap { paths[$0] }
                        selected = state.active.flatMap { paths[$0] }
                        if let split = state.split { openSplitPath(split, reportFailure: false) }
                    }
                }
                indexRevision = UUID()
            } catch is CancellationError {} catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
        .task(id: indexRevision) {
            guard scenePhase == .active, workspaceReady else { return }
            do {
                try await Task.sleep(nanoseconds: 350_000_000)
                let stats = try await WorkspaceIndexService.shared.refresh(root: root, database: indexDatabase)
                try Task.checkCancellation()
                indexStatus = "\(stats.files) files · \(stats.parsed) updated · \(stats.reused) reused" + (stats.limited ? " · limits reached" : "") + (stats.trigram ? " · FTS5 trigram" : stats.fts5 ? " · FTS5" : " · SQLite fallback")
            } catch is CancellationError {} catch {
                if !Task.isCancelled { indexStatus = "Index unavailable; local completion remains active" }
            }
        }
    }

    private var workspace: some View {
        workspaceLifecycle
        .onChange(of: selected) { old, new in
            editorJump = nil
            cursorOffset = 0
            loaded = nil
            original = ""
            preview = false
            primaryAction=nil
            if let new {
                if splitFile==new {clearSplit()}
                compactColumn = .detail
                if !tabs.contains(new) {if tabs.count>=32 {tabs.removeFirst()};tabs.append(new)}
                do {
                    let values = try new.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey])
                    guard try WorkspaceFiles.safeFile(root: root, file: new), values.isSymbolicLink != true, (values.fileSize ?? Int.max) <= 2_000_000 else { throw CocoaError(.fileReadUnsupportedScheme) }
                    #if NATIVE_WASM
                    if new.pathExtension.lowercased() == "wasm" {
                        source = ""; original = ""; loaded = new; pendingSearchJump = nil; return
                    }
                    #endif
                    source = try String(contentsOf: new, encoding: .utf8)
                    original = source
                    loaded = new
                    if let match = pendingSearchJump, match.file == new {
                        editorJump = EditorJump(line: match.line)
                    } else if let position = viewports.positions[relativeName(new)] {
                        cursorOffset = position.cursorRange(in: source).location
                        editorJump = EditorJump(line: 1, readingPosition: position)
                    }
                    pendingSearchJump = nil
                }
                catch { source = ""; selectedReadError(error) }
            } else { source = ""; clearSplit(); compactColumn = .sidebar }
        }
        .onChange(of: layout.mode) { _, _ in persistSession() }
        .onChange(of: showChat) { _, _ in persistSession() }
        .onChange(of: splitFile) { _, _ in persistSession() }
        .onChange(of: splitVertical) { _, _ in persistSession() }

        .onChange(of: columnVisibility) { _, visibility in
            if horizontalSizeClass != .compact && layout.mode != .focus {
                layout.explorerVisible = visibility != .detailOnly
                persistSession()
            }
        }
        .onChange(of:tabs){_,_ in persistSession()}
        .onChange(of:selected){_,_ in persistSession()}
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() } else { _ = save(); persistSession(); fileRevision = UUID(); indexRevision = UUID() }
        }
        .environment(\.workspaceScale, interfaceScale)
        .alert("Workspace error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
    private var zoomKeyboardCommands: some View {
        HStack {
            Button("Zoom In") { changeZoom(1) }.keyboardShortcut("+", modifiers: .command)
            Button("Zoom Out") { changeZoom(-1) }.keyboardShortcut("-", modifiers: .command)
            Button("Reset Zoom") { changeZoom(0) }.keyboardShortcut("0", modifiers: .command)
        }
        .buttonStyle(.plain)
        .frame(width: 0, height: 0)
        .clipped()
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func changeZoom(_ direction: Int) {
        interfacePercent = (direction == 0 ? .standard : interfaceScale.step(direction)).rawValue
    }

    private func changeEditorFont(_ direction: Int) {
        editorFontSize = direction == 0 ? 15 : min(24, max(11, editorFontSize + Double(direction)))
    }

    private var explorerColumn: some View {
        HStack(spacing: 0) {
            if horizontalSizeClass != .compact { WorkspaceActivityBar(actions: activityActions) }
            WorkspaceExplorerView(entries: explorerEntries, tree: explorerTree, selectedPath: selected.map { relativeName($0) },
                                  limited: explorerLimited, targetFolder:$explorerFolder, select: openPath, create: prepareCreate,
                                  relocate: prepareRelocation, remove: { item in deleteEntry = item; showDelete = true })
            if horizontalSizeClass != .compact {
                WorkspaceDivider(axis: .horizontal, title: "Resize Explorer", onDrag: resizeExplorer, onEnd: {
                    explorerDragStart = nil
                    persistSession()
                }, onAdjust: { value in
                    layout.explorerWidth += Double(value)
                    layout = layout.sanitized
                    persistSession()
                })
            }
        }
    }

    private var workspaceDetail: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    editorPane.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if terminalInitialized || showCommands { terminalDock(availableHeight: geometry.size.height) }
                }
                if showChat, let width = assistantWidth(for: geometry.size.width) {
                    assistantPane(width: width)
                }
            }
            .onChange(of: geometry.size.width, initial: true) { _, width in detailWidth = width }
        }
    }

    private func assistantWidth(for width: CGFloat) -> Double? {
        WorkspaceLayout.assistantWidth(preferred: interfaceScale.points(layout.assistantWidth), detailWidth: Double(width),
                                       compact: horizontalSizeClass == .compact)
    }

    private func assistantPane(width: Double) -> some View {
        let visible = layout.mode != .focus
        return HStack(spacing: 0) {
            WorkspaceDivider(axis: .horizontal, title: "Resize AI assistant", onDrag: { translation in
                if dragStartWidth == nil { dragStartWidth = layout.assistantWidth }
                layout.assistantWidth = (dragStartWidth ?? layout.assistantWidth) - Double(translation) / interfaceScale.factor
                layout = layout.sanitized
            }, onEnd: {
                dragStartWidth = nil
                persistSession()
            }, onAdjust: { value in
                layout.assistantWidth += Double(value)
                layout = layout.sanitized
                persistSession()
            })
            chatPane.frame(width: CGFloat(width))
        }
        .frame(width: visible ? nil : 0)
        .clipped()
        .allowsHitTesting(visible)
        .accessibilityHidden(!visible)
    }

    private func terminalDock(availableHeight: CGFloat) -> some View {
        let height = WorkspaceLayout.terminalHeight(preferred: interfaceScale.points(layout.terminalHeight),
                                                    editorColumnHeight: Double(availableHeight),
                                                    compact: horizontalSizeClass == .compact)
        let visible = terminalVisible && (height >= 100 || terminalInputFocused)
        let dockHeight = min(max(0, availableHeight), CGFloat(max(height, 100)))
        return VStack(spacing: 0) {
            WorkspaceDivider(axis: .vertical, title: "Resize terminal", onDrag: { translation in
                if commandDragStart == nil { commandDragStart = CGFloat(layout.terminalHeight) }
                layout.terminalHeight = Double((commandDragStart ?? CGFloat(layout.terminalHeight)) - translation / CGFloat(interfaceScale.factor))
                layout = layout.sanitized
            }, onEnd: {
                commandDragStart = nil
                persistSession()
            }, onAdjust: { value in
                layout.terminalHeight += Double(value)
                layout = layout.sanitized
                persistSession()
            })
            terminalToolbar
            CommandPanel(root: root, selectedScript: loaded == selected ? selected : nil, requestedRun: $requestedRun,
                         beforeRun: { allow(.runProjectCode) && save() }, afterRun: { refresh() }, presented: visible,
                         onInputFocus: { terminalInputFocused = $0 })
        }
        .frame(height: dockHeight)
        .background(.bar)
        .frame(height: visible ? nil : 0)
        .clipped()
        .allowsHitTesting(visible)
        .accessibilityHidden(!visible)
    }

    private var terminalToolbar: some View {
        HStack {
            Text("Terminal").font(.caption.weight(.semibold))
            Spacer()
            Menu {
                Button("Project Tasks", systemImage: "checklist") { if allow(.runProjectCode), save() { showProjectTasks = true } }
                Button("Problems and diagnostics", systemImage: "stethoscope") { if save() { showDiagnostics = true } }
                Button("Build logs", systemImage: "hammer") { showGitHubActions = true }
            } label: {
                Label("Development tools", systemImage: "rectangle.bottomthird.inset.filled").labelStyle(.iconOnly)
            }
            Button { showCommands = false } label: {
                Label("Hide terminal", systemImage: "xmark").labelStyle(.iconOnly)
            }
        }.padding(.horizontal, interfaceScale.points(10)).padding(.vertical, interfaceScale.points(4))
    }

    private var layoutMenu: some View {
        Menu {
            ForEach(WorkspaceLayout.Mode.allCases, id: \.self) { mode in
                Button { selectLayout(mode) } label: {
                    if layout.mode == mode { Label(mode.rawValue, systemImage: "checkmark") }
                    else { Text(mode.rawValue) }
                }
            }
            if horizontalSizeClass != .compact {
                Divider()
                Button(columnVisibility == .detailOnly ? "Show Explorer" : "Hide Explorer") { toggleExplorer() }
            }
        } label: {
            Label("Workspace layout", systemImage: "rectangle.3.group").labelStyle(.iconOnly)
        }
        .accessibilityIdentifier("workspace.layout")
    }

    private func resizeExplorer(_ translation: CGFloat) {
        if explorerDragStart == nil { explorerDragStart = layout.explorerWidth }
        layout.explorerWidth = (explorerDragStart ?? layout.explorerWidth) + Double(translation) / interfaceScale.factor
        layout = layout.sanitized
    }

    private var terminalVisible: Bool { showCommands && layout.mode != .focus }

    private func toggleTerminal() {
        if terminalVisible { showCommands = false }
        else { revealTerminal() }
    }

    private func revealTerminal() {
        if layout.mode == .focus { selectLayout(.custom) }
        showCommands = true
    }

    private func toggleExplorer() {
        if horizontalSizeClass == .compact { compactColumn = .sidebar; return }
        if layout.mode == .focus { selectLayout(.custom) }
        else { columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly }
    }

    private func openAssistant() {
        if layout.mode == .focus { selectLayout(.custom) }
        if assistantWidth(for: detailWidth) == nil { showCompactChat = true }
        else { showChat = true }
    }

    private func selectLayout(_ mode: WorkspaceLayout.Mode) {
        layout.mode = mode
        columnVisibility = mode == .focus ? .detailOnly : (layout.explorerVisible ? .all : .detailOnly)
        switch mode {
        case .developer:
            layout.explorerVisible = true
            columnVisibility = .all
            revealTerminal()
        case .assistant:
            if assistantWidth(for: detailWidth) != nil { showChat = true }
            else { showCompactChat = true }
        case .split:
            if splitFile == nil { showSplitPicker = true }
        case .focus, .custom:
            break
        }
        persistSession()
    }

    private func restoreLayout(_ savedLayout: WorkspaceLayout?) {
        if let savedLayout { layout = savedLayout.sanitized }
        else { layout.assistantWidth = legacyChatWidth; layout = layout.sanitized }
        showCommands = layout.terminalVisible
        showChat = layout.assistantVisible
        columnVisibility = layout.mode == .focus || !layout.explorerVisible ? .detailOnly : .all
    }

    private var editorPane:some View {
        VStack(spacing:0) {
            if !tabs.isEmpty {
                WorkspaceTabsView(tabs:tabs,selected:selected,dirty:source != original,select:openFile,close:closeTab)
                Divider()
            }
            if let selected {
                VStack(spacing:0) {
                    HStack {
                        Text(selected.lastPathComponent + (source != original ? " •" : "")).font(.headline).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        layoutMenu
                        if let file = runnableFile { runFileButton(file) }
                        if horizontalSizeClass == .compact || columnVisibility == .detailOnly {
                            Button(action:toggleChat) {Image(systemName:"sparkles").accessibilityLabel("AI Chat")}.keyboardShortcut("i",modifiers:[.command,.shift])
                        }
                        Button{openFind()}label:{Image(systemName:"magnifyingglass").accessibilityLabel("Find and replace")}.keyboardShortcut("f",modifiers:.command).disabled(loaded != selected || selected.pathExtension.lowercased()=="wasm")
                        Menu("Editor") {
                            Button(terminalVisible ? "Hide terminal" : "Show terminal") { toggleTerminal() }
                            Toggle("Runestone", isOn: $advancedEditor)
                            Toggle("Continue indentation", isOn: $smartIndent)
                            Toggle("Pair brackets", isOn: $pairBrackets)
                            Toggle("Coding keys",isOn:$showKeyStrip)
                            Toggle("Code overview",isOn:$editorOverview)
                            Button("Editor settings"){showEditorSettings=true}
                            Button("Insert snippet"){openSnippets()}.disabled(loaded != selected || preview || selected.pathExtension.lowercased()=="wasm")
                            if selected.pathExtension.lowercased()=="json"{Button("Format JSON"){openJSONFormat()}}
                            Button("Open second editor"){showSplitPicker=true}
                            if splitFile != nil {
                                Toggle("Stack editors vertically",isOn:$splitVertical)
                                Button("Close second editor"){if saveSplit(){clearSplit()}}
                            }
                            Button("Replace in workspace"){if save(){showWorkspaceReplace=true}}
                            Button("Find and Replace"){openFind()}.disabled(loaded != selected || selected.pathExtension.lowercased()=="wasm")
                            Button("Go to line"){lineInput="";showGoTo=true}.disabled(loaded != selected || selected.pathExtension.lowercased()=="wasm")
                            Button("Code outline") { showOutline = true }.disabled(loaded != selected)
                            Button("AI code completion"){openAICompletion()}.keyboardShortcut(" ",modifiers:[.command,.shift]).disabled(loaded != selected || preview || selected.pathExtension.lowercased()=="wasm")
                            Button("Inspect symbol") { showInspection = true }.disabled(loaded != selected || preview)
                            Button("Live language intelligence…") { if allow(.transferSource) { showLiveIntelligence = true } }.disabled(loaded != selected || preview || CodeIntelligence.Language.detect(selected) == .plain)
                            Button("Remote execution…") { if allow(.transferSource) { showRemote = true } }.disabled(loaded != selected || preview || RemoteRunProtocol.Language.detect(relativeName(selected)) == nil)
                            Button("Open AI Chat…") { openAssistant() }.keyboardShortcut("i",modifiers:[.command,.shift])
                            Button("Project Agent — create and edit files"){if allow(.runAgentTools), save(){showProjectAgent=true}}
                            Button("AI verification tasks"){if allow(.runAgentTools), save(){showAgentTasks=true}}
                            Button("Advanced Coding Agent…") { if allow(.runAgentTools), saveSplit(){clearSplit();showAgent = true} }.disabled(loaded != selected || preview || selected.pathExtension.lowercased() == "wasm")
                            Button("Workspace symbols") { if save() { showSymbols = true } }
                        }
                        Button { _ = save() } label: {
                            if horizontalSizeClass == .compact { Image(systemName:"square.and.arrow.down").accessibilityLabel("Save file") }
                            else { Text("Save") }
                        }.disabled(loaded != selected).keyboardShortcut("s",modifiers:.command)
                        if ["html", "htm"].contains(selected.pathExtension.lowercased()) {
                            Button { if (preview || allow(.runProjectCode)), save() { preview.toggle() } } label: {
                                if horizontalSizeClass == .compact { Image(systemName:preview ? "chevron.left.forwardslash.chevron.right" : "eye").accessibilityLabel(preview ? "Editor" : "Preview") }
                                else { Text(preview ? "Editor" : "Preview") }
                            }.disabled(loaded != selected)
                        }
                    }.padding(horizontalSizeClass == .compact ? 8 : 16)
                    if splitFile != nil {
                        let layout = (splitVertical || horizontalSizeClass == .compact || detailWidth < 650) ? AnyLayout(VStackLayout(spacing:0)):AnyLayout(HStackLayout(spacing:0))
                        layout {
                            primaryEditor(selected).frame(maxWidth:.infinity,maxHeight:.infinity)
                            Divider()
                            secondaryEditor.frame(maxWidth:.infinity,maxHeight:.infinity)
                        }
                    }else{primaryEditor(selected)}
                    HStack(spacing:8) {
                        Text(relativeName(selected)).lineLimit(1)
                        Spacer()
                        Text(EditorSyntax.detect(relativeName(selected)).rawValue.uppercased())
                        let position=EditorFind.position(source,offset:cursorOffset)
                        Text("Ln \(position.line), Col \(position.column)")
                        Text(source != original ? "Unsaved":"Saved")
                    }.font(.caption2).foregroundStyle(.secondary).padding(6).background(.bar)
                }
            } else {
                VStack(spacing:16) {
                    ContentUnavailableView("Select a file",systemImage:"doc.text",description:Text("Use the Explorer or Quick Open (⌘P)."))
                    layoutMenu
                    Button("New file", systemImage: "doc.badge.plus") { prepareCreate("", false) }
                    Button("Quick Open",systemImage:"magnifyingglass"){showQuickOpen=true}
                    Button("AI Chat",systemImage:"bubble.left.and.bubble.right",action:toggleChat)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
    private var runnableFile: URL? {
        guard !preview, let file = loaded, file == selected,
              LocalFileRun.Runtime.resolve(file, pythonAvailable: WorkspaceTaskRunner.pythonAvailable) != nil else { return nil }
        return file
    }

    private func runFileButton(_ file: URL) -> some View {
        Button {
            requestFileRun(file)
        } label: {
            Label("Run file locally", systemImage: "play.fill")
                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Run file locally")
        .accessibilityHint("Saves the file and opens terminal output")
        .accessibilityIdentifier("editor.run-local")
        .keyboardShortcut(.return, modifiers: .command)
    }

    private func openExecutionBackend() {
        guard let backend = nextExecutionBackend else { return }
        nextExecutionBackend = nil
        switch backend {
        case .local:
            if let file = runnableFile { requestFileRun(file) }
        case .remoteWorker:
            if allow(.transferSource), let loaded, loaded == selected, !preview,
               RemoteRunProtocol.Language.detect(relativeName(loaded)) != nil {
                showRemote = true
            }
        case .githubActions:
            showGitHubActions = true
        case .codespaces:
            showCodespaces = true
        }
    }

    private func requestFileRun(_ file: URL) {
        guard file == runnableFile, allow(.runProjectCode) else { return }
        requestedRun = LocalFileRun(file: file)
        revealTerminal()
    }

    @ViewBuilder private func primaryEditor(_ selected:URL)->some View {
        VStack(spacing:0){
            HStack(spacing:0){
                Group {
                    #if NATIVE_WASM
                    if selected.pathExtension.lowercased() == "wasm" {
                        VStack(spacing:16) {
                            Image(systemName:"cpu").font(.largeTitle)
                            Text("WebAssembly binary").font(.headline)
                            Text("Open Commands → Run Wasm to inspect and invoke a numeric function.").font(.caption)
                            Button("Open Terminal") { revealTerminal() }
                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else if preview { WebPreview(file: selected, root: root) }
                    else if loaded == selected {
                        if advancedEditor { CodeEditor(text: $source, language: .detect(selected), jump: editorJump, indexDatabase: indexDatabase, relativePath: relativeName(selected), onCursor: { cursorOffset = $0; captureViewport(selected, cursor: $0) }, onScroll: { captureViewport(selected, cursor: cursorOffset, scroll: $0) }, overviewViewport:overviewViewport, action:primaryAction,wrap:editorWrap,lineNumbers:editorLineNumbers,pageGuide:editorPageGuide,fontSize:editorFontSize,syntaxPalette:editorSyntaxPalette,keywordHex:editorKeywordHex,stringHex:editorStringHex,commentHex:editorCommentHex,indentWidth:editorIndentWidth,pairBrackets:pairBrackets).id(selected) }
                        else { BasicCodeEditor(text: $source, jump: editorJump, smartIndent: smartIndent, pairBrackets: pairBrackets, language: .detect(selected), indexDatabase: indexDatabase, relativePath: relativeName(selected), onCursor: { cursorOffset = $0; captureViewport(selected, cursor: $0) }, onScroll: { captureViewport(selected, cursor: cursorOffset, scroll: $0) }, overviewViewport:overviewViewport, action:primaryAction,fontSize:editorFontSize).id(selected) }
                    }
                    #else
                    if preview { WebPreview(file: selected, root: root) }
                    else if loaded == selected {
                        if advancedEditor { CodeEditor(text: $source, language: .detect(selected), jump: editorJump, indexDatabase: indexDatabase, relativePath: relativeName(selected), onCursor: { cursorOffset = $0; captureViewport(selected, cursor: $0) }, onScroll: { captureViewport(selected, cursor: cursorOffset, scroll: $0) }, overviewViewport:overviewViewport, action:primaryAction,wrap:editorWrap,lineNumbers:editorLineNumbers,pageGuide:editorPageGuide,fontSize:editorFontSize,syntaxPalette:editorSyntaxPalette,keywordHex:editorKeywordHex,stringHex:editorStringHex,commentHex:editorCommentHex,indentWidth:editorIndentWidth,pairBrackets:pairBrackets).id(selected) }
                        else { BasicCodeEditor(text: $source, jump: editorJump, smartIndent: smartIndent, pairBrackets: pairBrackets, language: .detect(selected), indexDatabase: indexDatabase, relativePath: relativeName(selected), onCursor: { cursorOffset = $0; captureViewport(selected, cursor: $0) }, onScroll: { captureViewport(selected, cursor: cursorOffset, scroll: $0) }, overviewViewport:overviewViewport, action:primaryAction,fontSize:editorFontSize).id(selected) }
                    }
                    #endif
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                if editorOverview && splitFile==nil && (detailWidth - CGFloat(showChat ? (assistantWidth(for: detailWidth) ?? 0) : 0))>=500 && loaded==selected && !preview && selected.pathExtension.lowercased() != "wasm" {
                    Divider()
                    EditorOverviewView(source:source,path:relativeName(selected),viewport:overviewViewport).id(selected)
                }
            }

            if showKeyStrip && loaded==selected && !preview && selected.pathExtension.lowercased() != "wasm" {
                EditorKeyStrip(perform:{primaryAction=EditorAction(kind:$0)},canComment:EditorLineEdit.commentPrefix(EditorSyntax.detect(relativeName(selected)).rawValue) != nil)
            }
        }
    }
    private var secondaryEditor:some View {
        VStack(spacing:0){
            if let file=splitFile{
                HStack{
                    Text(file.lastPathComponent+(Data(splitSource.utf8) != Data(splitOriginal.utf8) ? " •":"")).font(.caption.bold()).lineLimit(1)
                    Spacer()
                    Button{showSplitPicker=true}label:{Image(systemName:"folder").accessibilityLabel("Choose second file")}
                    Button{_=saveSplit()}label:{Image(systemName:"square.and.arrow.down").accessibilityLabel("Save second file")}
                    Button{if saveSplit(){clearSplit()}}label:{Image(systemName:"xmark").accessibilityLabel("Close second editor")}
                }.padding(8).background(.bar)
                if advancedEditor {CodeEditor(text:$splitSource,language:.detect(file),jump:splitJump,indexDatabase:indexDatabase,relativePath:relativeName(file),onCursor:{splitCursor=$0; captureViewport(file, cursor: $0, secondary: true)},onScroll:{captureViewport(file, cursor: splitCursor, scroll: $0, secondary: true)},action:secondaryAction,wrap:editorWrap,lineNumbers:editorLineNumbers,pageGuide:editorPageGuide,fontSize:editorFontSize,syntaxPalette:editorSyntaxPalette,keywordHex:editorKeywordHex,stringHex:editorStringHex,commentHex:editorCommentHex,indentWidth:editorIndentWidth,pairBrackets:pairBrackets).id(file)}
                else {BasicCodeEditor(text:$splitSource,jump:splitJump,smartIndent:smartIndent,pairBrackets:pairBrackets,language:.detect(file),indexDatabase:indexDatabase,relativePath:relativeName(file),onCursor:{splitCursor=$0; captureViewport(file, cursor: $0, secondary: true)},onScroll:{captureViewport(file, cursor: splitCursor, scroll: $0, secondary: true)},action:secondaryAction,fontSize:editorFontSize).id(file)}
                if showKeyStrip {EditorKeyStrip(perform:{secondaryAction=EditorAction(kind:$0)},canComment:EditorLineEdit.commentPrefix(EditorSyntax.detect(relativeName(file)).rawValue) != nil)}
                let position=EditorFind.position(splitSource,offset:splitCursor)
                Text("Ln \(position.line), Col \(position.column)").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func openSplitPath(_ path: String, reportFailure: Bool = true) {
        guard let file = pathsByName[path], file != splitFile,file != selected,file.pathExtension.lowercased() != "wasm",saveSplit() else{return}
        do{
            guard try WorkspaceFiles.safeFile(root:root,file:file),(try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max)<=2_000_000 else{throw EditorFind.Failure.limit}
            let text=try String(contentsOf:file,encoding:.utf8)
            guard !text.contains("\0") else{throw EditorFind.Failure.limit}
            splitSource = text
            splitOriginal = text
            let position = viewports.positions[path]
            splitCursor = position?.cursorRange(in: text).location ?? 0
            splitJump = position.map { EditorJump(line: 1, readingPosition: $0) }
            secondaryAction = nil
            splitFile = file
        } catch {
            if reportFailure { self.error = error.localizedDescription }
        }
    }
    private func clearSplit(){splitFile=nil;splitSource="";splitOriginal="";splitCursor=0;secondaryAction=nil;splitJump=nil}
    @discardableResult private func saveSplit()->Bool {
        guard let file=splitFile,Data(splitSource.utf8) != Data(splitOriginal.utf8) else{return true}
        do{
            guard file != loaded,try WorkspaceFiles.safeFile(root:root,file:file),
                  (try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max)<=2_000_000,
                  try Data(contentsOf:file)==Data(splitOriginal.utf8),
                  splitSource.utf8.count<=2_000_000 else{throw EditorFind.Failure.stale}
            try Data(splitSource.utf8).write(to:file,options:.atomic);splitOriginal=splitSource;indexRevision=UUID();return true
        }catch{self.error="Second editor: "+error.localizedDescription;return false}
    }
    private func openSnippets(){
        guard let loaded,loaded==selected,!preview,loaded.pathExtension.lowercased() != "wasm" else{return}
        snippetFile=loaded;snippetSnapshot=source;pendingSnippet=nil;showSnippets=true
    }
    private func openJSONFormat(){
        guard let loaded,loaded==selected,loaded.pathExtension.lowercased()=="json" else{return}
        formatFile=loaded;formatSnapshot=source;showJSONFormat=true
    }
    private func persistSession(){
        guard sessionRestored else{return}
        let paths = tabs.map { relativeName($0) }
        guard workspaceReady else { return }
        let splitPath = splitFile.map { relativeName($0) }
        let retainedPaths = Set(paths + [splitPath].compactMap { $0 })
        viewports.positions = viewports.positions.filter { retainedPaths.contains($0.key) }
        var savedLayout = layout
        savedLayout.terminalVisible = showCommands
        savedLayout.assistantVisible = showChat
        sessionJSON = EditorSession.store(sessionJSON, project: projectName, tabs: paths, active: selected.map { relativeName($0) },
                                         layout: savedLayout, split: splitPath, splitVertical: splitVertical,
                                         positions: viewports.positions)
    }
    @MainActor private func applyWorkspaceReplace(_ plan:WorkspaceReplace.Plan,_ paths:Set<String>) async throws{
        guard save(),let lease=RuntimeGate.shared.acquire() else{throw WorkspaceReplace.Failure(message:"Save both editors and stop running programs before applying.")}
        defer{RuntimeGate.shared.release(lease)}
        let base=root
        try await Task.detached(priority:.utility){try WorkspaceReplace.apply(root:base,plan:plan,selected:paths)}.value
        for change in plan.changes where paths.contains(change.path){
            if let loaded,relativeName(loaded)==change.path,Data(source.utf8)==Data(change.before.utf8){
                source=change.after;original=change.after;cursorOffset=0;editorJump=EditorJump(line:1)
            }
            if let splitFile,relativeName(splitFile)==change.path,Data(splitSource.utf8)==Data(change.before.utf8){
                splitSource=change.after;splitOriginal=change.after;splitCursor=0
            }
        }
        refresh();indexRevision=UUID()
    }
    @MainActor private func applyProjectAgent(_ plan:AgentProjectPlan.Plan,_ snapshots:[AgentContext.Snapshot],_ destinations:[String],_ paths:Set<String>) async throws{
        try trust.require(.runAgentTools)
        for change in plan.changes where paths.contains(change.path) {
            try await AgentEditSyntax.validate(path: change.path, replacement: change.replacement)
        }
        try trust.require(.runAgentTools)
        guard save(),let lease=RuntimeGate.shared.acquire() else{throw AgentProjectPlan.Failure(message:"Save editors and stop running programs first.")}
        defer{RuntimeGate.shared.release(lease)}
        let base=root
        try await Task.detached(priority:.utility){try AgentProjectPlan.apply(root:base,plan:plan,existing:snapshots,create:destinations,selected:paths)}.value
        for change in plan.changes where paths.contains(change.path){
            if let loaded,relativeName(loaded)==change.path,let before=snapshots.first(where:{$0.path==change.path}),Data(source.utf8)==Data(before.text.utf8){
                source=change.replacement;original=change.replacement;cursorOffset=0;editorJump=EditorJump(line:1)
            }
            if let splitFile,relativeName(splitFile)==change.path,let before=snapshots.first(where:{$0.path==change.path}),Data(splitSource.utf8)==Data(before.text.utf8){
                splitSource=change.replacement;splitOriginal=change.replacement;splitCursor=0
            }
        }
        refresh();indexRevision=UUID()
    }
    private func openAICompletion(){
        guard allow(.transferSource), let loaded,loaded==selected,!preview,loaded.pathExtension.lowercased() != "wasm" else{return}
        let path=relativeName(loaded)
        guard AgentContext.validPath(path) else{error="File is not eligible for AI context.";return}
        do{
            let context=try AgentCompletion.context(path:path,source:source,cursor:cursorOffset)
            completionRequest=AgentCompletionRequest(file:loaded,source:source,cursor:cursorOffset,context:context)
        }catch{self.error=error.localizedDescription}
    }
    private func openFind(){
        guard let loaded,loaded==selected,loaded.pathExtension.lowercased() != "wasm" else{return}
        findSnapshot=source;findFile=loaded;showFind=true
    }
    private var commands:[CommandPaletteView.Action] {
        var items:[CommandPaletteView.Action]=[
            .init(.quickOpen){showQuickOpen=true},
            .init(.save){_=save()},
            .init(.newFile){prepareCreate(explorerFolder,false)},
            .init(.newFolder){prepareCreate(explorerFolder,true)},
            .init(.projects){showProjects=true},
            .init(.importFile){showImport=true},
            .init(.trash){openTrash()},
            .init(.backends){showExecutionBackends=true},
            .init(.actions){showGitHubActions=true},
            .init(.codespaces){showCodespaces=true},
            .init(.tasks){if allow(.runProjectCode), save(){showProjectTasks=true}},
            .init(.search){if save(){showSearch=true}},
            .init(.replace){if save(){showWorkspaceReplace=true}},
            .init(.symbols){if save(){showSymbols=true}},
            .init(.terminal){toggleTerminal()},
            .init(.chat){toggleChat()},
            .init(.agent){if allow(.runAgentTools), save(){showProjectAgent=true}},
            .init(.verify){if allow(.runAgentTools), save(){showAgentTasks=true}},
            .init(.diagnostics){if save(){showDiagnostics=true}},
            .init(.refresh){refresh()},
            .init(.settings){showEditorSettings=true},
            .init(.overview){editorOverview.toggle()},
            .init(.explorer){toggleExplorer()},
            .init(.focus){selectLayout(layout.mode == .focus ? .custom : .focus)},
            .init(.zoomIn) { changeZoom(1) },
            .init(.zoomOut) { changeZoom(-1) },
            .init(.zoomReset) { changeZoom(0) },
            .init(.editorFontLarger) { changeEditorFont(1) },
            .init(.editorFontSmaller) { changeEditorFont(-1) },
            .init(.editorFontReset) { changeEditorFont(0) }
        ]
        #if NATIVE_GIT
        items.append(.init(.git){if save(){showGit=true}})
        #endif
        if let file = runnableFile {
            items.append(.init(.runFile) { requestFileRun(file) })
        }
        if loaded != nil {
            items.append(.init(.snippets){openSnippets()})
            if loaded?.pathExtension.lowercased()=="json"{items.append(.init(.format){openJSONFormat()})}
            items.append(.init(.split){showSplitPicker=true})
            items.append(.init(.find){openFind()})
            items.append(.init(.line){lineInput="";showGoTo=true})
            items.append(.init(.outline){showOutline=true})
            items.append(.init(.completion){openAICompletion()})
            items.append(.init(.inspect){showInspection=true})
        }
        return items
    }

    private var activityActions: [WorkspaceActivity] {
        let entries = Dictionary(uniqueKeysWithValues: commands.map { ($0.id, $0) })
        let destinations: [(WorkspaceCommand, String)] = [
            (.search, "Workspace search"), (.git, "Source Control"),
            (.backends, "Run and debug"), (.terminal, "Terminal"), (.actions, "GitHub Actions"),
            (.chat, "AI assistant"), (.diagnostics, "Diagnostics"), (.settings, "Appearance & Editor")
        ]
        return destinations.compactMap { command, title in
            guard let entry = entries[command] else { return nil }
            return WorkspaceActivity(id: command.id, title: title, icon: command.details.icon, perform: entry.perform)
        }
    }

    private func captureViewport(_ file: URL, cursor: Int, scroll: CGPoint? = nil, secondary: Bool = false) {
        guard secondary ? splitFile == file : loaded == file && selected == file else { return }
        // Scroll callbacks bypass SwiftUI state and use the file's already validated path.
        let base = workspaceURLPathPrefix
        guard file.path.hasPrefix(base) else { return }
        let path = String(file.path.dropFirst(base.count))
        var position = viewports.positions[path] ?? WorkspaceReadingPosition(cursor: cursor)
        position.cursor = cursor
        if let scroll {
            position.scrollX = Double(scroll.x)
            position.scrollY = Double(scroll.y)
        }
        viewports.positions[path] = position
    }
    private func openProject(_ name:String)->Bool {
        guard !importingFile,save(),let lease=RuntimeGate.shared.acquire() else{return false}
        defer{RuntimeGate.shared.release(lease)}
        do{_=try ProjectLibrary.root(documents:documents,name:name);persistSession();switchProject(name);return true}
        catch{self.error=error.localizedDescription;return false}
    }
    private func importFile(_ url:URL)throws {
        guard !importingFile,save() else{return}
        guard let lease=RuntimeGate.shared.acquire() else{throw ProjectLibrary.Failure(message:"Stop the running program before importing.")}
        let base=root
        importingFile=true
        Task{@MainActor in
            defer{importingFile=false;RuntimeGate.shared.release(lease)}
            do{
                let imported=try await Task.detached(priority:.utility){
                    let access=url.startAccessingSecurityScopedResource()
                    defer{if access{url.stopAccessingSecurityScopedResource()}}
                    return try ProjectLibrary.importFile(url,into:base)
                }.value
                refresh()
                // Binary and oversized files remain in Explorer rather than opening as text.
                if ["py","js","cjs","mjs","swift","rs","c","cpp","h","hpp","json","html","css","txt","md","wasm"].contains(imported.pathExtension.lowercased()),
                   ((try? imported.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? Int.max) <= 2_000_000 {openFile(imported)}
            }catch{self.error=error.localizedDescription}
        }
    }
    private func toggleChat() {
        if layout.mode == .focus { selectLayout(.custom) }
        if assistantWidth(for: detailWidth) == nil { showCompactChat = true }
        else { showChat.toggle() }
    }
    private var workspaceURLPathPrefix: String { root.path + "/" }
    private var chatPane:some View {
        WorkspaceChatView(projectName:projectName,session:$chatSession,root:root,
                          allowWorkspaceContext: trust == .trusted, availablePaths:orderedPaths,
                          path:loaded.map{relativeName($0)},
                          source:loaded != nil && loaded==selected && !preview && loaded?.pathExtension.lowercased() != "wasm" ? source:nil,
                          apply:{path,before,replacement in
            guard let loaded, relativeName(loaded) == path else { throw AgentProtocol.Failure.stale }
            try await applyAgentBufferEdit(file: loaded, expected: before, replacement: replacement)
        }, undo: { path, expected, original in
            guard let loaded, loaded == selected, relativeName(loaded) == path, !preview,
                  Data(source.utf8) == Data(expected.utf8) else { throw AgentProtocol.Failure.stale }
            source = original
            editorJump = EditorJump(line: 1)
            cursorOffset = 0
        }, projectAgent: { openChatDestination(.project) },
                          advanced: { openChatDestination(.advanced) },
                          close: { showChat = false; showCompactChat = false })
    }
    @MainActor private func applyAgentBufferEdit(file: URL, expected: String, replacement: String) async throws {
        try trust.require(.runAgentTools)
        guard loaded == file, selected == file, !preview else { throw AgentProtocol.Failure.stale }
        try AgentProtocol.validateEdit(expected: expected, current: source, replacement: replacement, path: relativeName(file))
        try await AgentEditSyntax.validate(path: relativeName(file), replacement: replacement)
        try trust.require(.runAgentTools)
        guard loaded == file, selected == file, !preview else { throw AgentProtocol.Failure.stale }
        try AgentProtocol.validateEdit(expected: expected, current: source, replacement: replacement, path: relativeName(file))
        source = replacement
        editorJump = EditorJump(line: 1)
        cursorOffset = 0
    }

    private enum ChatDestination { case project, advanced }

    private func openChatDestination(_ destination: ChatDestination) {
        guard allow(.runAgentTools), save() else { return }
        pendingChatDestination = destination
        if showCompactChat { showCompactChat = false }
        else { openPendingChatDestination() }
    }

    private func openPendingChatDestination() {
        guard let destination = pendingChatDestination else { return }
        pendingChatDestination = nil
        switch destination {
        case .project: showProjectAgent = true
        case .advanced:
            guard let loaded, loaded == selected, !preview, loaded.pathExtension.lowercased() != "wasm" else { return }
            clearSplit()
            showAgent = true
        }
    }

    private func openPath(_ path:String) {
        guard let file = pathsByName[path] else { return }
        openFile(file)
    }
    private func openFile(_ file:URL) {
        guard save() else{return}
        if !tabs.contains(file) {
            if tabs.count>=32 {tabs.removeFirst()}
            tabs.append(file)
        }
        selected=file;compactColumn = .detail
    }
    private func closeTab(_ file:URL) {
        guard selected != file || save() else{return}
        let index=tabs.firstIndex(of:file) ?? 0
        tabs.removeAll{$0==file}
        if selected==file {selected=tabs.isEmpty ? nil:tabs[min(index,tabs.count-1)]}
    }
    private func allow(_ operation: WorkspaceTrust.Operation) -> Bool {
        do {
            try trust.require(operation)
            return true
        } catch {
            trustAction = "Inspect the project before trusting it. If you trust it, retry your action after confirming."
            showTrust = true
            return false
        }
    }

    private func prepareCreate(_ parent:String,_ folder:Bool) {
        createParent=parent
        name=""
        createFolderMode=folder;showCreate=true
    }
    private func prepareRelocation(_ entry: WorkspaceFiles.Entry, _ action: WorkspaceEntryAction) {
        relocationEntry = entry
        entryAction = action
        switch action {
        case .rename: relocationPath = entry.name
        case .move: relocationPath = entry.path
        case .copy: relocationPath = WorkspaceFiles.suggestedCopyPath(entry.path)
        }
        showRelocation = true
    }

    private func relocateSelected() {
        guard let entry = relocationEntry, save() else { return }
        guard let lease = RuntimeGate.shared.acquire() else { error = "Another runtime is busy."; return }
        if entryAction == .copy {
            let base = root
            let destination = relocationPath
            copyingEntry = true
            Task { @MainActor in
                defer { copyingEntry = false; RuntimeGate.shared.release(lease) }
                do {
                    _ = try await Task.detached(priority: .utility) {
                        try WorkspaceFiles.copyFile(root: base, path: entry.path, destination: destination)
                    }.value
                    refresh()
                } catch { self.error = error.localizedDescription }
            }
            return
        }
        defer { RuntimeGate.shared.release(lease) }
        do {
            let old = root.appendingPathComponent(entry.path, isDirectory: entry.directory)
            let new: URL
            if entryAction == .move {
                new = try WorkspaceFiles.moveEntry(root: root, path: entry.path, destination: relocationPath, directory: entry.directory)
            } else {
                new = try WorkspaceFiles.renameEntry(root: root, path: entry.path, newName: relocationPath, directory: entry.directory)
            }
            remapOpenFiles(from: old, to: new, directory: entry.directory)
            refresh()
        } catch { self.error = error.localizedDescription }
    }
    private func deleteSelected() {
        guard let item=deleteEntry,save() else{return}
        guard let lease=RuntimeGate.shared.acquire() else{error="Another runtime is busy.";return}
        defer{RuntimeGate.shared.release(lease)}
        do {
            let storage = try WorkspaceTrash.location(project: projectName)
            try WorkspaceTrash.move(root: root, storage: storage, path: item.path, directory: item.directory)
            let file=root.appendingPathComponent(item.path)
            closeRemovedFile(file)
            refresh()
        }catch{self.error=error.localizedDescription}
    }
    private func applyAgentFileOperation(_ action: AgentFileOperation.Action, _ snapshot: AgentContext.Snapshot) throws {
        try trust.require(.runAgentTools)
        try mutateWorkspace {
            let original = root.appendingPathComponent(snapshot.path)
            if let target = try AgentFileOperation.apply(action, snapshot: snapshot, root: root, trashStorage: {
                try WorkspaceTrash.location(project: projectName)
            }) {
                remapOpenFiles(from: original, to: target, directory: false)
            } else {
                closeRemovedFile(original)
            }
            refresh()
        }
    }

    private func remapOpenFiles(from original: URL, to destination: URL, directory: Bool) {
        func remap(_ url: URL) -> URL {
            WorkspaceFiles.relocatedURL(url, from: original, to: destination, directory: directory)
        }
        let base = workspaceURLPathPrefix
        var positions: [String: WorkspaceReadingPosition] = [:]
        for (path, position) in viewports.positions {
            let target = remap(root.appendingPathComponent(path)).path
            if target.hasPrefix(base) { positions[String(target.dropFirst(base.count))] = position }
        }
        viewports.positions = positions
        tabs = tabs.map(remap)
        splitFile = splitFile.map(remap)
        selected = selected.map(remap)
    }

    private func closeRemovedFile(_ file: URL) {
        tabs.removeAll { $0 == file }
        if splitFile == file { clearSplit() }
        if selected == file { selected = tabs.last }
    }

    private func openTrash() {
        do {
            trashStorage = try WorkspaceTrash.location(project: projectName)
            showTrash = true
        } catch {
            self.error = error.localizedDescription
        }
    }
    private func mutateWorkspace(_ operation: () throws -> Void) throws {
        guard save() else {
            throw ProjectLibrary.Failure(message: "Save both editors before changing the workspace.")
        }
        guard let lease = RuntimeGate.shared.acquire() else {
            throw ProjectLibrary.Failure(message: "Another runtime is busy.")
        }
        defer { RuntimeGate.shared.release(lease) }
        try operation()
    }
    private func relativeName(_ file: URL) -> String {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let path = file.resolvingSymlinksInPath().standardizedFileURL.path
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : file.lastPathComponent
    }
    private func selectedReadError(_ failure: Error) { error = failure.localizedDescription }
    private func refresh() {
        fileRevision = UUID()
    }
    private func create() {
        guard save() else { return }
        do {
            let clean=try WorkspaceFiles.creationPath(parent:createParent,name:name)
            if !createParent.isEmpty { _=try WorkspaceFiles.existing(root:root,path:createParent,directory:true) }
            if createFolderMode { _=try WorkspaceFiles.createFolder(root:root,path:clean);explorerFolder=clean;name="";refresh() }
            else { let url=try WorkspaceFiles.create(root:root,path:clean);name="";refresh();selected=url }
        }
        catch { self.error = error.localizedDescription }
    }
    private func write(_ text: String, to url: URL) {
        do { try text.write(to: url, atomically: true, encoding: .utf8) }
        catch { self.error = error.localizedDescription }
    }
    @discardableResult private func save() -> Bool {
        guard saveSplit() else{return false}
        guard let loaded, Data(source.utf8) != Data(original.utf8) else { return true }
        guard loaded.pathExtension.lowercased() != "wasm" else { error = "Binary files cannot be saved as text."; return false }
        do {
            guard try WorkspaceFiles.safeFile(root: root, file: loaded) else {
                error = "Workspace path validation failed: " + relativeName(loaded)
                return false
            }
            guard try Data(contentsOf:loaded) == Data(original.utf8) else {
                error = "File changed outside PocketDev. Copy your edits before reopening."
                return false
            }
            try source.write(to: loaded, atomically: true, encoding: .utf8)
            original = source
            indexRevision = UUID()
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
}

struct WebPreview: UIViewRepresentable {
    let file: URL
    let root: URL
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.loadFileURL(file, allowingReadAccessTo: root)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        if view.url != file { view.loadFileURL(file, allowingReadAccessTo: root) }
    }
}
