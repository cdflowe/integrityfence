import SwiftUI
import UIKit

struct AutoLayoutGenerator {

    /// Generate a bird's-eye-view fence layout diagram from sections
    static func generateDiagram(sections: [FenceSection], size: CGSize = CGSize(width: 600, height: 500)) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        let margin: CGFloat = 50
        let orange = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 1.0)

        return renderer.image { ctx in
            // White background
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            // Light grid
            UIColor.lightGray.withAlphaComponent(0.15).setStroke()
            let gridPath = UIBezierPath()
            gridPath.lineWidth = 0.5
            for x in stride(from: CGFloat(0), to: size.width, by: 30) {
                gridPath.move(to: CGPoint(x: x, y: 0))
                gridPath.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(0), to: size.height, by: 30) {
                gridPath.move(to: CGPoint(x: 0, y: y))
                gridPath.addLine(to: CGPoint(x: size.width, y: y))
            }
            gridPath.stroke()

            guard !sections.isEmpty else { return }

            // Calculate layout
            let totalFootage = sections.reduce(0.0) { $0 + $1.footage }
            guard totalFootage > 0 else { return }

            let drawArea = CGSize(
                width: size.width - margin * 2,
                height: size.height - margin * 2 - 40 // room for title
            )

            // Determine layout shape based on section count
            let points: [CGPoint]
            let sectionRanges: [(start: CGPoint, end: CGPoint, section: FenceSection)]

            if sections.count == 1 {
                // Single straight line
                let p1 = CGPoint(x: margin, y: size.height / 2)
                let p2 = CGPoint(x: margin + drawArea.width, y: size.height / 2)
                points = [p1, p2]
                sectionRanges = [(start: p1, end: p2, section: sections[0])]
            } else if sections.count == 2 {
                // L-shape
                let p1 = CGPoint(x: margin, y: margin + 60)
                let p2 = CGPoint(x: margin, y: margin + drawArea.height)
                let p3 = CGPoint(x: margin + drawArea.width * 0.7, y: margin + drawArea.height)
                points = [p1, p2, p3]
                sectionRanges = [
                    (start: p1, end: p2, section: sections[0]),
                    (start: p2, end: p3, section: sections[1])
                ]
            } else if sections.count == 3 {
                // U-shape
                let p1 = CGPoint(x: margin, y: margin + 60)
                let p2 = CGPoint(x: margin, y: margin + drawArea.height)
                let p3 = CGPoint(x: margin + drawArea.width, y: margin + drawArea.height)
                let p4 = CGPoint(x: margin + drawArea.width, y: margin + 60)
                points = [p1, p2, p3, p4]
                sectionRanges = [
                    (start: p1, end: p2, section: sections[0]),
                    (start: p2, end: p3, section: sections[1]),
                    (start: p3, end: p4, section: sections[2])
                ]
            } else {
                // Rectangular / polygon for 4+ sections
                var corners: [CGPoint] = []
                let cx = size.width / 2
                let cy = size.height / 2 + 10
                let rx = drawArea.width / 2 - 20
                let ry = drawArea.height / 2 - 30
                let n = sections.count
                for i in 0...n {
                    let angle = -CGFloat.pi / 2 + CGFloat(i) * (2 * .pi / CGFloat(n))
                    corners.append(CGPoint(
                        x: cx + rx * cos(angle),
                        y: cy + ry * sin(angle)
                    ))
                }
                points = corners
                var ranges: [(start: CGPoint, end: CGPoint, section: FenceSection)] = []
                for i in 0..<n {
                    ranges.append((start: corners[i], end: corners[i + 1], section: sections[i]))
                }
                sectionRanges = ranges
            }

            // Draw fence lines
            let colors: [UIColor] = [
                UIColor.systemBlue,
                UIColor.systemGreen,
                UIColor.systemRed,
                UIColor.systemPurple,
                UIColor.systemTeal,
                UIColor.systemOrange
            ]

            for (i, seg) in sectionRanges.enumerated() {
                let color = colors[i % colors.count]

                // Draw fence line (thick)
                let linePath = UIBezierPath()
                linePath.move(to: seg.start)
                linePath.addLine(to: seg.end)
                color.setStroke()
                linePath.lineWidth = 4
                linePath.lineCapStyle = .round
                linePath.stroke()

                // Draw post markers
                let postCount = max(2, Int(seg.section.footage / 8))
                for p in 0...postCount {
                    let t = CGFloat(p) / CGFloat(postCount)
                    let px = seg.start.x + (seg.end.x - seg.start.x) * t
                    let py = seg.start.y + (seg.end.y - seg.start.y) * t
                    let postRect = CGRect(x: px - 3, y: py - 3, width: 6, height: 6)
                    color.setFill()
                    UIBezierPath(ovalIn: postRect).fill()
                }

                // Draw gate marker if applicable
                if seg.section.hasGate {
                    let midX = (seg.start.x + seg.end.x) / 2
                    let midY = (seg.start.y + seg.end.y) / 2
                    let gateSize: CGFloat = seg.section.gateType == "Double" ? 24 : 14
                    let gateRect = CGRect(x: midX - gateSize / 2, y: midY - gateSize / 2, width: gateSize, height: gateSize)

                    UIColor.white.setFill()
                    UIBezierPath(rect: gateRect).fill()

                    orange.setStroke()
                    let gatePath = UIBezierPath(rect: gateRect)
                    gatePath.lineWidth = 2
                    gatePath.stroke()

                    // Gate arrow
                    let arrowPath = UIBezierPath()
                    arrowPath.move(to: CGPoint(x: midX, y: midY - gateSize / 2 + 3))
                    arrowPath.addLine(to: CGPoint(x: midX + 4, y: midY))
                    arrowPath.addLine(to: CGPoint(x: midX - 4, y: midY))
                    arrowPath.close()
                    orange.setFill()
                    arrowPath.fill()
                }

                // Draw measurement label
                let midX = (seg.start.x + seg.end.x) / 2
                let midY = (seg.start.y + seg.end.y) / 2

                let labelText = "\(seg.section.label)\n\(Int(seg.section.footage))'"
                let paragraphStyle = NSMutableParagraphStyle()
                paragraphStyle.alignment = .center

                let labelAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 11),
                    .foregroundColor: color,
                    .paragraphStyle: paragraphStyle
                ]
                let bgAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 11),
                    .foregroundColor: color,
                    .backgroundColor: UIColor.white.withAlphaComponent(0.9),
                    .paragraphStyle: paragraphStyle
                ]

                let textSize = (labelText as NSString).size(withAttributes: labelAttrs)

                // Offset label perpendicular to line
                let dx = seg.end.x - seg.start.x
                let dy = seg.end.y - seg.start.y
                let len = sqrt(dx * dx + dy * dy)
                let offsetDist: CGFloat = 20
                let nx = -dy / len * offsetDist
                let ny = dx / len * offsetDist

                let textRect = CGRect(
                    x: midX + nx - textSize.width / 2 - 2,
                    y: midY + ny - textSize.height / 2 - 2,
                    width: textSize.width + 4,
                    height: textSize.height + 4
                )
                (labelText as NSString).draw(in: textRect, withAttributes: bgAttrs)

                // Draw gate label if present
                if seg.section.hasGate {
                    let gateLabelAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 9),
                        .foregroundColor: orange,
                        .backgroundColor: UIColor.white.withAlphaComponent(0.9)
                    ]
                    let gateLabel = seg.section.gateType == "Double" ? "⬜ Dbl Gate" : "🚪 Gate"
                    let glSize = (gateLabel as NSString).size(withAttributes: gateLabelAttrs)
                    (gateLabel as NSString).draw(
                        at: CGPoint(x: midX - glSize.width / 2, y: midY + 14),
                        withAttributes: gateLabelAttrs
                    )
                }
            }

            // Corner markers
            for point in points {
                let cornerRect = CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)
                UIColor.darkGray.setFill()
                UIBezierPath(roundedRect: cornerRect, cornerRadius: 2).fill()
            }

            // Title
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 14),
                .foregroundColor: orange
            ]
            let title = "Fence Layout — \(Int(totalFootage))' Total"
            let titleSize = (title as NSString).size(withAttributes: titleAttrs)
            (title as NSString).draw(
                at: CGPoint(x: (size.width - titleSize.width) / 2, y: 16),
                withAttributes: titleAttrs
            )

            // Legend
            let legendY = size.height - 30
            let legendAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9),
                .foregroundColor: UIColor.gray
            ]
            ("● Post   ⬜ Gate   ── Fence line" as NSString).draw(
                at: CGPoint(x: margin, y: legendY),
                withAttributes: legendAttrs
            )

            // Compass
            let compassAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 12),
                .foregroundColor: UIColor.gray
            ]
            ("N ↑" as NSString).draw(
                at: CGPoint(x: size.width - margin - 10, y: legendY),
                withAttributes: compassAttrs
            )
        }
    }
}
