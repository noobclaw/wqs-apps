import UIKit
import PDFKit

func utc(_ date: Date) -> String { ISO8601DateFormatter().string(from:date) }

private let navy = UIColor(red:0.08,green:0.12,blue:0.18,alpha:1)
private let blue = UIColor(red:0.14,green:0.29,blue:0.48,alpha:1)
private let green = UIColor(red:0.06,green:0.51,blue:0.35,alpha:1)
private let red = UIColor(red:0.82,green:0.20,blue:0.18,alpha:1)
private let amber = UIColor(red:0.95,green:0.66,blue:0,alpha:1)

private func label(_ value: String, _ size: CGFloat, _ color: UIColor = navy, bold: Bool = false, mono: Bool = false) -> NSAttributedString {
    let font = mono ? UIFont.monospacedSystemFont(ofSize:size,weight:.semibold) :
        UIFont.systemFont(ofSize:size,weight:bold ? .bold : .regular)
    return NSAttributedString(string:value,attributes:[.font:font,.foregroundColor:color])
}
private extension NSAttributedString {
    func height(_ width: CGFloat) -> CGFloat {
        ceil(boundingRect(with:CGSize(width:width,height:100000),
                          options:[.usesLineFragmentOrigin,.usesFontLeading],context:nil).height) + 2
    }
    func drawAt(_ x: CGFloat,_ y: CGFloat,_ width: CGFloat) {
        draw(with:CGRect(x:x,y:y,width:width,height:height(width)),
             options:[.usesLineFragmentOrigin,.usesFontLeading],context:nil)
    }
}

struct Report {
    let job: Job
    let disk: Storage
    let paper: Paper
    let t: Catalog
    var trade: String?
    var since = 1
    var issues: [Issue] { trade.map { job.delta(trade:$0,since:since) } ?? job.items }
    var destination: URL {
        let suffix = trade.map { "-\(job.trades.firstIndex(of:$0) ?? 0)-V\(since)" } ?? ""
        return disk.root.appendingPathComponent("RecheckLog-\(job.id)-\(paper.rawValue)\(suffix).pdf")
    }
    struct Layout {
        var pages = 0
        var numbers = [Int]()
        var frames = [UUID:CGRect]()
    }
    private enum Block {
        case text(NSAttributedString)
        case photos([Photo])
        func height(_ width: CGFloat) -> CGFloat {
            switch self {
            case .text(let text): return text.height(width)+5
            case .photos: return 148
            }
        }
    }
    private func parts(_ item: Issue, width: CGFloat) -> [Block] {
        var blocks = [Block]()
        func text(_ value: String, _ size: CGFloat, _ color: UIColor = navy, bold: Bool = false) {
            var remaining = value[...]
            while !remaining.isEmpty {
                var n = min(900,remaining.count)
                var part = label(String(remaining.prefix(n)),size,color,bold:bold)
                while n > 1 && part.height(width) > 480 {
                    n /= 2
                    part = label(String(remaining.prefix(n)),size,color,bold:bold)
                }
                blocks.append(.text(part))
                remaining = remaining.dropFirst(n)
            }
        }
        text(item.tag + "    " + (item.title.isEmpty ? t("draft") : t.field(item.title)),16,blue,bold:true)
        text([t.field(item.room),t.field(item.trade),t(item.state.rawValue)].joined(separator:"  /  "),12)
        let rounds = item.rounds + [item.pending].compactMap { $0 }
        let entries = rounds.flatMap(\.photos)
        for i in stride(from:0,to:entries.count,by:2) {
            blocks.append(.photos(Array(entries[i..<min(i+2,entries.count)])))
        }
        for (i,r) in rounds.enumerated() {
            let status = i >= item.rounds.count ? t("draft") : t(r.state.rawValue)
            text("V\(r.visit)   \(status)    \(utc(r.time))",10,blue,bold:true)
            text(t.field(r.note),12)
        }
        return blocks
    }
    @discardableResult
    func write(to url: URL, beforeSwap: (URL) throws -> Void = { _ in }) throws -> Layout {
        let temp = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".tmp")
        let fm = FileManager.default
        defer { try? fm.removeItem(at:temp) }
        let page = CGRect(origin:.zero,size:paper.size)
        let width = page.width-72, bottom = page.height-46
        var result = Layout(), missing = false
        let items = issues
        let stats = Counts(items)
        try UIGraphicsPDFRenderer(bounds:page).writePDF(to:temp) { context in
            let cg = context.cgContext
            var y: CGFloat = 0, pageTop: CGFloat = 0
            func rule(_ pos: CGFloat) {
                cg.setFillColor(blue.withAlphaComponent(0.25).cgColor)
                cg.fill(CGRect(x:36,y:pos,width:width,height:1))
            }
            func next() {
                context.beginPage()
                result.pages += 1
                cg.setFillColor(amber.cgColor)
                cg.fill(CGRect(x:24,y:27,width:4,height:38))
                label(job.name,19,bold:true).drawAt(36,25,width)
                y = 28 + label(job.name,19,bold:true).height(width)
                let title = trade.map { t.field($0) + "  /  " + t("since") + " \(since)" } ?? t("full")
                let subtitle = label(title+"   ·   V\(job.visit)",11,blue,bold:true)
                subtitle.drawAt(36,y,width)
                y += subtitle.height(width)+6
                let details = [job.client,job.address].filter { !$0.isEmpty }.joined(separator:"   ·   ")
                if !details.isEmpty {
                    let client = label(details,10)
                    client.drawAt(36,y,width)
                    y += client.height(width)+5
                }
                let summary = label(zip(StateCode.allCases,stats.values).map { t($0.0.rawValue)+" \($0.1)" }.joined(separator:"    "),11)
                summary.drawAt(36,y,width)
                y += summary.height(width)+8
                rule(y)
                y += 12
                pageTop = y
                rule(bottom+6)
                label("RecheckLog   /   \(result.pages)",10,blue,mono:true).drawAt(36,bottom+12,width)
            }
            next()
            if items.isEmpty { label(t("empty"),14).drawAt(36,y,width) }
            for item in items {
                result.numbers.append(item.number)
                let blocks = parts(item,width:width)
                let height = blocks.reduce(CGFloat(0)) { $0 + $1.height(width) }
                if y + height > bottom && y > pageTop { next() }
                for block in blocks {
                    let h = block.height(width)
                    if y+h > bottom {
                        next()
                        label(item.tag+"   ···",12,blue,mono:true).drawAt(36,y,width)
                        y += 22
                    }
                    switch block {
                    case .text(let text): text.drawAt(36,y,width)
                    case .photos(let photos):
                        for (i,p) in photos.enumerated() {
                            autoreleasepool {
                                guard let image = Media.decode(disk.url(job.id,p),limit:1200) else { missing = true; return }
                                let x = 36+CGFloat(i)*(width+10)/2
                                let box = CGRect(x:x,y:y,width:(width-10)/2,height:122)
                                let frame = Media.fit(image,in:box)
                                result.frames[p.id] = frame
                                UIImage(cgImage:image).draw(in:frame)
                                cg.saveGState()
                                cg.clip(to:frame)
                                for mark in p.marks {
                                    for (color,line) in [(UIColor.white,3.5),(red,2.0)] {
                                        cg.addPath(Media.path(mark,in:frame))
                                        cg.setStrokeColor(color.cgColor)
                                        cg.setLineWidth(line)
                                        cg.strokePath()
                                    }
                                }
                                cg.restoreGState()
                                let v = (item.rounds + [item.pending].compactMap { $0 }).first { $0.photos.contains(p) }?.visit ?? 1
                                label("V\(v)  \(utc(p.time))",9,blue,mono:true).drawAt(x,y+126,box.width)
                            }
                        }
                    }
                    y += h
                }
                rule(y+4)
                y += 17
            }
        }
        guard !missing else { throw FieldError.media }
        try beforeSwap(temp)
        let handle = try FileHandle(forWritingTo:temp)
        try handle.synchronize()
        try handle.close()
        guard let check = CGPDFDocument(temp as CFURL), check.numberOfPages == result.pages,
              result.frames.count == items.flatMap(\.photos).count else { throw FieldError.write }
        if fm.fileExists(atPath:url.path) {
            _ = try fm.replaceItemAt(url,withItemAt:temp)
        } else { try fm.moveItem(at:temp,to:url) }
        return result
    }
}

struct ProgressCard {
    let job: Job
    let t: Catalog
    var hideClient = true
    var identity: String { hideClient ? "" : [job.client,job.address].filter { !$0.isEmpty }.joined(separator:"  ·  ") }
    func png() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1350),format:format).pngData { context in
            let c = context.cgContext
            func bar(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ color: UIColor) {
                c.setFillColor(color.cgColor)
                c.fill(CGRect(x:x,y:y,width:w,height:h))
            }
            bar(0,0,1080,1350,navy)
            for x in stride(from:0,to:1080,by:54) { bar(CGFloat(x),0,1,1350,UIColor.white.withAlphaComponent(0.06)) }
            label("RecheckLog    /    V\(job.visit)",36,amber,mono:true).drawAt(70,84,930)
            let heading = label(job.name,64,.white,bold:true)
            heading.drawAt(70,165,930)
            let stats = Counts(job.items)
            let start = max(340,185+heading.height(930))
            label("\(stats.verified)/\(stats.total)",116,.white,mono:true).drawAt(70,start,940)
            label(t("verified"),40,.white,bold:true).drawAt(74,start+150,930)
            var x: CGFloat = 70
            for (n,color) in zip(stats.values,[green,red,amber]) {
                let w = 940*CGFloat(n)/CGFloat(max(stats.total,1))
                if w > 0 { bar(x,start+271,max(w-3,1),58,color) }
                x += w
            }
            for (i,s) in StateCode.allCases.enumerated() {
                let y = start+392+CGFloat(i)*92
                bar(70,y+9,25,25,[green,red,amber][i])
                label(t(s.rawValue),36,.white).drawAt(124,y,710)
                label(String(stats.values[i]),36,.white,mono:true).drawAt(876,y,160)
            }
            label(identity,32,.white).drawAt(70,1130,940)
        }
    }
}
