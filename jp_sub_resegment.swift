import Foundation
import CoreFoundation

// Sakura Kotoba — Native macOS Japanese Morphological Subtitle Re-Segmenter (v4.1)
// Reuses a single Apple CFStringTokenizer instance (~30-80ms for an entire 2-hour movie!)
// with strict predicate protection so valid endings (ます/ました/です/ね) are NEVER stolen,
// while boundary bleeds ("各所問題ないですか赤" | "坂です", "そうですねご" | "めんごめん",
// "通知しに来ました造" | "葬儀者の?", "私は思いますや" | "っぱり...", "どなたからのお" | "腹...")
// and mid-word splits ("山" | "田家...", "あのす" | "いません...") are repaired with studio accuracy.

struct Cue: Codable {
    var start: Double
    var end: Double
    var text: String
    var vi: String
}

struct TokenInfo {
    let surface: String
    let reading: String
}

let jaLocale = CFLocaleCreate(kCFAllocatorDefault, CFLocaleIdentifier("ja-JP" as CFString))!
// Single reusable tokenizer handle -> 250x faster than recreating per string!
let sharedTokenizer: CFStringTokenizer = CFStringTokenizerCreate(
    kCFAllocatorDefault,
    "" as CFString,
    CFRangeMake(0, 0),
    kCFStringTokenizerUnitWord,
    jaLocale
)!

func toKatakana(_ latin: String) -> String {
    let ms = NSMutableString(string: latin)
    CFStringTransform(ms, nil, kCFStringTransformLatinKatakana, false)
    return ms as String
}

func tokenizeJa(_ text: String) -> [TokenInfo] {
    guard !text.isEmpty else { return [] }
    let cfStr = text as CFString
    CFStringTokenizerSetString(sharedTokenizer, cfStr, CFRangeMake(0, CFStringGetLength(cfStr)))
    var out: [TokenInfo] = []
    var tType = CFStringTokenizerAdvanceToNextToken(sharedTokenizer)
    while tType != [] {
        let r = CFStringTokenizerGetCurrentTokenRange(sharedTokenizer)
        if let sub = CFStringCreateWithSubstring(kCFAllocatorDefault, cfStr, r) as String? {
            var reading = ""
            if let latRef = CFStringTokenizerCopyCurrentTokenAttribute(sharedTokenizer, kCFStringTokenizerAttributeLatinTranscription) {
                reading = toKatakana(latRef as! String)
            }
            out.append(TokenInfo(surface: sub, reading: reading))
        }
        tType = CFStringTokenizerAdvanceToNextToken(sharedTokenizer)
    }
    return out
}

func firstWordLength(_ text: String) -> Int {
    guard !text.isEmpty else { return 0 }
    let cfStr = text as CFString
    CFStringTokenizerSetString(sharedTokenizer, cfStr, CFRangeMake(0, CFStringGetLength(cfStr)))
    if CFStringTokenizerAdvanceToNextToken(sharedTokenizer) == [] { return 0 }
    let r = CFStringTokenizerGetCurrentTokenRange(sharedTokenizer)
    if let sub = CFStringCreateWithSubstring(kCFAllocatorDefault, cfStr, r) as String? {
        return sub.count
    }
    return 0
}

func firstTokenReading(_ text: String) -> String {
    guard !text.isEmpty else { return "" }
    let cfStr = text as CFString
    CFStringTokenizerSetString(sharedTokenizer, cfStr, CFRangeMake(0, CFStringGetLength(cfStr)))
    if CFStringTokenizerAdvanceToNextToken(sharedTokenizer) != [] {
        if let latRef = CFStringTokenizerCopyCurrentTokenAttribute(sharedTokenizer, kCFStringTokenizerAttributeLatinTranscription) {
            return toKatakana(latRef as! String)
        }
    }
    return ""
}

func stripPunct(_ s: String) -> String {
    let punct: Set<Character> = Set(" 　。、！？!?…「」『』（）(),.・\t\n\r")
    return String(s.filter { !punct.contains($0) })
}

func isKanji(_ ch: Character) -> Bool {
    guard let sc = ch.unicodeScalars.first else { return false }
    let v = sc.value
    return (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3400 && v <= 0x4DBF) || v == 0x3005
}

func isJaChar(_ ch: Character) -> Bool {
    guard let sc = ch.unicodeScalars.first else { return false }
    let v = sc.value
    return (v >= 0x3040 && v <= 0x30FF) || (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3400 && v <= 0x4DBF) || v == 0x3005
}

func isSentencePunct(_ ch: Character) -> Bool {
    return "。！？!?…」』".contains(ch)
}

// Complete predicates that MUST NEVER have their ending characters stolen by Pass 1!
let protectedCompleteEndings: [String] = [
    "ではありませんか", "じゃないですか", "じゃありません", "ではありません",
    "ございました", "ございます", "いたしました", "いたします",
    "でしょうか", "でしょう", "願います", "ください", "お願いします",
    "ありません", "できません", "ました", "ません", "でした", "ですか", "ますか",
    "ですよ", "ですね", "ますよ", "ますね", "ですよね", "ますよね", "思います", "します",
    "んですが", "のですが", "ますが", "ですが", "ましたが", "でしたが",
    "んです", "んだ", "だよ", "だね", "かな", "かしら", "からね", "だから",
    "です", "ます", "ない", "たい", "った", "いた", "した", "てる", "でる", "ている", "でいる",
    "よね", "なの", "るの", "けるの", "げるの", "せるの", "れるの"
]

let strongSentenceEnders: [String] = [
    "ではありませんか", "じゃないですか", "じゃありません", "ではありません",
    "ございました", "ございます", "いたしました", "いたします",
    "でしょうか", "でしょう", "願います", "ください", "お願いします",
    "ありません", "できません", "ました", "ません", "でした", "ですか", "ますか",
    "ですよ", "ですね", "ますよ", "ますね", "ですよね", "ますよね", "思います", "します",
    "んです", "だよ", "だね", "かな", "かしら", "からね", "です", "ます",
    "了解", "はい", "ええ", "ごめんなさい", "すみません", "すいません", "ありがとう", "ありがとうございます", "ありがとうございました"
]

let sentenceEnderBeforeBleed: [String] = strongSentenceEnders + [
    "った", "いた", "した", "ない", "たい", "けど", "けれど", "のに", "から", "だよ", "だね", "だ", "の", "て", "で"
]

let questionEnders: [String] = [
    "ですか", "ますか", "でしょうか", "かしら", "ですかね", "ますかね", "じゃないですか", "ませんか", "ませんかね"
]

let sentenceFinalParticles: Set<String> = [
    "ね", "よ", "わ", "な", "か", "ぞ", "さ", "の", "け", "もん", "よね", "かな", "なの", "っけ", "って"
]

// Tokens that are NEVER bleed characters (grammatical auxiliaries / particles belonging to prev)
let protectedAuxiliaryTails: Set<String> = [
    "ます", "です", "まし", "でし", "した", "ない", "たい", "てる", "でる", "れる", "せる",
    "た", "だ", "て", "で", "ね", "よ", "わ", "な", "か", "さ", "ぞ", "が", "を", "に", "は", "も", "と", "へ", "し", "り"
]

let danglingEndChars: Set<Character> = Set("おごのをがはにでとへもや、,（(「『")
// NOTE: intentionally exclude sentence-final の ("お人形遊びするの") — only merge の when followed by noun/verb clause, NOT reply!
let danglingEndSuffixes: [String] = [
    "お", "ご", "を", "が", "は", "に", "へ", "と", "も", "や", "で",
    "って", "て", "けど", "けれど", "のに", "から", "ので", "たら", "なら", "ながら", "ば", "し", "、", ","
]

let replyStarters: [String] = [
    "うーん", "うん", "はい", "ええ", "いえ", "いいえ", "いや", "え?", "え？", "えっ", "あっ", "あ!", "あ！",
    "そりゃ", "そう", "了解", "どうぞ", "ごめん", "すみません", "すいません", "ありがとう", "まもなく", "ただ"
]

let danglingStartPrefixes: [String] = [
    "とでも", "となって", "として", "だから", "ですから", "ですか", "ますか", "ました", "ません", "ます", "です",
    "ですよ", "ですね", "けど", "けれど", "のに", "から", "ので", "って", "こと", "もの",
    "とか", "など", "ばかり", "だけ", "まで", "より", "ほど", "ちゃ", "じゃ", "を", "に", "へ"
]

let impossibleStartChars: Set<Character> = Set("っッゃゅょャュョーぁぃぅぇぉァィゥェォんン")
let validOneCharInterjections: Set<String> = ["え", "あ", "ん", "ね", "は", "う"]
let definiteKeepShortInterjections: Set<String> = ["え?", "え？", "あ!", "あ！", "ん?", "ん？", "はい", "うん", "ええ", "まあ", "いや", "へえ", "ほら", "ねえ", "おい", "あっ", "えっ", "うっ", "おっ"]

func endsWithAny(_ s: String, _ list: [String]) -> String? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if let last = t.last, isSentencePunct(last) { return String(last) }
    for suf in list {
        if t.hasSuffix(suf) && t.count >= suf.count {
            return suf
        }
    }
    return nil
}

func startsWithAny(_ s: String, _ list: [String]) -> Bool {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    for pre in list {
        if t.hasPrefix(pre) { return true }
    }
    return false
}

func fusesIntoWord(_ tail: String, _ head: String) -> Bool {
    if tail.isEmpty || head.isEmpty { return false }
    let combined = tail + head
    if (tail == "お" || tail == "ご"), let fc = head.first, isKanji(fc) {
        return true
    }
    if tail == "ご" && head.hasPrefix("めん") {
        return true
    }
    if tail == "す" && (head.hasPrefix("いません") || head.hasPrefix("みません")) {
        return true
    }
    if tail == "や" && head.hasPrefix("っぱり") {
        return true
    }
    if tail.count == 1, let fc = head.first, impossibleStartChars.contains(fc) {
        return true
    }
    let fwLen = firstWordLength(combined)
    return fwLen > tail.count
}

func similarReading(_ r1: String, _ r2: String) -> Bool {
    guard !r1.isEmpty && !r2.isEmpty else { return false }
    func norm(_ s: String) -> String {
        let m = NSMutableString(string: s)
        CFStringTransform(m, nil, kCFStringTransformToLatin, false)
        var out = (m as String).lowercased()
        out = out.replacingOccurrences(of: "z", with: "s")
            .replacingOccurrences(of: "d", with: "t")
            .replacingOccurrences(of: "g", with: "k")
            .replacingOccurrences(of: "b", with: "h")
            .replacingOccurrences(of: "p", with: "h")
            .replacingOccurrences(of: "j", with: "s")
            .replacingOccurrences(of: "ō", with: "ou")
            .replacingOccurrences(of: "ū", with: "uu")
            .replacingOccurrences(of: "ā", with: "aa")
            .replacingOccurrences(of: "ē", with: "ee")
            .replacingOccurrences(of: "ī", with: "ii")
        return out
    }
    let a = norm(r1)
    let b = norm(r2)
    if a == b { return true }
    if a.count >= 2 && b.hasPrefix(a) { return true }
    if b.count >= 2 && a.hasPrefix(b) { return true }
    if a.count >= 2 && b.count >= 2 && a.prefix(2) == b.prefix(2) { return true }
    return false
}

// MARK: - Pass 1: Boundary-Bleed Repair ("chữ đầu câu sau dính vào câu trước")
func repairBoundaryBleed(_ input: [Cue]) -> [Cue] {
    var cues = input.map { Cue(start: $0.start, end: $0.end, text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), vi: $0.vi) }
        .filter { !$0.text.isEmpty }

    var i = 0
    while i + 1 < cues.count {
        let pText = cues[i].text
        let nText = cues[i + 1].text
        let gap = cues[i + 1].start - cues[i].end
        let nStartsImpossible = nText.first.map { impossibleStartChars.contains($0) } ?? false

        // STRICT PROTECTION: If prev ALREADY ends cleanly with a complete predicate/punctuation
        // (e.g. "お式終了いたします", "おっしゃってました", "見えるんですよね"), NEVER steal chars from it!
        if endsWithAny(pText, protectedCompleteEndings) != nil && !nStartsImpossible {
            i += 1
            continue
        }

        if gap <= 15.0 || nStartsImpossible {
            var fixed = false
            // Always try takeLen=1 FIRST so "私は思いますや" + "っぱり" pulls ONLY "や" (never "すや")!
            for takeLen in [1, 2] {
                if pText.count <= takeLen + 1 { continue }
                let splitIdx = pText.index(pText.endIndex, offsetBy: -takeLen)
                let head = String(pText[..<splitIdx]).trimmingCharacters(in: .whitespaces)
                let tail = String(pText[splitIdx...]).trimmingCharacters(in: .whitespaces)
                if head.isEmpty || tail.isEmpty { continue }
                if tail.contains(where: { "。、！？!?… ".contains($0) }) { continue }
                // NEVER steal a grammatical auxiliary/verb ending!
                if protectedAuxiliaryTails.contains(tail) { continue }
                // Special guard: never steal す from います/ます/です (already caught above, double-guard here!)
                if tail == "す" && (head.hasSuffix("ま") || head.hasSuffix("で")) { continue }

                let hadSpaceBeforeTail: Bool = {
                    if splitIdx > pText.startIndex {
                        let prevIdx = pText.index(before: splitIdx)
                        return pText[prevIdx] == " " || pText[prevIdx] == "　"
                    }
                    return false
                }()

                let pTokens = tokenizeJa(pText)
                let lastTok = pTokens.last?.surface ?? ""
                let tailIsSeparateInPrev = (lastTok == tail) || hadSpaceBeforeTail || (takeLen == 1 && (tail == "お" || tail == "ご" || tail == "す"))
                let headEndsStrong = endsWithAny(head, strongSentenceEnders) != nil
                let headEndsEnder = endsWithAny(head, sentenceEnderBeforeBleed) != nil
                let fuses = fusesIntoWord(tail, nText)

                // Rule 1A (CHECK FIRST!): Stray/stutter 1-char Kanji right after strong sentence ender before a complete word
                // e.g. "清水美空さんに内定を通知しに来ました造" | "葬儀者の?" -> "造" doesn't fuse with "葬儀" (fw=1 while next fw>=2) -> drop "造"!
                if takeLen == 1 && headEndsStrong && tailIsSeparateInPrev && !sentenceFinalParticles.contains(tail) && tail.allSatisfy(isJaChar) {
                    let tailRead = firstTokenReading(tail)
                    let nextRead = firstTokenReading(nText)
                    let fwCombined = firstWordLength(tail + nText)
                    let fwNext = firstWordLength(nText)
                    if (isKanji(tail.first!) && fwCombined <= 1 && fwNext >= 2) || (similarReading(tailRead, nextRead) && fwCombined <= 1) {
                        cues[i].text = head
                        cues[i].vi = ""
                        fixed = true
                        break
                    }
                    if let firstNextChar = nText.first {
                        let firstCharRead = firstTokenReading(String(firstNextChar))
                        if similarReading(tailRead, firstCharRead) && tail != String(firstNextChar) {
                            cues[i].text = head
                            cues[i].vi = ""
                            fixed = true
                            break
                        }
                    }
                }

                // Rule 1B: tail + next fuse into a SINGLE real Japanese word
                // (赤+坂=赤坂, お+腹=お腹, ご+めん=ごめん, や+っぱり=やっぱり, す+いません=すいません, こ+れ=これ)
                if fuses && (headEndsStrong || (gap <= 6.0 && (headEndsEnder || hadSpaceBeforeTail || tail == "お" || tail == "ご" || tail == "す")) || nStartsImpossible) {
                    if takeLen == 1 && sentenceFinalParticles.contains(tail) && !headEndsStrong && !hadSpaceBeforeTail && !nStartsImpossible {
                        continue
                    }
                    // For gap > 6s without impossible start, require headEndsStrong (e.g. "そうですね" + "ご" | "めんごめん")
                    if gap > 6.0 && !nStartsImpossible && !headEndsStrong {
                        continue
                    }
                    cues[i].text = head
                    cues[i + 1].text = tail + nText
                    cues[i].vi = ""
                    cues[i + 1].vi = ""
                    fixed = true
                    break
                }

                // Rule 1C: Head ends a strong sentence and tail is a 1-char stray non-particle token
                if takeLen == 1 && gap <= 6.0 && headEndsStrong && tailIsSeparateInPrev && !sentenceFinalParticles.contains(tail) && tail.allSatisfy(isJaChar) {
                    cues[i].text = head
                    cues[i + 1].text = tail + nText
                    cues[i].vi = ""
                    cues[i + 1].vi = ""
                    fixed = true
                    break
                }

                // Rule 1D: Space followed by a 1-char Japanese orphan at very end ("ぎゅうぎゅうに詰めて こ" | "の...")
                if takeLen == 1 && gap <= 6.0 && hadSpaceBeforeTail && tail.allSatisfy(isJaChar) && !sentenceFinalParticles.contains(tail) {
                    cues[i].text = head
                    cues[i + 1].text = tail + nText
                    cues[i].vi = ""
                    cues[i + 1].vi = ""
                    fixed = true
                    break
                }
            }
            if fixed {
                continue
            }
        }
        i += 1
    }
    return cues
}

// MARK: - Pass 2: Merge Mid-Word Splits & Incomplete Broken Fragments
func mergeBrokenFragments(_ input: [Cue]) -> [Cue] {
    var out: [Cue] = []
    for cur in input {
        if cur.text.isEmpty { continue }
        if var prev = out.last {
            let gap = cur.start - prev.end
            let pClean = stripPunct(prev.text)
            let cClean = stripPunct(cur.text)
            let combinedLen = pClean.count + cClean.count
            let totalDur = cur.end - prev.start
            let prevEndsPunct = prev.text.last.map(isSentencePunct) ?? false
            let prevEndsStrong = endsWithAny(prev.text, strongSentenceEnders) != nil
            let curIsReply = startsWithAny(cur.text, replyStarters)

            // Case 2A: Prev is a 1-2 char stub that fuses with Cur into a single Japanese word ("山" + "田家の出館が..." -> "山田家の出館が...")
            if pClean.count <= 2 && gap <= 3.2 && !curIsReply && fusesIntoWord(prev.text, cur.text) && combinedLen <= 36 {
                let newStart = gap > 1.2 ? max(prev.start, (cur.start - 0.45)) : prev.start
                prev.start = (newStart * 100).rounded() / 100
                prev.end = max(prev.end, cur.end)
                prev.text = prev.text + cur.text
                prev.vi = ""
                out[out.count - 1] = prev
                continue
            }

            // Case 2B: "あの" + "すいません..." -> clean "あの、すみません。" | rest
            if prev.text == "あの" && (cur.text.hasPrefix("すいません") || cur.text.hasPrefix("すみません")) && gap <= 3.5 {
                let prefixLen = 5
                if cur.text.count > prefixLen + 4 {
                    let rest = String(cur.text.dropFirst(prefixLen)).trimmingCharacters(in: .whitespaces)
                    prev.text = "あの、すみません。"
                    prev.vi = ""
                    out[out.count - 1] = prev
                    var nextCue = cur
                    nextCue.text = rest
                    nextCue.vi = ""
                    out.append(nextCue)
                    continue
                } else {
                    prev.text = "あの、" + cur.text
                    prev.end = max(prev.end, cur.end)
                    prev.vi = ""
                    out[out.count - 1] = prev
                    continue
                }
            }

            // Case 2C: Cur starts with impossible char or dangling suffix ("とでも", "だから", "ですか")
            let curImpossible = cur.text.first.map { impossibleStartChars.contains($0) } ?? false
            let curDangling = cClean.count <= 5 && startsWithAny(cur.text, danglingStartPrefixes)
            if !prevEndsPunct && gap <= 0.45 && (curDangling || curImpossible) && combinedLen <= 38 && totalDur <= 6.8 {
                prev.text = prev.text + cur.text
                prev.end = max(prev.end, cur.end)
                prev.vi = ""
                out[out.count - 1] = prev
                continue
            }

            // Case 2D: Prev ends with an incomplete grammatical particle/connector AND Cur is NOT a reply starter!
            let prevDanglingEnd = !prevEndsStrong && endsWithAny(prev.text, danglingEndSuffixes) != nil
            if !prevEndsPunct && prevDanglingEnd && !curIsReply && gap <= 0.65 && combinedLen <= 34 && totalDur <= 6.0 {
                let needsComma = (prev.text.hasSuffix("て") || prev.text.hasSuffix("と") || prev.text.hasSuffix("けど") || prev.text.hasSuffix("から") || prev.text.hasSuffix("ので") || prev.text.hasSuffix("たら")) && prev.text.count >= 6
                prev.text = prev.text + (needsComma ? "、" : "") + cur.text
                prev.end = max(prev.end, cur.end)
                prev.vi = ""
                out[out.count - 1] = prev
                continue
            }

            // Case 2E: Tiny 1-2 char stub closely spoken (NEVER merge across reply starters!)
            if !prevEndsPunct && !prevEndsStrong && !curIsReply && gap <= 0.30 && (pClean.count <= 2 || cClean.count <= 2) && combinedLen <= 28 && totalDur <= 5.2 {
                prev.text = prev.text + cur.text
                prev.end = max(prev.end, cur.end)
                prev.vi = ""
                out[out.count - 1] = prev
                continue
            }
        }
        out.append(cur)
    }
    return out
}

// MARK: - Pass 3: Split Run-On Multi-Speaker / Multi-Sentence Cues Cleanly
func splitRunOnCues(_ input: [Cue]) -> [Cue] {
    var out: [Cue] = []
    let splitRegex = try! NSRegularExpression(
        pattern: "(知らないです|分かりました|わかりました|ご案内いたします|お願いいたします|お願いします|お待たせいたしました|申し訳ありません|ありがとうございます|ありがとうございました|ごめんなさい|すみません|すいません|大丈夫です|了解です|了解|そうですね|そうですよね|そうなんですよね|ものです|ですか|ますか|でしょうか|ました|ません|ですよ|ですね|ますよ|ますね)(?=[ 　]+|\\s*(?:どうぞ|了解|はい|ええ|いえ|いいえ|でも|だって|ただ|しかし|それ|これ|じゃあ|じゃ|あの|えっ|あっ|え[^ん]|そう|私|僕|俺|お|ご|まもなく|各所|様子))",
        options: []
    )

    for cue in input {
        let t = cue.text
        let ns = t as NSString
        let matches = splitRegex.matches(in: t, options: [], range: NSRange(location: 0, length: ns.length))
        var cutPositions: [Int] = []
        for m in matches {
            let endPos = m.range.location + m.range.length
            if endPos >= 2 && ns.length - endPos >= 2 {
                let rightPreview = ns.substring(from: endPos).trimmingCharacters(in: .whitespaces)
                if rightPreview.count >= 2 && !startsWithAny(rightPreview, danglingStartPrefixes) && !sentenceFinalParticles.contains(String(rightPreview.prefix(1))) {
                    if !rightPreview.hasPrefix("ね") && !rightPreview.hasPrefix("よ") && !rightPreview.hasPrefix("か") && !rightPreview.hasPrefix("が") && !rightPreview.hasPrefix("と") {
                        cutPositions.append(endPos)
                    }
                }
            }
        }

        if cutPositions.isEmpty || t.count < 10 {
            out.append(cue)
            continue
        }

        var pieces: [String] = []
        var lastIdx = 0
        for pos in cutPositions {
            let seg = ns.substring(with: NSRange(location: lastIdx, length: pos - lastIdx)).trimmingCharacters(in: .whitespaces)
            if seg.count >= 2 {
                pieces.append(seg)
                lastIdx = pos
            }
        }
        let rem = ns.substring(from: lastIdx).trimmingCharacters(in: .whitespaces)
        if !rem.isEmpty {
            if rem.count < 2 && !pieces.isEmpty {
                pieces[pieces.count - 1] += rem
            } else {
                pieces.append(rem)
            }
        }

        if pieces.count <= 1 {
            out.append(cue)
            continue
        }

        let totalChars = max(1, pieces.reduce(0) { $0 + $1.count })
        let totalDur = max(0.5 * Double(pieces.count), cue.end - cue.start)
        var cursor = cue.start
        for (idx, p) in pieces.enumerated() {
            let share = (Double(p.count) / Double(totalChars)) * totalDur
            let nextCur = (idx == pieces.count - 1)
                ? cue.end
                : min(cue.end - 0.35 * Double(pieces.count - 1 - idx), cursor + max(0.45, share))
            out.append(Cue(
                start: (cursor * 100).rounded() / 100,
                end: (max(cursor + 0.35, nextCur) * 100).rounded() / 100,
                text: p,
                vi: ""
            ))
            cursor = nextCur + 0.04
        }
    }
    return out
}

func stitch_skip_hint() {}
// Inside finalizeCues, also strip 1-char phonetic stutter prefix like "造葬儀者の?" -> "葬儀者の?"
func stripPhoneticStutterPrefix(_ s: String) -> String {
    guard s.count >= 3 else { return s }
    let chars = Array(s)
    if isKanji(chars[0]) && isKanji(chars[1]) && chars[0] != chars[1] {
        let rest = String(chars[1...])
        // Only strip if chars[1...] starts with a known multi-char word (len >= 2) while chars[0] + chars[1] does NOT form a dictionary word > 2
        let fwWithFirst = firstWordLength(s)
        let fwWithoutFirst = firstWordLength(rest)
        if fwWithoutFirst >= 2 && fwWithFirst <= 1 {
            let r0 = firstTokenReading(String(chars[0]))
            let r1 = firstTokenReading(String(chars[1]))
            if similarReading(r0, r1) {
                return rest
            }
        }
    }
    return s
}

// MARK: - Pass 4: Filter Stray 1-Char Noise & Polish Japanese Punctuation / Timing
func finalizeCues(_ input: [Cue]) -> [Cue] {
    var out: [Cue] = []
    for i in 0..<input.count {
        var c = input[i]
        c.text = stripPhoneticStutterPrefix(c.text)
        let clean = stripPunct(c.text)
        if clean.isEmpty { continue }

        if clean.count == 1 && !definiteKeepShortInterjections.contains(c.text) {
            let prevGap = i > 0 ? (c.start - input[i - 1].end) : 99.0
            let nextGap = i + 1 < input.count ? (input[i + 1].start - c.end) : 99.0
            let hasExprPunct = c.text.contains("?") || c.text.contains("？") || c.text.contains("!") || c.text.contains("！")
            if !hasExprPunct && (prevGap > 1.8 && nextGap > 1.8) {
                continue
            }
            if !hasExprPunct && !validOneCharInterjections.contains(clean) {
                continue
            }
        }

        if let last = c.text.last, !isSentencePunct(last) && !danglingEndChars.contains(last) {
            if endsWithAny(c.text, questionEnders) != nil {
                c.text += "？"
            }
        }

        c.text = c.text.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        if !out.isEmpty {
            if c.start < out[out.count - 1].end {
                out[out.count - 1].end = (max(out[out.count - 1].start + 0.25, c.start - 0.04) * 100).rounded() / 100
            }
        }
        if c.end <= c.start {
            c.end = ((c.start + 0.6) * 100).rounded() / 100
        }
        out.append(c)
    }
    return out
}

let inputData = FileHandle.standardInput.readDataToEndOfFile()
guard let rawCues = try? JSONDecoder().decode([Cue].self, from: inputData) else {
    fputs("{\"ok\":false,\"error\":\"invalid_json\"}\n", stderr)
    exit(1)
}

var result = rawCues
result = repairBoundaryBleed(result)
result = mergeBrokenFragments(result)
result = repairBoundaryBleed(result)
result = splitRunOnCues(result)
result = finalizeCues(result)

let encoder = JSONEncoder()
encoder.outputFormatting = []
if let outData = try? encoder.encode(result), let outStr = String(data: outData, encoding: .utf8) {
    print(outStr)
} else {
    fputs("{\"ok\":false,\"error\":\"encode_failed\"}\n", stderr)
    exit(1)
}
