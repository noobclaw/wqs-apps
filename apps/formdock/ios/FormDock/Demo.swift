import UIKit

enum Demo {
    static let name = "Lease_Agreement_2026.pdf"
    static let size = CGSize(width: 600, height: 804)
    static let prompts = [
        ["Tenant", "Start date", "Premises", "I received a copy of the building rules.", "Tenant initials"],
        [
            "Monthly rent", "Due date", "Payment reference", "I understand the late payment terms.",
            "Tenant initials",
        ],
        [
            "Emergency contact", "Phone", "Maintenance contact", "I have inspected the premises.",
            "Tenant initials",
        ],
        [
            "Full legal name", "Date signed", "Property address",
            "I have reviewed all four pages of this agreement.", "Tenant signature",
        ],
    ]
    static let areas = [
        CGRect(x: 40, y: 294, width: 314, height: 50), CGRect(x: 376, y: 294, width: 184, height: 50),
        CGRect(x: 40, y: 394, width: 520, height: 50), CGRect(x: 40, y: 472, width: 28, height: 28),
        CGRect(x: 40, y: 572, width: 520, height: 122),
    ]
    static func pdf() -> Data {
        let headings = [
            "Parties and premises", "Rent and deposit", "Care and maintenance", "Tenant acknowledgment",
        ]
        let clauses = [
            "Cedar Street Properties lets the residence listed below to the tenant for twelve months from the start date. The home is for residential use only. Keys are due back on the final day of the term.",
            "Rent is payable in advance on the first of each month. The security deposit equals one month’s rent. The owner will return the balance with an itemized statement of deductions after move-out.",
            "Keep the home in good repair. Report leaks or unsafe conditions promptly. The owner will arrange necessary repairs and provide written notice before entry except in an emergency.",
            "By signing below, the tenant accepts the terms of this lease and confirms receipt of a copy of the agreement, including all disclosures and attachments.",
        ]
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { renderer in
            for i in 0..<4 {
                renderer.beginPage()
                func label(
                    _ text: String, _ x: CGFloat, _ y: CGFloat, _ pt: CGFloat,
                    _ face: String = "TimesNewRomanPS-BoldMT"
                ) {
                    (text as NSString).draw(
                        in: CGRect(x: x, y: y, width: 560 - x, height: 155),
                        withAttributes: [
                            .font: UIFont(name: face, size: pt) ?? UIFont.systemFont(ofSize: pt),
                            .foregroundColor: UIColor(white: 0.12, alpha: 1),
                        ])
                }
                let ctx = renderer.cgContext
                ctx.setStrokeColor(UIColor(white: 0.45, alpha: 1).cgColor)
                ctx.stroke(CGRect(x: 40, y: 74, width: 520, height: 0.5))
                label("R E S I D E N T I A L   L E A S E", 40, 38, 14, "Menlo-Bold")
                label("LA–2026–048", 446, 38, 16, "Menlo-Bold")
                label(headings[i], 40, 96, 36)
                label(clauses[i], 40, 156, 20, "TimesNewRomanPSMT")
                for (j, area) in areas.enumerated() {
                    label(prompts[i][j], j == 3 ? 82 : area.minX, j == 3 ? area.minY + 3 : area.minY - 31, 19)
                    ctx.stroke(area, width: 0.7)
                }
                ctx.stroke(CGRect(x: 40, y: 729, width: 520, height: 0.5))
                label("Cedar Street Properties   /   Sample lease", 40, 754, 16, "TimesNewRomanPSMT")
                label("Page \(i+1) of 4", 469, 754, 16, "Helvetica")
            }
        }
    }

    static func field(_ page: Int, slot: Int, value: String = "", signature: Autograph? = nil) -> Field {
        let r = areas[slot]
        return Field(
            page: page, kind: signature?.kind ?? (slot == 3 ? .check : .text), value: value, autograph: signature,
            xNorm: r.minX / size.width, yNorm: r.minY / size.height, wNorm: r.width / size.width,
            hNorm: r.height / size.height)
    }

    static func seed() -> [Field] {
        let initials = Autograph(
            kind: .initials, ink: .blue,
            strokes: [
                [(0.1, 0.9), (0.26, 0.1), (0.22, 0.94), (0.5, 0.05), (0.4, 0.8), (0.54, 0.6)],
                [(0.55, 0.95), (0.71, 0.08), (0.55, 0.3), (0.8, 0.05), (0.96, 0.27), (0.68, 0.58)],
            ].map { $0.map { Sample(x: $0.0, y: $0.1) } })
        let rows = [
            ["Maya Park", "12/26/2026", "48 Cedar St, Apt 4B, Portland, OR"],
            ["USD 1,850", "1st", "Cedar Street • 4B"],
            ["Sam Park", "503-555-0148", "Cedar Street Properties"],
        ]
        var fields = rows.enumerated().flatMap { page, row in
            row.enumerated().map { field(page, slot: $0.offset, value: $0.element) }
        }
        fields += [field(0, slot: 4, signature: initials), field(1, slot: 3), field(2, slot: 3)]
        return fields
    }
}
