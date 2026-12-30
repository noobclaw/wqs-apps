import UIKit
import PDFKit

func utc(_ date: Date) -> String { ISO8601DateFormatter().string(from:date) }

extension Catalog {
    func visitDay(_ date: Date) -> String {
        let style = Date.FormatStyle(locale:locale,timeZone:TimeZone(secondsFromGMT:0)!)
        return date.formatted(style.month(.abbreviated).day())
    }

    func reportStamp(_ date: Date) -> String {
        visitDay(date) + " · " + String(utc(date).dropFirst(11).prefix(5)) + " UTC"
    }
}

private let navy = UIColor(red:0.08,green:0.12,blue:0.18,alpha:1)
private let blue = UIColor(red:0.14,green:0.29,blue:0.48,alpha:1)
private let green = UIColor(red:0.06,green:0.51,blue:0.35,alpha:1)
private let red = UIColor(red:0.82,green:0.20,blue:0.18,alpha:1)
private let amber = UIColor(red:0.95,green:0.66,blue:0,alpha:1)

private func label(_ value: String, _ size: CGFloat, _ color: UIColor = navy, bold: Bool = false, mono: Bool = false) -> NSAttributedString {
    let font = mono ? UIFont.monospacedSystemFont(ofSize:size,weight:bold ? .bold : .semibold) :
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
    var issues: [Issue] {
        let selected = trade.map { job.delta(trade:$0,since:since) } ?? job.items
        return selected.filter { $0.state != .verified } + selected.filter { $0.state == .verified }
    }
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
    private func parts(_ item: Issue, width: CGFloat, compact: Bool = false) -> [Block] {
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
        text(item.tag + "    " + (item.title.isEmpty ? t("draft") : t.field(item.title)),compact ? 14 : 16,blue,bold:true)
        text([t.field(item.room),t.field(item.trade),t(item.state.rawValue)].joined(separator:"  /  "),compact ? 10 : 12)
        let rounds = item.rounds + [item.pending].compactMap { $0 }
        let entries = rounds.flatMap(\.photos)
        for i in stride(from:0,to:entries.count,by:2) where !compact {
            blocks.append(.photos(Array(entries[i..<min(i+2,entries.count)])))
        }
        for (i,r) in rounds.enumerated() {
            let status = i >= item.rounds.count ? t("draft") : t(r.state.rawValue)
            text("V\(r.visit)   \(status)    \(t.reportStamp(r.time))",compact ? 9 : 10,blue,bold:true)
            text(t.field(r.note),compact ? 10 : 12)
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
                let colors = [green,red,UIColor(red:0.62,green:0.34,blue:0,alpha:1)]
                var summaryHeight: CGFloat = 0
                for (i,state) in StateCode.allCases.enumerated() {
                    let summary = label("\(stats.values[i])  "+t(state.rawValue),12,colors[i],bold:true)
                    summary.drawAt(36+CGFloat(i)*width/3,y,width/3)
                    summaryHeight = max(summaryHeight,summary.height(width/3))
                }
                y += summaryHeight+8
                rule(y)
                y += 12
                pageTop = y
                rule(bottom+6)
                label("RecheckLog   /   \(result.pages)",10,blue,mono:true).drawAt(36,bottom+12,width)
            }
            func drawPhotos(_ photos: [Photo], item: Issue, area: CGRect) {
                let rounds = item.rounds + [item.pending].compactMap { $0 }
                let cell = (area.width-10)/2
                for (i,photo) in photos.enumerated() {
                    autoreleasepool {
                        guard let image = Media.decode(disk.url(job.id,photo),limit:1200) else { missing = true; return }
                        let box = CGRect(x:area.minX+CGFloat(i)*(cell+10),y:area.minY,width:cell,height:area.height)
                        let frame = Media.fit(image,in:box)
                        result.frames[photo.id] = frame
                        UIImage(cgImage:image).draw(in:frame)
                        cg.saveGState()
                        cg.clip(to:frame)
                        for mark in photo.marks {
                            for (color,line) in [(UIColor.white,3.5),(red,2.0)] {
                                cg.addPath(Media.path(mark,in:frame))
                                cg.setStrokeColor(color.cgColor)
                                cg.setLineWidth(line)
                                cg.strokePath()
                            }
                        }
                        cg.restoreGState()
                        let visit = rounds.first { $0.photos.contains(photo) }?.visit ?? item.first.visit
                        let caption = "V\(visit)  "+t.reportStamp(photo.time)
                        let available = box.maxX-frame.minX
                        let pointSize: CGFloat = cell < 160 ? 8 : 9
                        let text = label(caption,pointSize,blue,mono:true)
                        text.drawAt(frame.minX,frame.maxY+3,available)
                    }
                }
            }
            next()
            if items.isEmpty { label(t("empty"),14).drawAt(36,y,width) }
            for item in items {
                result.numbers.append(item.number)
                // Short inspections fit beside one pair of photos. Measure before
                // choosing this layout so long notes always get the full width.
                let photos = item.photos
                let column = width * 0.46
                if (1...2).contains(photos.count), item.history.count <= 1 {
                    let lines = parts(item,width:column,compact:true)
                    let measured = lines.reduce(CGFloat(0)) { $0 + $1.height(column) }
                    if measured <= 132 {
                        if y+132 > bottom { next() }
                        var top = y
                        for line in lines {
                            if case .text(let value) = line { value.drawAt(36,top,column) }
                            top += line.height(column)
                        }
                        drawPhotos(photos,item:item,area:CGRect(x:36+column+10,y:y,width:width-column-10,height:102))
                        y += 135
                        rule(y)
                        y += 12
                        continue
                    }
                }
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
                        drawPhotos(photos,item:item,area:CGRect(x:36,y:y,width:width,height:122))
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
    var breakdown: [(name: String, counts: Counts)] {
        let groups = Dictionary(grouping:job.items,by:\.trade)
        let trades = job.trades.filter { groups[$0] != nil }
        let shown = trades.count > 10 ? 9 : trades.count
        var rows = trades.prefix(shown).map { (t.field($0),Counts(groups[$0] ?? [])) }
        if shown < trades.count {
            let rest = trades.dropFirst(shown).flatMap { groups[$0] ?? [] }
            rows.append((t("otherTrades"),Counts(rest)))
        }
        return rows
    }

    func png() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1350),format:format).pngData { context in
            let c = context.cgContext
            let muted = UIColor(red:0.74,green:0.80,blue:0.87,alpha:1)
            let mint = UIColor(red:0.27,green:0.84,blue:0.62,alpha:1)
            let rule = UIColor.white.withAlphaComponent(0.16)
            let colors = [UIColor(red:0.06,green:0.59,blue:0.41,alpha:1),
                          UIColor(red:0.92,green:0.29,blue:0.26,alpha:1),amber]
            func bar(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ color: UIColor, radius: CGFloat = 0) {
                guard w > 0 else { return }
                let rect = CGRect(x:x,y:y,width:w,height:h)
                c.setFillColor(color.cgColor)
                c.addPath(CGPath(roundedRect:rect,cornerWidth:min(w/2,radius),cornerHeight:min(h/2,radius),transform:nil))
                c.fillPath()
            }
            func ribbon(_ counts: Counts,x: CGFloat,y: CGFloat,width: CGFloat,height: CGFloat) {
                let gap: CGFloat = height > 30 ? 5 : 3
                let segments = counts.values.enumerated().filter { $0.element > 0 }
                guard !segments.isEmpty else { bar(x,y,width,height,rule,radius:5); return }
                let usable = width-gap*CGFloat(segments.count-1)
                var cursor = x
                for (i,value) in segments {
                    let length = usable*CGFloat(value)/CGFloat(counts.total)
                    bar(cursor,y,length,height,colors[i],radius:5)
                    cursor += length+gap
                }
            }
            func draw(_ value: String, in box: CGRect, size: CGFloat, color: UIColor = .white,
                      bold: Bool = false, mono: Bool = false, trailing: Bool = false) {
                var pointSize = size
                var text = label(value,size,color,bold:bold,mono:mono)
                while pointSize > 18 && (text.height(box.width) > box.height || (mono && text.size().width > box.width)) {
                    pointSize -= 2
                    text = label(value,pointSize,color,bold:bold,mono:mono)
                }
                let h = min(text.height(box.width),box.height)
                let x = trailing ? max(box.minX,box.maxX-ceil(text.size().width)) : box.minX
                c.saveGState()
                c.clip(to:box)
                text.drawAt(x,box.midY-h/2,box.width)
                c.restoreGState()
            }
            bar(0,0,1080,1350,navy)
            let stats = Counts(job.items)
            let rows = breakdown
            let shift: CGFloat = identity.isEmpty ? 0 : 96
            bar(68,68,10,88,amber,radius:4)
            draw(job.name,in:CGRect(x:106,y:46,width:906,height:132),size:60,bold:true)
            if !identity.isEmpty {
                draw(identity,in:CGRect(x:106,y:178,width:906,height:100),size:30,color:muted)
            }
            draw("\(stats.verified)/\(stats.total)",in:CGRect(x:60,y:197+shift,width:952,height:188),
                 size:158,bold:true,mono:true)
            draw(t("verified")+"   ·   "+t("visit")+" \(job.visit)",
                 in:CGRect(x:68,y:393+shift,width:944,height:60),size:44,color:mint,bold:true)
            ribbon(stats,x:68,y:499+shift,width:944,height:60)
            for (i,state) in StateCode.allCases.enumerated() {
                let x = 68 + CGFloat(i)*320
                bar(x,603+shift,20,20,colors[i],radius:10)
                draw("\(stats.values[i])  "+t(state.rawValue),in:CGRect(x:x+34,y:586+shift,width:277,height:54),
                     size:31,color:muted,bold:true)
            }

            let start = 704 + shift
            draw(t("matrix").uppercased(with:t.locale),in:CGRect(x:68,y:start,width:944,height:42),
                 size:30,color:muted,mono:true)
            bar(68,start+61,944,2,rule)
            let top = start+78
            let stride = min(108,(1210-top)/CGFloat(max(1,rows.count)))
            if rows.isEmpty {
                draw(t("empty"),in:CGRect(x:68,y:top,width:944,height:100),size:36,color:muted)
            }
            for (i,row) in rows.enumerated() {
                let mid = top + (CGFloat(i)+0.5)*stride
                let h = min(72,stride-3)
                draw(row.name,in:CGRect(x:68,y:mid-h/2,width:296,height:h),size:36)
                ribbon(row.counts,x:382,y:mid-11,width:445,height:22)
                draw("\(row.counts.verified)/\(row.counts.total)",in:CGRect(x:844,y:mid-h/2,width:168,height:h),
                     size:36,mono:true,trailing:true)
            }
            bar(68,1236,944,2,rule)
            draw("RecheckLog    /    "+t("closure"),in:CGRect(x:68,y:1256,width:944,height:58),size:30,color:muted,mono:true)
        }
    }
}
