#if NATIVE_WASM
import Foundation

enum WasmRuntime {
    struct Result: Sendable {
        let output: String
        let succeeded: Bool
    }
    static let addFixture = Data([0,97,115,109,1,0,0,0,1,7,1,96,2,127,127,1,127,3,2,1,0,7,7,1,3,97,100,100,0,0,10,9,1,7,0,32,0,32,1,106,11])
    static let spinFixture = Data([0,97,115,109,1,0,0,0,1,5,1,96,0,1,127,3,2,1,0,7,8,1,4,115,112,105,110,0,0,10,11,1,9,0,3,64,12,0,11,65,0,11])
    static func execute(file:URL,root:URL,export:String,args:[Int32]) async -> Result {
        await Task.detached(priority:.userInitiated) {
            do {
                guard try WorkspaceFiles.safeFile(root:root,file:file),
                      file.pathExtension.lowercased() == "wasm",
                      try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]).isRegularFile == true,
                      try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {
                    return Result(output:"Invalid workspace WebAssembly file.",succeeded:false)
                }
                let handle = try FileHandle(forReadingFrom:file)
                defer { try? handle.close() }
                let bytes = try handle.read(upToCount:1_048_577) ?? Data()
                return invoke(bytes:bytes,export:export,args:args)
            } catch { return Result(output:error.localizedDescription,succeeded:false) }
        }.value
    }
    static func execute(bytes:Data,export:String,args:[Int32]) async -> Result {
        await Task.detached(priority:.userInitiated) { invoke(bytes:bytes,export:export,args:args) }.value
    }
    static func numeric(file:URL,root:URL,export:String?,arguments:String = "") async -> Result {
        await Task.detached(priority:.userInitiated) {
            do {
                guard file.pathExtension.lowercased() == "wasm", try WorkspaceFiles.safeFile(root:root,file:file) else {
                    return Result(output:"Invalid workspace WebAssembly file.",succeeded:false)
                }
                let handle = try FileHandle(forReadingFrom:file)
                defer { try? handle.close() }
                let data = try handle.read(upToCount:1_048_577) ?? Data()
                return invokeNumeric(data,export:export,arguments:arguments)
            } catch { return Result(output:error.localizedDescription,succeeded:false) }
        }.value
    }
    static func numeric(bytes:Data,export:String?,arguments:String = "") async -> Result {
        await Task.detached(priority:.userInitiated) { invokeNumeric(bytes,export:export,arguments:arguments) }.value
    }
    private static func invokeNumeric(_ data:Data,export:String?,arguments:String) -> Result {
        let name = Array((export ?? "").utf8), args = Array(arguments.utf8)
        guard !data.isEmpty, data.count <= 1_048_576, name.count <= 128, args.count <= 1024,
              export == nil || !name.isEmpty, let lease = RuntimeGate.shared.acquire() else {
            return Result(output:"Invalid input, oversized module or another runtime is busy.",succeeded:false)
        }
        defer { RuntimeGate.shared.release(lease) }
        var out = [UInt8](repeating:0,count:32768)
        let status = data.withUnsafeBytes { data in
            name.withUnsafeBufferPointer { name in
                args.withUnsafeBufferPointer { args in
                    out.withUnsafeMutableBufferPointer { out in
                        pd_wasm_numeric(data.bindMemory(to:UInt8.self).baseAddress,data.count,
                            name.baseAddress,name.count,args.baseAddress,args.count,out.baseAddress,out.count)
                    }
                }
            }
        }
        let text = String(decoding:out.prefix(while:{$0 != 0}),as:UTF8.self)
        return Result(output:status != 0 && text.isEmpty ? "WebAssembly call failed (\(status))." : text,succeeded:status == 0)
    }
    private static func invoke(bytes:Data,export:String,args:[Int32]) -> Result {
        guard bytes.count <= 1_048_576, !bytes.isEmpty, !export.isEmpty, export.utf8.count <= 128, args.count <= 2,
              let lease = RuntimeGate.shared.acquire() else {
            return Result(output:"Invalid input, oversized module or another runtime is busy.",succeeded:false)
        }
        defer { RuntimeGate.shared.release(lease) }
        let name = Array(export.utf8)
        var error = [UInt8](repeating:0,count:1024)
        var value:Int32 = 0
        let status = bytes.withUnsafeBytes { data in
            name.withUnsafeBufferPointer { name in
                args.withUnsafeBufferPointer { args in
                    error.withUnsafeMutableBufferPointer { error in
                        pd_wasm_run_i32(data.bindMemory(to:UInt8.self).baseAddress,bytes.count,
                            name.baseAddress,name.count,args.baseAddress,args.count,&value,error.baseAddress,error.count)
                    }
                }
            }
        }
        if status == 0 { return Result(output:String(value),succeeded:true) }
        let message = String(decoding:error.prefix(while:{$0 != 0}),as:UTF8.self)
        return Result(output:message.isEmpty ? "WebAssembly call failed (\(status))." : message,succeeded:false)
    }
}
#endif
