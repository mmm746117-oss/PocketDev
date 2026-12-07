import Foundation

/// Highlighting modes are intentionally independent of semantic intelligence and runtimes.
enum EditorSyntax: String, CaseIterable, Sendable {
    case plain, python, javascript, swift, rust, c, cpp, html, css, json
    case astro, bash, csharp, elixir, elm, go, haskell, java, json5, julia, latex, lua, markdown, ocaml, perl, php, r, ruby, scss, sql, svelte, toml, tsx, typescript, yaml
    static func detect(_ path: String) -> Self {
        let name = (path as NSString).lastPathComponent.lowercased()
        switch name {
        case "dockerfile", "makefile": return .plain
        case "gemfile", "rakefile", "podfile": return .ruby
        case "bashrc", "bash_profile", "profile", ".bashrc", ".bash_profile", ".profile": return .bash
        default: break
        }
        switch (name as NSString).pathExtension {
        case "py", "pyw", "pyi": return .python
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "swift": return .swift
        case "rs": return .rust
        case "c", "h": return .c
        case "cpp", "cc", "cxx", "hpp", "hh", "hxx": return .cpp
        case "html", "htm": return .html
        case "css": return .css
        case "json": return .json
        case "astro": return .astro
        case "sh", "bash": return .bash
        case "cs": return .csharp
        case "ex", "exs": return .elixir
        case "elm": return .elm
        case "go": return .go
        case "hs": return .haskell
        case "java": return .java
        case "json5": return .json5
        case "jl": return .julia
        case "tex", "sty", "cls": return .latex
        case "lua": return .lua
        case "md", "markdown": return .markdown
        case "ml", "mli": return .ocaml
        case "pl", "pm": return .perl
        case "php": return .php
        case "r": return .r
        case "rb": return .ruby
        case "scss": return .scss
        case "sql": return .sql
        case "svelte": return .svelte
        case "toml": return .toml
        case "tsx": return .tsx
        case "ts", "mts", "cts": return .typescript
        case "yaml", "yml": return .yaml
        default: return .plain
        }
    }
}

/// Bounded, sampled overview, not a second syntax-rendering editor.
enum EditorOverview {
    struct Viewport: Equatable, Sendable {
        let progress:Double
        let visibleFraction:Double
        var topFraction:Double { progress*(1-visibleFraction) }
        init(offset:Double,content:Double,visible:Double) {
            guard offset.isFinite,content.isFinite,visible.isFinite,content>0,visible>0 else {
                progress=0;visibleFraction=1;return
            }
            visibleFraction=min(1,visible/content)
            let extent=max(0,content-visible)
            progress=extent>0 ? max(0,min(1,offset/extent)):0
        }
        static func seek(y:Double,height:Double,marker:Double,anchor:Double)->Double {
            guard y.isFinite,height.isFinite,marker.isFinite,anchor.isFinite,height>marker else{return 0}
            return max(0,min(1,(y-anchor)/(height-marker)))
        }
    }
    struct Row: Sendable, Equatable {
        let line: Int
        let indent: Int
        let width: Int
    }
    struct Map: Sendable, Equatable {
        let lineCount: Int
        let rows: [Row]
        func line(at fraction: Double) -> Int {
            guard fraction.isFinite else { return 1 }
            return 1 + Int((Double(max(0,lineCount-1)) * max(0,min(1,fraction))).rounded())
        }
    }
    static func build(_ source: String) throws -> Map {
        guard source.utf8.count <= 2_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let ns=source as NSString
        var start=0, count=0, sampleEvery=1, rows:[Row]=[]
        while start<ns.length {
            try Task.checkCancellation()
            let range=ns.lineRange(for:NSRange(location:start,length:0))
            let end=NSMaxRange(range)
            guard end>start else { break }
            count+=1
            if (count-1)%sampleEvery==0 {
                var indent=0, width=0, inIndent=true
                for i in start..<min(end,start+160) {
                    let c=ns.character(at:i)
                    if [10,13,0x2028,0x2029,0x85].contains(Int(c)) { break }
                    let spaces = c==9 ? 4:1
                    if inIndent && (c==32 || c==9) {indent+=spaces}else{inIndent=false}
                    width+=spaces
                }
                rows.append(.init(line:count,indent:min(40,indent),width:min(120,max(0,width-indent))))
                if rows.count>=512 { sampleEvery*=2;rows=rows.filter{($0.line-1)%sampleEvery==0} }
            }
            start=end
        }
        if ns.length==0 || [10,13,0x2028,0x2029,0x85].contains(Int(ns.character(at:ns.length-1))) { count+=1 }
        return .init(lineCount:max(1,count),rows:rows)
    }
}
