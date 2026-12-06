import Foundation

/// Explicit cursor insertion; context is bounded and the entire local buffer is checked before apply.
enum AgentCompletion {
    struct Context: Codable, Equatable, Sendable {
        let path: String
        let before: String
        let after: String
    }
    struct Insertion: Sendable {
        let text: String
        let cursor: Int
    }
    enum Failure: LocalizedError {
        case invalid, stale, limit
        var errorDescription: String? {
            switch self {
            case .invalid: return "Invalid cursor or completion response."
            case .stale: return "The editor or cursor changed. Request a new completion."
            case .limit: return "Completion exceeds the size limit."
            }
        }
    }
    static func context(path:String,source:String,cursor:Int) throws -> Context {
        guard source.utf8.count<=2_000_000 else {throw Failure.limit}
        guard !source.contains("\0"),cursor>=0,cursor<=source.utf16.count,
              let range=Range(NSRange(location:cursor,length:0),in:source) else{throw Failure.invalid}
        // Use whole Characters to avoid splitting surrogate pairs, combining marks or CRLF.
        var left=range.lowerBound,right=range.upperBound,bytes=0
        while left>source.startIndex {
            let next=source.index(before:left),n=source[next..<left].utf8.count
            if bytes+n>8192{break};bytes+=n;left=next
        }
        bytes=0
        while right<source.endIndex {
            let next=source.index(after:right),n=source[right..<next].utf8.count
            if bytes+n>4096{break};bytes+=n;right=next
        }
        return Context(path:path,before:String(source[left..<range.lowerBound]),after:String(source[range.upperBound..<right]))
    }
    static func parse(_ response:String)throws->String {
        guard response.utf8.count<=32768,
              let object=(try? JSONSerialization.jsonObject(with:Data(response.utf8))) as? [String:Any],
              Set(object.keys)==["insertion"],let value=object["insertion"] as? String,
              !value.contains("\0") else{throw Failure.invalid}
        guard value.utf8.count<=8192 else{throw Failure.limit}
        return value
    }
    static func insert(expected:String,current:String,expectedCursor:Int,currentCursor:Int,value:String)throws->Insertion {
        guard expectedCursor==currentCursor,Data(expected.utf8)==Data(current.utf8) else{throw Failure.stale}
        guard !value.contains("\0"),value.utf8.count<=8192,current.utf8.count+value.utf8.count<=2_000_000 else{throw Failure.limit}
        guard currentCursor>=0,currentCursor<=current.utf16.count,
              let range=Range(NSRange(location:currentCursor,length:0),in:current) else{throw Failure.invalid}
        var result=current;result.insert(contentsOf:value,at:range.lowerBound)
        let offset=currentCursor+value.utf16.count
        // Inserting a combining character may merge with the following grapheme.
        // Snap to its end rather than leave the editor with an invalid selection boundary.
        let ns=result as NSString
        let target=Range(NSRange(location:offset,length:0),in:result) != nil ? offset : NSMaxRange(ns.rangeOfComposedCharacterSequence(at:min(offset,ns.length-1)))
        return Insertion(text:result,cursor:target)
    }
}
