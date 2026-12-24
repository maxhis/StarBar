import AppKit

enum MenuBarIcon: Sendable {
    case allRead, unread, lowRating

    var image: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let star = Self.star()
            let detail = NSBezierPath()
            if self == .lowRating {
                detail.appendRoundedRect(.init(x: 8, y: 4.5, width: 2, height: 5.5), xRadius: 1, yRadius: 1)
                detail.appendOval(in: .init(x: 8, y: 11, width: 2, height: 2))
            } else {
                detail.appendRoundedRect(.init(x: 5, y: 7, width: 8, height: 1.5), xRadius: 0.75, yRadius: 0.75)
                detail.appendRoundedRect(.init(x: 5, y: 10, width: 5, height: 1.5), xRadius: 0.75, yRadius: 0.75)
            }
            star.lineWidth = 1.4
            star.stroke()
            if self == .allRead {
                detail.fill()
            } else {
                star.windingRule = .evenOdd
                star.append(detail)
                star.fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // The lower-left point curves out into the logo's speech bubble tail.
    private static func star() -> NSBezierPath {
        let path = CGMutablePath()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        path.move(to: point(7.75, 2))
        path.addCurve(to: point(10.25, 2), control1: point(8.4, 0.65), control2: point(9.6, 0.65))
        path.addLine(to: point(11.8, 5.2))
        path.addQuadCurve(to: point(12.6, 5.8), control: point(12, 5.7))
        path.addLine(to: point(15.7, 6.2))
        path.addCurve(to: point(16.5, 8.6), control1: point(17.2, 6.4), control2: point(17.5, 7.6))
        path.addLine(to: point(14.2, 11))
        path.addQuadCurve(to: point(13.9, 12), control: point(13.8, 11.4))
        path.addLine(to: point(14.5, 15.2))
        path.addCurve(to: point(12.5, 16.6), control1: point(14.8, 16.8), control2: point(13.8, 17.3))
        path.addLine(to: point(9.4, 15))
        path.addQuadCurve(to: point(8.3, 15), control: point(8.85, 14.7))
        path.addCurve(to: point(1.9, 17), control1: point(6.1, 16.1), control2: point(4, 17))
        path.addQuadCurve(to: point(1.7, 16.5), control: point(1.35, 17))
        path.addCurve(to: point(3.7, 12), control1: point(2.9, 15.2), control2: point(3.4, 13.7))
        path.addQuadCurve(to: point(3.4, 11), control: point(3.8, 11.4))
        path.addLine(to: point(1.4, 8.6))
        path.addCurve(to: point(2.3, 6.2), control1: point(0.5, 7.6), control2: point(0.8, 6.4))
        path.addLine(to: point(5.4, 5.8))
        path.addQuadCurve(to: point(6.2, 5.2), control: point(6, 5.7))
        path.closeSubpath()
        return NSBezierPath(cgPath: path)
    }
}
