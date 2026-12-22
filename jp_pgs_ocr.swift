import Foundation
import Vision
import CoreGraphics
import ImageIO

// MARK: - libz dynamic loader for MKV zlib-compressed PGS blocks
private typealias ZlibUncompressFn = @convention(c) (
    UnsafeMutablePointer<UInt8>,
    UnsafeMutablePointer<UInt>,
    UnsafePointer<UInt8>,
    UInt
) -> Int32

private let zlibUncompress: ZlibUncompressFn? = {
    guard let handle = dlopen("/usr/lib/libz.1.dylib", RTLD_NOW),
          let sym = dlsym(handle, "uncompress") else { return nil }
    return unsafeBitCast(sym, to: ZlibUncompressFn.self)
}()

func decompressZlib(_ data: Data) -> Data? {
    guard let fn = zlibUncompress, !data.isEmpty else { return nil }
    var outCapacity = max(data.count * 6, 65536)
    for _ in 0..<5 {
        var outBuf = [UInt8](repeating: 0, count: outCapacity)
        var destLen = UInt(outCapacity)
        let res = data.withUnsafeBytes { rawPtr -> Int32 in
            guard let src = rawPtr.bindMemory(to: UInt8.self).baseAddress else { return -1 }
            return fn(&outBuf, &destLen, src, UInt(data.count))
        }
        if res == 0 {
            return Data(bytes: outBuf, count: Int(destLen))
        }
        if res == -5 { // Z_BUF_ERROR
            outCapacity *= 3
            continue
        }
        return nil
    }
    return nil
}

// MARK: - Fast Buffered File Reader for Large MKV Files
final class FastFileReader {
    let fd: Int32
    let fileSize: Int64
    private var buf: [UInt8]
    private var bufStart: Int64 = 0
    private var bufLen: Int = 0
    private let chunkSize = 4 * 1024 * 1024 // 4MB buffer
    var pos: Int64 = 0

    init?(path: String) {
        let f = open(path, O_RDONLY)
        if f < 0 { return nil }
        var st = stat()
        fstat(f, &st)
        self.fd = f
        self.fileSize = st.st_size
        self.buf = [UInt8](repeating: 0, count: chunkSize)
    }

    deinit {
        close(fd)
    }

    private func ensureAvailable(_ need: Int) -> Bool {
        if pos >= fileSize { return false }
        let off = pos - bufStart
        if off >= 0 && Int(off) + need <= bufLen {
            return true
        }
        lseek(fd, pos, SEEK_SET)
        let n = read(fd, &buf, chunkSize)
        if n <= 0 {
            bufStart = pos
            bufLen = 0
            return false
        }
        bufStart = pos
        bufLen = n
        return Int(pos - bufStart) + need <= bufLen || (pos + Int64(bufLen) >= fileSize && bufLen > 0)
    }

    @inline(__always)
    func readByte() -> UInt8? {
        if !ensureAvailable(1) { return nil }
        let idx = Int(pos - bufStart)
        if idx >= bufLen { return nil }
        pos += 1
        return buf[idx]
    }

    func readBytes(_ count: Int) -> Data? {
        if count <= 0 { return Data() }
        if pos + Int64(count) > fileSize { return nil }
        if count <= chunkSize / 2 && ensureAvailable(count) {
            let idx = Int(pos - bufStart)
            if idx + count <= bufLen {
                let d = Data(buf[idx..<(idx + count)])
                pos += Int64(count)
                return d
            }
        }
        var out = Data()
        out.reserveCapacity(count)
        var got = 0
        while got < count {
            if !ensureAvailable(1) { return nil }
            let idx = Int(pos - bufStart)
            let avail = min(count - got, bufLen - idx)
            if avail <= 0 { return nil }
            out.append(contentsOf: buf[idx..<(idx + avail)])
            pos += Int64(avail)
            got += avail
        }
        return out
    }

    func seek(_ target: Int64) {
        pos = min(max(0, target), fileSize)
    }

    func readElementID() -> UInt32? {
        guard let b0 = readByte() else { return nil }
        if b0 == 0 { return nil }
        var mask: UInt8 = 0x80
        var len = 1
        while (b0 & mask) == 0 && len < 4 {
            mask >>= 1
            len += 1
        }
        var val = UInt32(b0)
        for _ in 1..<len {
            guard let b = readByte() else { return nil }
            val = (val << 8) | UInt32(b)
        }
        return val
    }

    func readVInt() -> (UInt64, Bool)? {
        guard let b0 = readByte() else { return nil }
        if b0 == 0 { return nil }
        var mask: UInt8 = 0x80
        var len = 1
        while (b0 & mask) == 0 && len < 8 {
            mask >>= 1
            len += 1
        }
        var val = UInt64(b0 & ~mask)
        var allOnes = (val == UInt64(mask - 1))
        for _ in 1..<len {
            guard let b = readByte() else { return nil }
            val = (val << 8) | UInt64(b)
            if b != 0xFF { allOnes = false }
        }
        return (val, allOnes)
    }

    func readUInt(_ size: Int) -> UInt64 {
        guard let d = readBytes(size) else { return 0 }
        var v: UInt64 = 0
        for b in d { v = (v << 8) | UInt64(b) }
        return v
    }

    func readString(_ size: Int) -> String {
        guard let d = readBytes(size) else { return "" }
        let trimmed = d.prefix { $0 != 0 }
        return String(data: trimmed, encoding: .utf8) ?? ""
    }
}

// MARK: - MKV Track Metadata
struct MkvTrack {
    var number: UInt64 = 0
    var type: UInt64 = 0
    var codecId: String = ""
    var language: String = ""
    var name: String = ""
    var compAlgo: Int = -1 // 0 = zlib, 3 = header stripping
    var compSettings: Data = Data()
}

// MARK: - PGS Decoder Structures
struct PgsPaletteEntry {
    var r: UInt8
    var g: UInt8
    var b: UInt8
    var a: UInt8
}

struct PgsObject {
    var width: Int = 0
    var height: Int = 0
    var rleData: Data = Data()
}

struct PgsCompObj {
    var objectId: UInt16
    var x: Int
    var y: Int
}

struct PgsFrame {
    var startSec: Double
    var endSec: Double
    var width: Int
    var height: Int
    var rgba: [UInt8]
}

func ycbcrToRgba(y: UInt8, cr: UInt8, cb: UInt8, a: UInt8) -> PgsPaletteEntry {
    let yf = Double(y)
    let crf = Double(cr) - 128.0
    let cbf = Double(cb) - 128.0
    // BT.709 conversion for HD BluRay PGS
    let r = max(0, min(255, Int(round(yf + 1.5748 * crf))))
    let g = max(0, min(255, Int(round(yf - 0.1873 * cbf - 0.4681 * crf))))
    let b = max(0, min(255, Int(round(yf + 1.8556 * cbf))))
    return PgsPaletteEntry(r: UInt8(r), g: UInt8(g), b: UInt8(b), a: a)
}

func decodePgsRle(rle: Data, width: Int, height: Int, palette: [PgsPaletteEntry]) -> [UInt8]? {
    if width <= 0 || height <= 0 || width > 4096 || height > 2160 { return nil }
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let bytes = [UInt8](rle)
    var i = 0
    var x = 0
    var y = 0
    let total = bytes.count

    while i < total && y < height {
        let b0 = bytes[i]
        i += 1
        var colorIdx = 0
        var runLen = 0

        if b0 != 0 {
            colorIdx = Int(b0)
            runLen = 1
        } else {
            if i >= total { break }
            let b1 = bytes[i]
            i += 1
            if b1 == 0 {
                // End of line
                x = 0
                y += 1
                continue
            }
            let flags = b1 & 0xC0
            if flags == 0x00 {
                colorIdx = 0
                runLen = Int(b1 & 0x3F)
            } else if flags == 0x40 {
                if i >= total { break }
                let b2 = bytes[i]
                i += 1
                colorIdx = 0
                runLen = (Int(b1 & 0x3F) << 8) | Int(b2)
            } else if flags == 0x80 {
                if i >= total { break }
                colorIdx = Int(bytes[i])
                i += 1
                runLen = Int(b1 & 0x3F)
            } else {
                if i + 1 >= total { break }
                let b2 = bytes[i]
                colorIdx = Int(bytes[i + 1])
                i += 2
                runLen = (Int(b1 & 0x3F) << 8) | Int(b2)
            }
        }

        let entry = colorIdx < palette.count ? palette[colorIdx] : PgsPaletteEntry(r: 0, g: 0, b: 0, a: 0)
        if entry.a > 0 {
            let maxX = min(width, x + runLen)
            if x < maxX {
                let rowOff = y * width
                for px in x..<maxX {
                    let off = (rowOff + px) * 4
                    pixels[off] = entry.r
                    pixels[off + 1] = entry.g
                    pixels[off + 2] = entry.b
                    pixels[off + 3] = entry.a
                }
            }
        }
        x += runLen
    }
    return pixels
}

func makeOcrCgImage(rgba: [UInt8], width: Int, height: Int) -> CGImage? {
    // Find tight non-transparent bounding box for crisp Vision OCR
    var minX = width, minY = height, maxX = -1, maxY = -1
    for y in 0..<height {
        let row = y * width
        for x in 0..<width {
            let a = rgba[(row + x) * 4 + 3]
            if a > 40 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    if maxX < minX || maxY < minY { return nil }
    let cropW = maxX - minX + 1
    let cropH = maxY - minY + 1
    if cropW < 6 || cropH < 6 { return nil }

    let pad = 28
    let outW = cropW + pad * 2
    let outH = cropH + pad * 2
    // Composite onto solid black background (white/light glyphs pop with max contrast for Vision OCR)
    var outBuf = [UInt8](repeating: 0, count: outW * outH * 4)
    for i in stride(from: 3, to: outBuf.count, by: 4) {
        outBuf[i] = 255
    }

    for cy in 0..<cropH {
        let srcRow = (minY + cy) * width + minX
        let dstRow = (pad + cy) * outW + pad
        for cx in 0..<cropW {
            let sOff = (srcRow + cx) * 4
            let a = Int(rgba[sOff + 3])
            if a > 12 {
                let dOff = (dstRow + cx) * 4
                // Premultiply over black
                outBuf[dOff] = UInt8((Int(rgba[sOff]) * a) / 255)
                outBuf[dOff + 1] = UInt8((Int(rgba[sOff + 1]) * a) / 255)
                outBuf[dOff + 2] = UInt8((Int(rgba[sOff + 2]) * a) / 255)
                outBuf[dOff + 3] = 255
            }
        }
    }

    let cfData = Data(outBuf) as CFData
    guard let provider = CGDataProvider(data: cfData) else { return nil }
    return CGImage(
        width: outW,
        height: outH,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: outW * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: true,
        intent: .defaultIntent
    )
}

func recognizeJapanese(cgImg: CGImage) -> String {
    let req = VNRecognizeTextRequest()
    req.recognitionLanguages = ["ja-JP"]
    req.recognitionLevel = .accurate
    req.usesLanguageCorrection = true
    let handler = VNImageRequestHandler(cgImage: cgImg, options: [:])
    do {
        try handler.perform([req])
    } catch {
        return ""
    }
    guard let results = req.results, !results.isEmpty else { return "" }
    // Sort top-to-bottom (Vision origin is bottom-left, so higher boundingBox.midY comes first)
    let sorted = results.sorted { a, b in
        if abs(a.boundingBox.midY - b.boundingBox.midY) > 0.08 {
            return a.boundingBox.midY > b.boundingBox.midY
        }
        return a.boundingBox.minX < b.boundingBox.minX
    }
    let lines = sorted.compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    return lines.joined(separator: "\n")
}

// MARK: - Extract PGS Frames from MKV
func parseTracksElement(reader: FastFileReader, endPos: Int64) -> [MkvTrack] {
    var tracks: [MkvTrack] = []
    while reader.pos < endPos {
        guard let eid = reader.readElementID(), let (sz, unk) = reader.readVInt() else { break }
        let elemEnd = unk ? endPos : min(endPos, reader.pos + Int64(sz))
        if eid == 0xAE { // TrackEntry
            var tr = MkvTrack()
            while reader.pos < elemEnd {
                guard let cid = reader.readElementID(), let (csz, cunk) = reader.readVInt() else { break }
                let cEnd = cunk ? elemEnd : min(elemEnd, reader.pos + Int64(csz))
                switch cid {
                case 0xD7: tr.number = reader.readUInt(Int(csz))
                case 0x83: tr.type = reader.readUInt(Int(csz))
                case 0x86: tr.codecId = reader.readString(Int(csz))
                case 0x22B59C, 0x22B59D:
                    let lang = reader.readString(Int(csz))
                    if tr.language.isEmpty || cid == 0x22B59D { tr.language = lang }
                case 0x536E: tr.name = reader.readString(Int(csz))
                case 0x6D80: // ContentEncodings
                    while reader.pos < cEnd {
                        guard let e1 = reader.readElementID(), let (s1, u1) = reader.readVInt() else { break }
                        let e1End = u1 ? cEnd : min(cEnd, reader.pos + Int64(s1))
                        if e1 == 0x6240 { // ContentEncoding
                            while reader.pos < e1End {
                                guard let e2 = reader.readElementID(), let (s2, u2) = reader.readVInt() else { break }
                                let e2End = u2 ? e1End : min(e1End, reader.pos + Int64(s2))
                                if e2 == 0x5034 { // ContentCompression
                                    tr.compAlgo = 0 // default zlib if omitted
                                    while reader.pos < e2End {
                                        guard let e3 = reader.readElementID(), let (s3, u3) = reader.readVInt() else { break }
                                        let e3End = u3 ? e2End : min(e2End, reader.pos + Int64(s3))
                                        if e3 == 0x4254 {
                                            tr.compAlgo = Int(reader.readUInt(Int(s3)))
                                        } else if e3 == 0x4255 {
                                            tr.compSettings = reader.readBytes(Int(s3)) ?? Data()
                                        }
                                        reader.seek(e3End)
                                    }
                                }
                                reader.seek(e2End)
                            }
                        }
                        reader.seek(e1End)
                    }
                default: break
                }
                reader.seek(cEnd)
            }
            tracks.append(tr)
        }
        reader.seek(elemEnd)
    }
    return tracks
}

func extractPgsFrames(mkvPath: String, requestedSubIndex: Int?) -> ([PgsFrame], String) {
    guard let reader = FastFileReader(path: mkvPath) else {
        return ([], "Không mở được file MKV")
    }

    var timestampScale: Double = 1_000_000.0
    var tracks: [MkvTrack] = []
    var targetTrack: MkvTrack? = nil
    var segmentEnd: Int64 = reader.fileSize

    // Pass 1: find Segment -> Info & Tracks, then scan Clusters
    while reader.pos < reader.fileSize {
        guard let eid = reader.readElementID(), let (sz, unk) = reader.readVInt() else { break }
        let elemEnd = unk ? reader.fileSize : min(reader.fileSize, reader.pos + Int64(sz))
        if eid == 0x18538067 { // Segment
            segmentEnd = elemEnd
            break
        }
        reader.seek(elemEnd)
    }

    // PGS running decoder state
    var palettes: [UInt8: [PgsPaletteEntry]] = [:]
    var objects: [UInt16: PgsObject] = [:]
    var currentCompObjs: [PgsCompObj] = []
    var currentPaletteId: UInt8 = 0
    var frames: [PgsFrame] = []
    var pendingFrameIdx: Int? = nil

    func feedPgsPayload(_ rawPayload: Data, timeSec: Double) {
        let bytes = [UInt8](rawPayload)
        var i = 0
        let n = bytes.count

        while i < n {
            // Optional 10-byte PG header if present
            if i + 10 <= n && bytes[i] == 0x50 && bytes[i + 1] == 0x47 {
                i += 10
            }
            if i + 3 > n { break }
            let segType = bytes[i]
            let segLen = (Int(bytes[i + 1]) << 8) | Int(bytes[i + 2])
            i += 3
            if i + segLen > n { break }
            let segStart = i
            i += segLen

            switch segType {
            case 0x14: // PDS
                if segLen >= 2 {
                    let palId = bytes[segStart]
                    var pal = palettes[palId] ?? [PgsPaletteEntry](repeating: PgsPaletteEntry(r: 0, g: 0, b: 0, a: 0), count: 256)
                    var p = segStart + 2
                    while p + 5 <= segStart + segLen {
                        let idx = Int(bytes[p])
                        pal[idx] = ycbcrToRgba(y: bytes[p + 1], cr: bytes[p + 2], cb: bytes[p + 3], a: bytes[p + 4])
                        p += 5
                    }
                    palettes[palId] = pal
                }

            case 0x15: // ODS
                if segLen >= 4 {
                    let objId = (UInt16(bytes[segStart]) << 8) | UInt16(bytes[segStart + 1])
                    let seqFlag = bytes[segStart + 3]
                    let isFirst = (seqFlag & 0x80) != 0
                    if isFirst {
                        if segLen >= 11 {
                            let w = (Int(bytes[segStart + 7]) << 8) | Int(bytes[segStart + 8])
                            let h = (Int(bytes[segStart + 9]) << 8) | Int(bytes[segStart + 10])
                            let rle = Data(bytes[(segStart + 11)..<(segStart + segLen)])
                            objects[objId] = PgsObject(width: w, height: h, rleData: rle)
                        }
                    } else {
                        if var obj = objects[objId] {
                            obj.rleData.append(contentsOf: bytes[(segStart + 4)..<(segStart + segLen)])
                            objects[objId] = obj
                        }
                    }
                }

            case 0x16: // PCS
                if segLen >= 11 {
                    let compState = bytes[segStart + 7]
                    currentPaletteId = bytes[segStart + 9]
                    let numObjs = Int(bytes[segStart + 10])
                    if compState == 0x80 || compState == 0x40 {
                        // Epoch start or acquisition point: clear old objects if new epoch
                        if compState == 0x80 { objects.removeAll(keepingCapacity: true) }
                    }
                    currentCompObjs.removeAll(keepingCapacity: true)
                    var p = segStart + 11
                    for _ in 0..<numObjs {
                        if p + 8 > segStart + segLen { break }
                        let objId = (UInt16(bytes[p]) << 8) | UInt16(bytes[p + 1])
                        let cropped = bytes[p + 3]
                        let ox = (Int(bytes[p + 4]) << 8) | Int(bytes[p + 5])
                        let oy = (Int(bytes[p + 6]) << 8) | Int(bytes[p + 7])
                        p += 8
                        if cropped == 0x40 { p += 8 }
                        currentCompObjs.append(PgsCompObj(objectId: objId, x: ox, y: oy))
                    }
                }

            case 0x80: // END of Display Set
                if let pIdx = pendingFrameIdx {
                    if timeSec > frames[pIdx].startSec {
                        frames[pIdx].endSec = min(timeSec, frames[pIdx].startSec + 12.0)
                    }
                    pendingFrameIdx = nil
                }
                if !currentCompObjs.isEmpty {
                    let pal = palettes[currentPaletteId] ?? []
                    if !pal.isEmpty {
                        // Composite all objects in this display set onto one bounding canvas
                        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
                        var validObjs: [(PgsCompObj, PgsObject, [UInt8])] = []
                        for co in currentCompObjs {
                            if let obj = objects[co.objectId],
                               let rgba = decodePgsRle(rle: obj.rleData, width: obj.width, height: obj.height, palette: pal) {
                                minX = min(minX, co.x)
                                minY = min(minY, co.y)
                                maxX = max(maxX, co.x + obj.width)
                                maxY = max(maxY, co.y + obj.height)
                                validObjs.append((co, obj, rgba))
                            }
                        }
                        if !validObjs.isEmpty {
                            let cw = maxX - minX
                            let ch = maxY - minY
                            if cw > 0 && ch > 0 && cw <= 4096 && ch <= 2160 {
                                var canvas = [UInt8](repeating: 0, count: cw * ch * 4)
                                for (co, obj, rgba) in validObjs {
                                    let ox = co.x - minX
                                    let oy = co.y - minY
                                    for py in 0..<obj.height {
                                        let srcRow = py * obj.width
                                        let dstRow = (oy + py) * cw + ox
                                        for px in 0..<obj.width {
                                            let sOff = (srcRow + px) * 4
                                            if rgba[sOff + 3] > 0 {
                                                let dOff = (dstRow + px) * 4
                                                canvas[dOff] = rgba[sOff]
                                                canvas[dOff + 1] = rgba[sOff + 1]
                                                canvas[dOff + 2] = rgba[sOff + 2]
                                                canvas[dOff + 3] = rgba[sOff + 3]
                                            }
                                        }
                                    }
                                }
                                frames.append(PgsFrame(startSec: timeSec, endSec: timeSec + 4.0, width: cw, height: ch, rgba: canvas))
                                pendingFrameIdx = frames.count - 1
                            }
                        }
                    }
                }

            default:
                break
            }
        }
    }

    func handleBlock(_ blockData: Data, clusterTime: Int64, track: MkvTrack) {
        let bytes = [UInt8](blockData)
        if bytes.count < 4 { return }
        // Parse VINT track number
        let b0 = bytes[0]
        var mask: UInt8 = 0x80
        var vLen = 1
        while (b0 & mask) == 0 && vLen < 8 {
            mask >>= 1
            vLen += 1
        }
        if vLen + 3 > bytes.count { return }
        var tNum = UInt64(b0 & ~mask)
        for k in 1..<vLen { tNum = (tNum << 8) | UInt64(bytes[k]) }
        if tNum != track.number { return }

        let relTime = Int16(bitPattern: (UInt16(bytes[vLen]) << 8) | UInt16(bytes[vLen + 1]))
        let flags = bytes[vLen + 2]
        let lacing = (flags >> 1) & 0x03
        var payloadStart = vLen + 3
        if lacing != 0 {
            // Uncommon for PGS, skip lace count byte if present
            if payloadStart < bytes.count { payloadStart += 1 }
        }
        if payloadStart >= bytes.count { return }

        var payload = Data(bytes[payloadStart..<bytes.count])
        if track.compAlgo == 0 {
            if let decomp = decompressZlib(payload) {
                payload = decomp
            }
        } else if track.compAlgo == 3 && !track.compSettings.isEmpty {
            var full = Data(track.compSettings)
            full.append(payload)
            payload = full
        }

        let absMs = Double(clusterTime + Int64(relTime)) * (timestampScale / 1_000_000_000.0)
        if absMs >= 0 {
            feedPgsPayload(payload, timeSec: absMs)
        }
    }

    func pickTargetTrack() {
        let pgsTracks = tracks.filter { $0.codecId == "S_HDMV/PGS" }
        if let reqIdx = requestedSubIndex, reqIdx >= 1 {
            // Map mpv 1-based subtitle track index to MKV subtitle tracks
            let subTracks = tracks.filter { $0.type == 0x11 }
            if reqIdx <= subTracks.count && subTracks[reqIdx - 1].codecId == "S_HDMV/PGS" {
                targetTrack = subTracks[reqIdx - 1]
                return
            }
        }
        // Prefer Japanese PGS track
        if let jp = pgsTracks.first(where: {
            let l = $0.language.lowercased()
            let n = $0.name.lowercased()
            return l.hasPrefix("jpn") || l == "ja" || n.contains("japan") || n.contains("jp")
        }) {
            targetTrack = jp
        } else {
            targetTrack = pgsTracks.first
        }
    }

    while reader.pos < segmentEnd {
        guard let eid = reader.readElementID(), let (sz, unk) = reader.readVInt() else { break }
        let elemEnd = unk ? segmentEnd : min(segmentEnd, reader.pos + Int64(sz))

        if eid == 0x1549A966 { // Info
            while reader.pos < elemEnd {
                guard let cid = reader.readElementID(), let (csz, cunk) = reader.readVInt() else { break }
                let cEnd = cunk ? elemEnd : min(elemEnd, reader.pos + Int64(csz))
                if cid == 0x2AD7B1 {
                    timestampScale = Double(reader.readUInt(Int(csz)))
                }
                reader.seek(cEnd)
            }
        } else if eid == 0x1654AE6B { // Tracks
            tracks = parseTracksElement(reader: reader, endPos: elemEnd)
            pickTargetTrack()
            if targetTrack == nil {
                return ([], "Không tìm thấy track phụ đề PGS trong file MKV")
            }
        } else if eid == 0x1F43B675 { // Cluster
            guard let tr = targetTrack else {
                reader.seek(elemEnd)
                continue
            }
            var clusterTime: Int64 = 0
            while reader.pos < elemEnd {
                let subElemStart = reader.pos
                guard let cid = reader.readElementID(), let (csz, cunk) = reader.readVInt() else { break }
                if unk && (cid == 0x1F43B675 || cid == 0x1C53BB6B || cid == 0x1254C367) {
                    reader.seek(subElemStart)
                    break
                }
                let cEnd = cunk ? elemEnd : min(elemEnd, reader.pos + Int64(csz))
                if cid == 0xE7 { // Timestamp
                    clusterTime = Int64(reader.readUInt(Int(csz)))
                } else if cid == 0xA3 { // SimpleBlock
                    // Fast peek track number without copying video/audio MBs!
                    let bStart = reader.pos
                    if let first = reader.readByte() {
                        var mask: UInt8 = 0x80
                        var vLen = 1
                        while (first & mask) == 0 && vLen < 8 { mask >>= 1; vLen += 1 }
                        var tNum = UInt64(first & ~mask)
                        for _ in 1..<vLen {
                            if let bx = reader.readByte() { tNum = (tNum << 8) | UInt64(bx) }
                        }
                        if tNum == tr.number {
                            reader.seek(bStart)
                            if let bd = reader.readBytes(Int(csz)) {
                                handleBlock(bd, clusterTime: clusterTime, track: tr)
                            }
                        }
                    }
                } else if cid == 0xA0 { // BlockGroup
                    while reader.pos < cEnd {
                        guard let gid = reader.readElementID(), let (gsz, gunk) = reader.readVInt() else { break }
                        let gEnd = gunk ? cEnd : min(cEnd, reader.pos + Int64(gsz))
                        if gid == 0xA1 { // Block
                            let bStart = reader.pos
                            if let first = reader.readByte() {
                                var mask: UInt8 = 0x80
                                var vLen = 1
                                while (first & mask) == 0 && vLen < 8 { mask >>= 1; vLen += 1 }
                                var tNum = UInt64(first & ~mask)
                                for _ in 1..<vLen {
                                    if let bx = reader.readByte() { tNum = (tNum << 8) | UInt64(bx) }
                                }
                                if tNum == tr.number {
                                    reader.seek(bStart)
                                    if let bd = reader.readBytes(Int(gsz)) {
                                        handleBlock(bd, clusterTime: clusterTime, track: tr)
                                    }
                                }
                            }
                        }
                        reader.seek(gEnd)
                    }
                }
                reader.seek(cEnd)
            }
        }
        reader.seek(elemEnd)
    }

    return (frames, "")
}

// MARK: - SRT Output Helpers
func formatSrtTime(_ sec: Double) -> String {
    let clamped = max(0.0, sec)
    let msTotal = Int((clamped * 1000.0).rounded())
    let h = msTotal / 3600000
    let m = (msTotal % 3600000) / 60000
    let s = (msTotal % 60000) / 1000
    let ms = msTotal % 1000
    return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
}

func writeSrt(entries: [(Double, Double, String)], toPath: String) {
    let sorted = entries.sorted { $0.0 < $1.0 }
    var lines: [String] = []
    var idx = 0
    for (st, en, txt) in sorted {
        let clean = txt.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { continue }
        idx += 1
        lines.append("\(idx)")
        lines.append("\(formatSrtTime(st)) --> \(formatSrtTime(max(st + 0.3, en)))")
        lines.append(clean)
        lines.append("")
    }
    let content = lines.joined(separator: "\n")
    let tmp = toPath + ".tmp"
    try? content.write(toFile: tmp, atomically: false, encoding: .utf8)
    try? FileManager.default.removeItem(atPath: toPath)
    try? FileManager.default.moveItem(atPath: tmp, toPath: toPath)
}

// MARK: - CLI Entrypoint
// Usage: jp_pgs_ocr <mkv_path> <out_srt_path> [sid_1based] [focus_sec]
let args = CommandLine.arguments
if args.count < 3 {
    fputs("Usage: jp_pgs_ocr <mkv_path> <out_srt_path> [sid_1based] [focus_sec]\n", stderr)
    exit(2)
}

let mkvPath = args[1]
let outSrtPath = args[2]
let reqSid = args.count >= 4 ? Int(args[3]) : nil
let focusSec = args.count >= 5 ? (Double(args[4]) ?? 0.0) : 0.0

let tStart = CFAbsoluteTimeGetCurrent()
let (frames, errMsg) = extractPgsFrames(mkvPath: mkvPath, requestedSubIndex: reqSid)
if !errMsg.isEmpty {
    print("{\"ok\":false,\"error\":\(String(describing: errMsg))}")
    exit(1)
}
if frames.isEmpty {
    print("{\"ok\":false,\"error\":\"Không trích xuất được khung ảnh phụ đề PGS nào\"}")
    exit(1)
}

// Order indices starting from focusSec forward so current scene is OCR'd FIRST!
var startIdx = 0
for i in 0..<frames.count {
    if frames[i].endSec >= focusSec {
        startIdx = i
        break
    }
}
var order: [Int] = []
order.reserveCapacity(frames.count)
for i in startIdx..<frames.count { order.append(i) }
for i in 0..<startIdx { order.append(i) }

let lock = NSLock()
var results: [(Double, Double, String)] = []
results.reserveCapacity(frames.count)
var completed = 0
let totalFrames = frames.count
let progressPath = outSrtPath + ".progress.json"

func writeProgress(done: Int, total: Int, finished: Bool) {
    let json = "{\"done\":\(done),\"total\":\(total),\"finished\":\(finished ? "true" : "false")}"
    try? json.write(toFile: progressPath, atomically: true, encoding: .utf8)
}

writeProgress(done: 0, total: totalFrames, finished: false)

let batchSize = 12
let sem = DispatchSemaphore(value: 4)
for batchStart in stride(from: 0, to: order.count, by: batchSize) {
    let batchEnd = min(order.count, batchStart + batchSize)
    let slice = Array(order[batchStart..<batchEnd])
    DispatchQueue.concurrentPerform(iterations: slice.count) { k in
        sem.wait()
        defer { sem.signal() }
        let fIdx = slice[k]
        let f = frames[fIdx]
        var text = ""
        if let cg = makeOcrCgImage(rgba: f.rgba, width: f.width, height: f.height) {
            text = recognizeJapanese(cgImg: cg)
        }
        lock.lock()
        if !text.isEmpty {
            results.append((f.startSec, f.endSec, text))
        }
        completed += 1
        lock.unlock()
    }
    // Flush partial .srt every 20 lines so IINA can load & show hoverable text immediately!
    writeSrt(entries: results, toPath: outSrtPath)
    writeProgress(done: completed, total: totalFrames, finished: false)
}

writeSrt(entries: results, toPath: outSrtPath)
writeProgress(done: totalFrames, total: totalFrames, finished: true)
let elapsed = CFAbsoluteTimeGetCurrent() - tStart
print(String(format: "{\"ok\":true,\"frames\":%d,\"lines\":%d,\"elapsed\":%.1f,\"srt\":\"%@\"}", totalFrames, results.count, elapsed, outSrtPath))
