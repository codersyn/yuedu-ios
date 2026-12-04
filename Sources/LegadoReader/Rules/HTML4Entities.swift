import Foundation
import SwiftSoup

/// HTML 4 named entities as enumerated by https://www.w3.org/TR/html4/sgml/entities.html .
/// Name membership is data; decoding uses the existing SwiftSoup dependency.
enum HTML4Entities {
    private static let regex = try! NSRegularExpression(pattern: #"&(#(?:[xX][0-9a-fA-F]+|[0-9]+)|[A-Za-z][A-Za-z0-9]+);"#)
    private static let names = Set("""
    AElig Aacute Acirc Agrave Alpha Aring Atilde Auml Beta Ccedil Chi Dagger Delta ETH Eacute Ecirc Egrave Epsilon
    Eta Euml Gamma Iacute Icirc Igrave Iota Iuml Kappa Lambda Mu Ntilde Nu OElig Oacute Ocirc Ograve Omega
    Omicron Oslash Otilde Ouml Phi Pi Prime Psi Rho Scaron Sigma THORN Tau Theta Uacute Ucirc Ugrave Upsilon
    Uuml Xi Yacute Yuml Zeta aacute acirc acute aelig agrave alefsym alpha amp and ang aring asymp atilde
    auml bdquo beta brvbar bull cap ccedil cedil cent chi circ clubs cong copy crarr cup curren dArr
    dagger darr deg delta diams divide eacute ecirc egrave empty emsp ensp epsilon equiv eta eth euml euro
    exist fnof forall frac12 frac14 frac34 frasl gamma ge gt hArr harr hearts hellip iacute icirc iexcl igrave
    image infin int iota iquest isin iuml kappa lArr lambda lang laquo larr lceil ldquo le lfloor lowast
    loz lrm lsaquo lsquo lt macr mdash micro middot minus mu nabla nbsp ndash ne ni not notin
    nsub ntilde nu oacute ocirc oelig ograve oline omega omicron oplus or ordf ordm oslash otilde otimes ouml
    para part permil perp phi pi piv plusmn pound prime prod prop psi quot rArr radic rang raquo
    rarr rceil rdquo real reg rfloor rho rlm rsaquo rsquo sbquo scaron sdot sect shy sigma sigmaf sim
    spades sub sube sum sup sup1 sup2 sup3 supe szlig tau there4 theta thetasym thinsp thorn tilde times
    trade uArr uacute uarr ucirc ugrave uml upsih upsilon uuml weierp xi yacute yen yuml zeta zwj zwnj
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    static func unescape(_ text: String) throws -> String {
        guard text.utf8.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("HTML 实体解码超过 8 MiB") }
        let ns = text as NSString
        var matches: [NSTextCheckingResult] = []; var expired = false
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            if ProcessInfo.processInfo.systemUptime > deadline || matches.count >= 100000 { expired = true; stop.pointee = true }
            else if let match { matches.append(match) }
        }
        guard !expired else { throw ReaderError.unsupported("HTML 实体解码超过执行限制") }
        var output = ""; var start = 0
        for match in matches {
            output += ns.substring(with: NSRange(location: start, length: match.range.location - start))
            let name = ns.substring(with: match.range(at: 1))
            let entity = ns.substring(with: match.range)
            if name.hasPrefix("#") {
                let hex = name.lowercased().hasPrefix("#x")
                let digits = name.dropFirst(hex ? 2 : 1)
                if let value = UInt32(digits, radix: hex ? 16 : 10), value <= UInt32(Int32.max) {
                    guard let scalar = UnicodeScalar(value) else { throw ReaderError.unsupported("HTML 数字实体不属于可表示的 Unicode 标量") }
                    output += String(scalar)
                } else { output += entity }
            } else if name == "lang" { output += "\u{2329}" }
            else if name == "rang" { output += "\u{232a}" }
            else if names.contains(name) {
                output += try Entities.unescape(entity)
            } else { output += entity }
            start = NSMaxRange(match.range)
        }
        output += ns.substring(from: start)
        return output
    }
}
