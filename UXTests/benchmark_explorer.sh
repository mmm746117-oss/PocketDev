#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation

let entries = (0..<100).flatMap { folder -> [WorkspaceFiles.Entry] in
    let path = "module-\(folder)"
    return [.init(path: path, directory: true)] +
        (0..<100).reversed().map { .init(path: "\(path)/file-\($0).swift", directory: false) }
}
let selections = (0..<8).map { Set(["module-\($0)", "module-\($0 + 10)"]) }
let tree = WorkspaceFiles.ExplorerTree(entries)
let expected = selections.map { WorkspaceFiles.visibleEntries(entries, expanded: $0) }
var legacy: [Double] = []
var reused: [Double] = []

func measure(_ perform: (Set<String>) -> [WorkspaceFiles.Entry]) -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    for (index, expanded) in selections.enumerated() {
        precondition(perform(expanded) == expected[index])
    }
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}

for trial in 0..<7 {
    if trial.isMultiple(of: 2) {
        legacy.append(measure { WorkspaceFiles.visibleEntries(entries, expanded: $0) })
        reused.append(measure { tree.visibleEntries(expanded: $0) })
    } else {
        reused.append(measure { tree.visibleEntries(expanded: $0) })
        legacy.append(measure { WorkspaceFiles.visibleEntries(entries, expanded: $0) })
    }
}
func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
print("Entries: \(entries.count), toggles per trial: \(selections.count), paired trials: \(legacy.count)")
print(String(format: "Rebuild median: %.3f ms, reuse median: %.3f ms", median(legacy), median(reused)))
SWIFT
swiftc -O App/WorkspaceFiles.swift "$scratch/main.swift" -o "$scratch/explorer-bench"
"$scratch/explorer-bench"
