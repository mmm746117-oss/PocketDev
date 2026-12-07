import UIKit
import Runestone

/// Preserve Runestone's native selection/gutter behavior while allowing user font and token colors.
final class PocketDevEditorTheme:Runestone.Theme {
    private let base=DefaultTheme()
    private let palette:String
    private let overrides:[String:UIColor]
    let font:UIFont
    let lineNumberFont:UIFont
    init(size:Double,palette:String,keyword:String,string:String,comment:String){
        let point=CGFloat(size.isFinite ? max(11,min(24,size)):15)
        font = .monospacedSystemFont(ofSize:point,weight:.regular)
        lineNumberFont = .monospacedSystemFont(ofSize:point,weight:.regular)
        self.palette=palette
        var values:[String:UIColor]=[:]
        for (name,hex) in [("keyword",keyword),("string",string),("comment",comment)] {
            if let color=Self.color(hex){values[name]=color}
        }
        overrides=values
    }
    private static func color(_ hex:String)->UIColor? {
        let text=hex.hasPrefix("#") ? String(hex.dropFirst()):hex
        guard text.utf8.count==6,text.utf8.allSatisfy({(48...57).contains($0)||(65...70).contains($0)||(97...102).contains($0)}),let n=UInt32(text,radix:16) else{return nil}
        return UIColor(red:CGFloat((n>>16)&255)/255,green:CGFloat((n>>8)&255)/255,blue:CGFloat(n&255)/255,alpha:1)
    }
    private func adaptive(_ light:String,_ dark:String)->UIColor {
        UIColor{traits in Self.color(traits.userInterfaceStyle == .dark ? dark:light) ?? .label}
    }
    var textColor:UIColor{base.textColor}
    var gutterBackgroundColor:UIColor{base.gutterBackgroundColor}
    var gutterHairlineColor:UIColor{base.gutterHairlineColor}
    var lineNumberColor:UIColor{base.lineNumberColor}
    var selectedLineBackgroundColor:UIColor{base.selectedLineBackgroundColor}
    var selectedLinesLineNumberColor:UIColor{base.selectedLinesLineNumberColor}
    var selectedLinesGutterBackgroundColor:UIColor{base.selectedLinesGutterBackgroundColor}
    var invisibleCharactersColor:UIColor{base.invisibleCharactersColor}
    var pageGuideHairlineColor:UIColor{base.pageGuideHairlineColor}
    var pageGuideBackgroundColor:UIColor{base.pageGuideBackgroundColor}
    var markedTextBackgroundColor:UIColor{base.markedTextBackgroundColor}
    func fontTraits(for highlightName:String)->FontTraits{base.fontTraits(for:highlightName)}
    func textColor(for highlightName:String)->UIColor?{
        let group=String(highlightName.split(separator:".").first ?? "")
        if palette=="custom",let color=overrides[group]{return color}
        switch (palette,group){
        case ("ocean","keyword"):return adaptive("0054A6","82B7FF")
        case ("ocean","string"):return adaptive("17694A","91DDB4")
        case ("ocean","comment"):return adaptive("53677C","9FAFC3")
        case ("ocean","function"):return adaptive("6C3A8A","D5B0FF")
        case ("violet","keyword"):return adaptive("7233A8","D4A6FF")
        case ("violet","string"):return adaptive("8A4725","FFC18E")
        case ("violet","comment"):return adaptive("686173","B6ADC7")
        case ("violet","function"):return adaptive("075F73","7ADCEB")
        case ("forest","keyword"):return adaptive("005D45","8DDBA6")
        case ("forest","string"):return adaptive("854319","F3CB88")
        case ("forest","comment"):return adaptive("536B60","A6BDB0")
        case ("forest","function"):return adaptive("245C90","8BC9E3")
        case ("amber","keyword"):return adaptive("8A4300","FFC36A")
        case ("amber","string"):return adaptive("356327","B0E0A0")
        case ("amber","comment"):return adaptive("6C6154","B9ADA0")
        case ("amber","function"):return adaptive("71419A","D8B5FF")
        default:return base.textColor(for:highlightName)
        }
    }
}
