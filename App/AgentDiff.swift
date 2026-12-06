import Foundation

/// Bounded line LCS for review only, not a patch or application mechanism.
enum AgentDiff {
    static func preview(before: String, after: String) -> String {
        if Data(before.utf8) == Data(after.utf8) { return "No changes." }
        guard before.utf8.count <= 65536, after.utf8.count <= 65536 else { return AgentProtocol.preview(before:before,after:after) }
        let a = before.components(separatedBy:"\n").map { Data($0.utf8) }
        let b = after.components(separatedBy:"\n").map { Data($0.utf8) }
        guard a.count <= 500, b.count <= 500 else { return AgentProtocol.preview(before:before,after:after) }
        let n = a.count, m = b.count, stride = m+1
        var table = [UInt16](repeating:0,count:(n+1)*stride)
        for i in (0..<n).reversed() {
            for j in (0..<m).reversed() {
                table[i*stride+j] = a[i] == b[j] ? 1+table[(i+1)*stride+j+1] : max(table[(i+1)*stride+j],table[i*stride+j+1])
            }
        }
        var i=0,j=0,oldCount=0,newCount=0,unchanged=0
        var rows:[String]=[]
        var clipped=false
        func flush() { if unchanged>0 { rows.append("  … \(unchanged) unchanged lines");unchanged=0 } }
        func append(_ marker:String,_ data:Data) {
            let line=String(decoding:data,as:UTF8.self)
            if rows.count>=240 { clipped=true;return }
            rows.append(marker+String(line.prefix(240)))
            if line.count>240 { clipped=true }
        }
        while i<n || j<m {
            if i<n && j<m && a[i]==b[j] { unchanged+=1;i+=1;j+=1 }
            else if i<n && (j==m || table[(i+1)*stride+j]>=table[i*stride+j+1]) { flush();append("- ",a[i]);oldCount+=1;i+=1 }
            else { flush();append("+ ",b[j]);newCount+=1;j+=1 }
        }
        flush()
        let body=rows.joined(separator:"\n")
        let limited=clipped || body.utf8.count>48000
        return "− \(oldCount) / + \(newCount) lines\n"+String(body.prefix(12000))+(limited || body.count>12000 ? "\n[Preview truncated — review complete file]":"")
    }
}
