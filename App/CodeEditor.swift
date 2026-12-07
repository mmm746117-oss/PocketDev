import SwiftUI
import Runestone
import TreeSitterPythonRunestone
import TreeSitterJavaScriptRunestone
import TreeSitterSwiftRunestone
import TreeSitterRustRunestone
import TreeSitterCRunestone
import TreeSitterCPPRunestone
import TreeSitterHTMLRunestone
import TreeSitterCSSRunestone
import TreeSitterJSONRunestone
import TreeSitterAstroRunestone
import TreeSitterBashRunestone
import TreeSitterCSharpRunestone
import TreeSitterElixirRunestone
import TreeSitterElmRunestone
import TreeSitterGoRunestone
import TreeSitterHaskellRunestone
import TreeSitterJavaRunestone
import TreeSitterJSON5Runestone
import TreeSitterJuliaRunestone
import TreeSitterLaTeXRunestone
import TreeSitterLuaRunestone
import TreeSitterMarkdownRunestone
import TreeSitterOCamlRunestone
import TreeSitterPerlRunestone
import TreeSitterPHPRunestone
import TreeSitterRRunestone
import TreeSitterRubyRunestone
import TreeSitterSCSSRunestone
import TreeSitterSQLRunestone
import TreeSitterSvelteRunestone
import TreeSitterTOMLRunestone
import TreeSitterTSXRunestone
import TreeSitterTypeScriptRunestone
import TreeSitterYAMLRunestone

private struct PocketDevBracket:CharacterPair {
    let leading:String
    let trailing:String
}

struct CodeEditor: UIViewRepresentable {
    @Binding var text: String
    var language: CodeIntelligence.Language = .plain
    var jump: EditorJump? = nil
    var indexDatabase: URL? = nil
    var relativePath = ""
    var onCursor: (Int) -> Void = { _ in }
    var onScroll: (CGPoint) -> Void = { _ in }
    var overviewViewport:EditorOverviewViewport?=nil
    var action: EditorAction? = nil
    var wrap=true
    var lineNumbers=true
    var pageGuide=false
    var fontSize=15.0
    var syntaxPalette="default"
    var keywordHex=""
    var stringHex=""
    var commentHex=""
    var indentWidth=4
    var pairBrackets=true
    private var themeKey:String { "\(fontSize)|\(syntaxPalette)|\(keywordHex)|\(stringHex)|\(commentHex)" }
    private func makeTheme()->PocketDevEditorTheme { PocketDevEditorTheme(size:fontSize,palette:syntaxPalette,keyword:keywordHex,string:stringHex,comment:commentHex) }
    private var grammar: TreeSitterLanguage? {
        let syntax=relativePath.isEmpty ? (EditorSyntax(rawValue:language.rawValue) ?? .plain):EditorSyntax.detect(relativePath)
        switch syntax {
        case .python: return .python
        case .javascript: return .javaScript
        case .swift: return .swift
        case .rust: return .rust
        case .c: return .c
        case .cpp: return .cpp
        case .html: return .html
        case .css: return .css
        case .json: return .json
        case .astro: return .astro
        case .bash: return .bash
        case .csharp: return .cSharp
        case .elixir: return .elixir
        case .elm: return .elm
        case .go: return .go
        case .haskell: return .haskell
        case .java: return .java
        case .json5: return .json5
        case .julia: return .julia
        case .latex: return .latex
        case .lua: return .lua
        case .markdown: return .markdown
        case .ocaml: return .ocaml
        case .perl: return .perl
        case .php: return .php
        case .r: return .r
        case .ruby: return .ruby
        case .scss: return .scss
        case .sql: return .sql
        case .svelte: return .svelte
        case .toml: return .toml
        case .tsx: return .tsx
        case .typescript: return .typeScript
        case .yaml: return .yaml
        case .plain: return nil
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let container = CompletionHost()
        container.clipsToBounds = true
        let view = CompletionTextView(frame: .zero)
        view.accessibilityIdentifier = "workspace.code-editor"
        let theme=makeTheme()
        context.coordinator.appliedThemeKey=themeKey
        if let grammar {
            view.setState(TextViewState(text: text, theme: theme, language: grammar))
        } else { view.theme=theme;view.text = text }
        // DefaultTheme uses appearance-sensitive foreground colors. Keep the canvas in the same appearance.
        view.backgroundColor = .systemBackground
        view.showLineNumbers = lineNumbers
        view.isLineWrappingEnabled=wrap
        view.showPageGuide=pageGuide
        view.pageGuideColumn=80
        view.indentStrategy = .space(length:[2,4,8].contains(indentWidth) ? indentWidth:4)
        view.characterPairs=pairBrackets ? [PocketDevBracket(leading:"(",trailing:")"),PocketDevBracket(leading:"[",trailing:"]"),PocketDevBracket(leading:"{",trailing:"}")] : []
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.editorDelegate = context.coordinator
        let bar = context.coordinator.accessory
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.isHidden = true
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([view.topAnchor.constraint(equalTo: container.topAnchor), view.bottomAnchor.constraint(equalTo: container.bottomAnchor), view.leadingAnchor.constraint(equalTo: container.leadingAnchor), view.trailingAnchor.constraint(equalTo: container.trailingAnchor)])
        bar.translatesAutoresizingMaskIntoConstraints = true
        container.addSubview(bar)
        context.coordinator.host = container
        context.coordinator.activeView = view
        container.coordinator = context.coordinator
        view.onLayout = { [weak coordinator = context.coordinator, weak view] in
            if let view {
                coordinator?.positionSuggestions(view)
                coordinator?.parent.onScroll(view.contentOffset)
                if let coordinator { coordinator.parent.overviewViewport?.report(view,path:coordinator.parent.relativePath) }
            }
        }
        return container
    }
    func updateUIView(_ container: UIView, context: Context) {
        guard let view = context.coordinator.activeView else { return }
        context.coordinator.parent = self
        if context.coordinator.appliedThemeKey != themeKey {
            view.theme=makeTheme();context.coordinator.appliedThemeKey=themeKey
        }
        if view.showLineNumbers != lineNumbers {view.showLineNumbers=lineNumbers}
        if view.isLineWrappingEnabled != wrap {view.isLineWrappingEnabled=wrap}
        if view.showPageGuide != pageGuide {view.showPageGuide=pageGuide}
        let strategy=IndentStrategy.space(length:[2,4,8].contains(indentWidth) ? indentWidth:4)
        if view.indentStrategy != strategy {view.indentStrategy=strategy}
        if view.characterPairs.isEmpty == pairBrackets {view.characterPairs=pairBrackets ? [PocketDevBracket(leading:"(",trailing:")"),PocketDevBracket(leading:"[",trailing:"]"),PocketDevBracket(leading:"{",trailing:"}")] : []}
        if view.text != text { view.text = text }
        if let action,context.coordinator.lastAction != action.id {
            context.coordinator.lastAction=action.id
            let expected=text
            let coordinator=context.coordinator
            DispatchQueue.main.async { [weak view,weak coordinator] in
                guard let view,let coordinator,coordinator.parent.action?.id==action.id,
                      view.window != nil,view.markedTextRange==nil,Data(view.text.utf8)==Data(expected.utf8) else{return}
                switch action.kind {
                case .insert(let value): _=view.becomeFirstResponder();view.insertText(value)
                case .undo: view.undoManager?.undo()
                case .redo: view.undoManager?.redo()
                case .line(let operation,let indent):
                    let prefix=EditorLineEdit.commentPrefix(EditorSyntax.detect(coordinator.parent.relativePath).rawValue)
                    if let edit=try? EditorLineEdit.prepare(view.text,selection:view.selectedRange,operation:operation,indent:[2,4,8].contains(indent) ? indent:4,prefix:prefix){
                        view.replaceText(in:BatchReplaceSet(replacements:[.init(range:edit.range,text:edit.replacement)]))
                        view.selectedRange=edit.selection
                        view.scrollRangeToVisible(edit.selection)
                        coordinator.parent.text=view.text
                        coordinator.parent.onCursor(edit.selection.location)
                    }
                }
            }
        }
        if let jump, context.coordinator.lastJump != jump.id {
            context.coordinator.lastJump = jump.id
            if let range = jump.range(in: text) {
                view.selectedRange = range
                view.scrollRangeToVisible(range)
                if let position = jump.readingPosition {
                    DispatchQueue.main.async { [weak view, weak coordinator = context.coordinator] in
                        guard let view, coordinator?.lastJump == jump.id else { return }
                        position.restoreOffset(in: view)
                    }
                }
            }
        }
    }
    final class CompletionTextView: Runestone.TextView {
        var onLayout: (() -> Void)?
        override func layoutSubviews() { super.layoutSubviews(); onLayout?() }
    }
    final class CompletionHost: UIView {
        weak var coordinator: Coordinator?
        override var keyCommands: [UIKeyCommand]? {
            guard coordinator?.menuVisible == true else { return super.keyCommands }
            return [UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, "\r", UIKeyCommand.inputEscape].map { input in
                let command = UIKeyCommand(input: input, modifierFlags: [], action: #selector(handleKey(_:)))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }
        @objc private func handleKey(_ command: UIKeyCommand) { coordinator?.handleKey(command.input ?? "") }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let view = coordinator?.activeView { coordinator?.positionSuggestions(view) }
        }
    }
    final class Coordinator: NSObject, TextViewDelegate {
        var parent: CodeEditor
        var appliedThemeKey=""
        weak var activeView: Runestone.TextView?
        weak var host: UIView?
        private var task: Task<Void, Never>?
        private var candidates: [String] = []
        private var snapshot = ""
        private var cursor = 0
        private var prefix = ""
        var lastJump: UUID?
        var lastAction: UUID?
        private var highlighted = 0
        var menuVisible: Bool { !accessory.isHidden && !candidates.isEmpty }
        lazy var accessory: UIStackView = {
            let bar = UIStackView()
            bar.axis = .vertical
            bar.distribution = .fillEqually
            bar.backgroundColor = .secondarySystemBackground
            bar.layer.borderWidth = 1
            bar.layer.borderColor = UIColor.separator.cgColor
            return bar
        }()
        private func clearRows() {
            for row in accessory.arrangedSubviews {
                accessory.removeArrangedSubview(row)
                row.removeFromSuperview()
            }
        }
        init(_ parent: CodeEditor) { self.parent = parent; lastAction=parent.action?.id }
        func textViewDidChange(_ textView: Runestone.TextView) {
            parent.text = textView.text
            DispatchQueue.main.async { [weak self, weak textView] in
                if let textView { self?.schedule(textView) }
            }
        }
        func textViewDidChangeSelection(_ textView: Runestone.TextView) { parent.onCursor(textView.selectedRange.location); schedule(textView) }
        func textViewDidBeginEditing(_ textView: Runestone.TextView) { schedule(textView) }
        func textViewDidEndEditing(_ textView: Runestone.TextView) { task?.cancel(); candidates = []; clearRows(); accessory.isHidden = true }
        private func focused(_ view: UIView) -> Bool {
            view.isFirstResponder || view.subviews.contains { focused($0) }
        }
        private func schedule(_ view: Runestone.TextView) {
            task?.cancel()
            candidates = []; clearRows(); accessory.isHidden = true
            activeView = view
            guard focused(view), view.markedTextRange == nil, view.selectedRange.length == 0, parent.language != .plain else { return }
            let source = view.text
            let end = view.selectedRange.location
            let language = parent.language
            guard let token = CompletionPrefix.extract(source, cursor: end) ?? (language == .python && LocalIntelligence.dotAtCursor(source, cursor: end) ? "" : nil) else { return }
            task = Task { @MainActor [weak self, weak view] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                let analysis = Task.detached(priority: .userInitiated) {
                    (CodeIntelligence.symbols(in: source, language: language), LocalIntelligence.completion(source: source, cursor: end, prefix: token, language: language))
                }
                let (local, intelligent) = await withTaskCancellationHandler {
                    await analysis.value
                } onCancel: { analysis.cancel() }
                guard !Task.isCancelled, let owner = self else { return }
                let external: [String]
                if intelligent.override == nil, let database = owner.parent.indexDatabase {
                    external = await WorkspaceIndexService.shared.completions(database: database, prefix: token, language: language, excluding: owner.parent.relativePath)
                } else { external = [] }
                let lexical = CodeIntelligence.completions(prefix: token, symbols: local, language: language, workspace: external)
                var seen = Set<String>()
                let matches = intelligent.override ?? (intelligent.preferred + lexical).filter { seen.insert($0).inserted }
                guard !Task.isCancelled, let self, let view, self.focused(view), view.text == source, view.selectedRange == NSRange(location: end, length: 0), view.markedTextRange == nil else { return }
                self.snapshot = source; self.cursor = end; self.prefix = token
                self.candidates = Array(matches.prefix(6))
                self.highlighted = 0
                self.accessory.isHidden = self.candidates.isEmpty
                self.clearRows()
                for (index, candidate) in self.candidates.enumerated() {
                    let button = UIButton(type: .system)
                    var configuration = UIButton.Configuration.plain()
                    configuration.title = candidate
                    configuration.image = UIImage(systemName: "textformat")
                    configuration.imagePadding = 10
                    configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
                    button.configuration = configuration
                    button.contentHorizontalAlignment = .leading
                    button.tag = index
                    button.addTarget(self, action: #selector(self.accept(_:)), for: .touchUpInside)
                    self.accessory.addArrangedSubview(button)
                }
                self.updateHighlight()
                self.positionSuggestions(view)
            }
        }
        func positionSuggestions(_ view: Runestone.TextView) {
            guard let host, !candidates.isEmpty, view.text == snapshot,
                  view.selectedRange == NSRange(location: cursor, length: 0), view.markedTextRange == nil,
                  let selection = view.selectedTextRange else { accessory.isHidden = true; return }
            let caret = view.convert(view.caretRect(for: selection.end), to: host)
            guard !caret.isNull, !caret.isInfinite, host.bounds.intersects(caret.insetBy(dx: -2, dy: -2)) else { accessory.isHidden = true; return }
            let width = min(host.bounds.width, 260)
            let height: CGFloat = CGFloat(candidates.count) * 38
            guard height <= host.bounds.height, width > 0 else { accessory.isHidden = true; return }
            let x = max(0, min(caret.minX, host.bounds.width - width))
            let y = caret.maxY + height + 4 <= host.bounds.height ? caret.maxY + 4 : max(0, caret.minY - height - 4)
            accessory.frame = CGRect(x: x, y: y, width: width, height: height)
            accessory.layer.cornerRadius = 10
            accessory.clipsToBounds = true
            accessory.isHidden = false
        }
        private func updateHighlight() {
            for (index, row) in accessory.arrangedSubviews.enumerated() { row.backgroundColor = index == highlighted ? UIColor.tertiarySystemFill : .clear }
        }
        func handleKey(_ input: String) {
            guard menuVisible else { return }
            switch input {
            case UIKeyCommand.inputUpArrow: highlighted = max(0, highlighted - 1); updateHighlight()
            case UIKeyCommand.inputDownArrow: highlighted = min(candidates.count - 1, highlighted + 1); updateHighlight()
            case "\r": acceptIndex(highlighted)
            case UIKeyCommand.inputEscape: task?.cancel(); candidates = []; clearRows(); accessory.isHidden = true
            default: break
            }
        }
        @objc private func accept(_ item: UIButton) { acceptIndex(item.tag) }
        private func acceptIndex(_ index: Int) {
            guard let view = activeView, candidates.indices.contains(index), view.text == snapshot, view.selectedRange == NSRange(location: cursor, length: 0), view.markedTextRange == nil else { return }
            let suffix = String(candidates[index].dropFirst(prefix.count))
            candidates = []; clearRows(); accessory.isHidden = true
            view.insertText(suffix)
        }
    }
}

struct BasicCodeEditor: UIViewRepresentable {
    @Binding var text: String
    var jump: EditorJump? = nil
    var smartIndent = true
    var pairBrackets = true
    var language: CodeIntelligence.Language = .plain
    var indexDatabase: URL? = nil
    var relativePath = ""
    var onCursor: (Int) -> Void = { _ in }
    var onScroll: (CGPoint) -> Void = { _ in }
    var overviewViewport:EditorOverviewViewport?=nil
    var action: EditorAction? = nil
    var fontSize=15.0
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = OverviewTextView()
        view.onLayout = { [weak coordinator=context.coordinator,weak view] in
            if let view,let coordinator { coordinator.parent.overviewViewport?.report(view,path:coordinator.parent.relativePath) }
        }
        view.accessibilityIdentifier = "workspace.code-editor"
        view.font = .monospacedSystemFont(ofSize: CGFloat(max(11,min(24,fontSize))), weight: .regular)
        view.backgroundColor = .systemBackground
        view.textColor = .label
        view.tintColor = .systemBlue
        view.isEditable = true
        view.isSelectable = true
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.text = text
        view.delegate = context.coordinator
        view.inputAccessoryView = context.coordinator.accessory
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        let size=CGFloat(max(11,min(24,fontSize)))
        if view.font?.pointSize != size {view.font = .monospacedSystemFont(ofSize:size,weight:.regular)}
        if view.text != text { view.text = text }
        if let action,context.coordinator.lastAction != action.id {
            context.coordinator.lastAction=action.id
            let expected=text
            let coordinator=context.coordinator
            DispatchQueue.main.async { [weak view,weak coordinator] in
                guard let view,let coordinator,coordinator.parent.action?.id==action.id,
                      view.window != nil,view.markedTextRange==nil,Data((view.text ?? "").utf8)==Data(expected.utf8) else{return}
                switch action.kind {
                case .insert(let value): _=view.becomeFirstResponder();view.insertText(value)
                case .undo: view.undoManager?.undo()
                case .redo: view.undoManager?.redo()
                case .line(let operation,let indent):
                    let prefix=EditorLineEdit.commentPrefix(EditorSyntax.detect(coordinator.parent.relativePath).rawValue)
                    if let edit=try? EditorLineEdit.prepare(view.text ?? "",selection:view.selectedRange,operation:operation,indent:[2,4,8].contains(indent) ? indent:4,prefix:prefix),
                       let start=view.position(from:view.beginningOfDocument,offset:edit.range.location),
                       let end=view.position(from:start,offset:edit.range.length),
                       let range=view.textRange(from:start,to:end){
                        view.replace(range,withText:edit.replacement)
                        view.selectedRange=edit.selection
                        view.scrollRangeToVisible(edit.selection)
                        coordinator.parent.text=view.text ?? ""
                        coordinator.parent.onCursor(edit.selection.location)
                    }
                }
            }
        }
        if let jump, context.coordinator.lastJump != jump.id {
            context.coordinator.lastJump = jump.id
            if let range = jump.range(in: text) {
                view.selectedRange = range
                view.scrollRangeToVisible(range)
                if let position = jump.readingPosition {
                    DispatchQueue.main.async { [weak view, weak coordinator = context.coordinator] in
                        guard let view, coordinator?.lastJump == jump.id else { return }
                        position.restoreOffset(in: view)
                    }
                }
            }
        }
    }
    final class OverviewTextView:UITextView {
        var onLayout:(()->Void)?
        override func layoutSubviews(){super.layoutSubviews();onLayout?()}
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        weak var activeView: UITextView?
        private var completionTask: Task<Void, Never>?
        private var candidates: [String] = []
        private var snapshot = ""
        private var cursor = 0
        private var prefix = ""
        lazy var accessory: UIToolbar = {
            let bar = UIToolbar()
            bar.sizeToFit()
            return bar
        }()
        private func clearSuggestions() {
            candidates = []
            accessory.items = [UIBarButtonItem(title: "Suggestions", style: .plain, target: nil, action: nil)]
            accessory.items?.first?.isEnabled = false
        }
        private func schedule(_ view: UITextView) {
            completionTask?.cancel()
            clearSuggestions()
            guard view.isFirstResponder, view.markedTextRange == nil, view.selectedRange.length == 0, parent.language != .plain else { return }
            let source = view.text ?? ""
            let end = view.selectedRange.location
            let language = parent.language
            guard let token = CompletionPrefix.extract(source, cursor: end) ?? (language == .python && LocalIntelligence.dotAtCursor(source, cursor: end) ? "" : nil) else { return }
            completionTask = Task { @MainActor [weak self, weak view] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                let analysis = Task.detached(priority: .userInitiated) {
                    (CodeIntelligence.symbols(in: source, language: language), LocalIntelligence.completion(source: source, cursor: end, prefix: token, language: language))
                }
                let (local, intelligent) = await withTaskCancellationHandler {
                    await analysis.value
                } onCancel: { analysis.cancel() }
                guard !Task.isCancelled, let owner = self else { return }
                let external: [String]
                if intelligent.override == nil, let database = owner.parent.indexDatabase {
                    external = await WorkspaceIndexService.shared.completions(database: database, prefix: token, language: language, excluding: owner.parent.relativePath)
                } else { external = [] }
                let lexical = CodeIntelligence.completions(prefix: token, symbols: local, language: language, workspace: external)
                var seen = Set<String>()
                let matches = intelligent.override ?? (intelligent.preferred + lexical).filter { seen.insert($0).inserted }
                guard !Task.isCancelled, let self, let view, view.isFirstResponder, view.text == source, view.selectedRange == NSRange(location: end, length: 0), view.markedTextRange == nil else { return }
                self.snapshot = source
                self.cursor = end
                self.prefix = token
                self.candidates = Array(matches.prefix(4))
                self.accessory.items = self.candidates.enumerated().map { index, candidate in
                    let item = UIBarButtonItem(title: candidate, style: .plain, target: self, action: #selector(self.acceptSuggestion(_:)))
                    item.tag = index
                    return item
                }
            }
        }
        @objc private func acceptSuggestion(_ sender: UIBarButtonItem) {
            guard let view = activeView, candidates.indices.contains(sender.tag), view.text == snapshot, view.selectedRange == NSRange(location: cursor, length: 0), view.markedTextRange == nil else { return }
            let suffix = String(candidates[sender.tag].dropFirst(prefix.count))
            clearSuggestions()
            view.insertText(suffix)
        }
        func textViewDidBeginEditing(_ textView: UITextView) { activeView = textView; schedule(textView) }
        func textViewDidEndEditing(_ textView: UITextView) { completionTask?.cancel(); clearSuggestions(); activeView = nil }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            parent.onScroll(scrollView.contentOffset)
            parent.overviewViewport?.report(scrollView,path:parent.relativePath)
        }
        func textViewDidChangeSelection(_ textView: UITextView) { parent.onCursor(textView.selectedRange.location); schedule(textView) }
        var lastJump: UUID?
        var lastAction: UUID?
        var parent: BasicCodeEditor
        init(_ parent: BasicCodeEditor) { self.parent = parent; lastAction=parent.action?.id }
        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text; schedule(textView) }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            if parent.pairBrackets, parent.language != .plain, view.markedTextRange == nil, range.length == 0,
               let closing = ["(": ")", "[": "]", "{": "}"][replacement] {
                view.insertText(replacement + closing)
                view.selectedRange = NSRange(location: range.location + 1, length: 0)
                return false
            }
            guard parent.smartIndent, replacement == "\n", view.markedTextRange == nil, range.length == 0 else { return true }
            let source = view.text as NSString
            guard range.location <= source.length else { return true }
            let before = source.substring(to: range.location)
            let line = before.components(separatedBy: .newlines).last ?? ""
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            guard !indent.isEmpty else { return true }
            view.insertText("\n" + indent)
            return false
        }
    }
}

struct EditorJump {
    let id = UUID()
    let line: Int
    var offset: Int? = nil
    var length: Int = 0
    var readingPosition: WorkspaceReadingPosition? = nil
    func range(in text: String) -> NSRange? {
        if let readingPosition { return readingPosition.cursorRange(in: text) }
        if let offset {
            guard offset>=0,length>=0,offset<=text.utf16.count,length<=text.utf16.count-offset else{return nil}
            let range=NSRange(location:offset,length:length)
            return Range(range,in:text) != nil ? range:nil
        }
        return Self.range(in:text,line:line)
    }
    static func range(in text: String, line: Int) -> NSRange? {
        guard line > 0 else { return nil }
        let source = text as NSString
        var offset = 0
        for _ in 1..<line {
            guard offset < source.length else { return nil }
            let next = NSMaxRange(source.lineRange(for: NSRange(location: offset, length: 0)))
            guard next > offset else { return nil }
            offset = next
        }
        return NSRange(location: offset, length: 0)
    }
}

enum CompletionPrefix {
    static func extract(_ source: String, cursor: Int) -> String? {
        guard source.utf8.count <= 1_048_576, cursor >= 0, cursor <= source.utf16.count,
              let index = String.Index(utf16Offset: cursor, in: source).samePosition(in: source) else { return nil }
        let token = String(source[..<index].reversed().prefix(129).prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }.reversed())
        return token.isEmpty || token.count > 128 ? nil : token
    }
}


private extension WorkspaceReadingPosition {
    func restoreOffset(in view: UIScrollView) {
        guard let scrollX, let scrollY else { return }
        view.layoutIfNeeded()
        let inset = view.adjustedContentInset
        let maxX = max(-inset.left, view.contentSize.width - view.bounds.width + inset.right)
        let maxY = max(-inset.top, view.contentSize.height - view.bounds.height + inset.bottom)
        view.setContentOffset(CGPoint(x: min(CGFloat(scrollX), maxX), y: min(CGFloat(scrollY), maxY)), animated: false)
    }
}
