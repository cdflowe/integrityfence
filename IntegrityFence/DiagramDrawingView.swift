import SwiftUI
import MapKit

struct FenceLine: Identifiable {
    let id = UUID()
    var points: [CGPoint]
    var color: Color
    var offset: CGSize = .zero
}

struct DiagramLabel: Identifiable {
    let id = UUID()
    var position: CGPoint
    var text: String
    var color: Color
}

struct DiagramDrawingView: View {
    let sections: [FenceSection]
    var jobAddress: String = ""
    let onSave: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var fenceLines: [FenceLine] = []
    @State private var currentLine: [CGPoint] = []
    @State private var labels: [DiagramLabel] = []
    @State private var showLabelInput = false
    @State private var labelText = ""
    @State private var tapLocation: CGPoint = .zero
    @State private var selectedColor: Color = .black
    @State private var lineWidth: CGFloat = 2.5
    @State private var isMoving = false
    @State private var isErasing = false
    @State private var selectedLineID: UUID?
    @State private var canvasSize: CGSize = .zero
    @State private var clipboard: FenceLine?
    @State private var showSatellite = false
    @State private var satelliteImage: UIImage?
    @State private var isLoadingSatellite = false
    @State private var satelliteScale: CGFloat = 1.0
    @State private var satelliteOffset: CGSize = .zero
    @State private var lastSatelliteDragOffset: CGSize = .zero

    // Canvas zoom & pan
    @State private var canvasScale: CGFloat = 1.0
    @State private var lastCanvasScale: CGFloat = 1.0
    @State private var canvasOffset: CGSize = .zero
    @State private var lastCanvasOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Toolbar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        // Draw / Move toggle
                        Button {
                            isMoving = false
                            isErasing = false
                        } label: {
                            Image(systemName: "pencil.tip")
                                .foregroundStyle(!isMoving && !isErasing ? Theme.orange : .secondary)
                                .font(.title3)
                        }

                        Button {
                            isMoving = true
                            isErasing = false
                        } label: {
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                .foregroundStyle(isMoving ? Theme.orange : .secondary)
                                .font(.title3)
                        }

                        Divider().frame(height: 24)

                        // Eraser
                        Button {
                            isErasing.toggle()
                            if isErasing { isMoving = false }
                        } label: {
                            Image(systemName: "eraser.fill")
                                .foregroundStyle(isErasing ? Theme.orange : .secondary)
                                .font(.title3)
                        }

                        // Undo
                        Button {
                            if !fenceLines.isEmpty { fenceLines.removeLast() }
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .foregroundStyle(fenceLines.isEmpty ? .tertiary : .primary)
                        }
                        .disabled(fenceLines.isEmpty)

                        // Delete — removes selected line, or clears all if none selected
                        Button {
                            if let selected = selectedLineID {
                                fenceLines.removeAll { $0.id == selected }
                                selectedLineID = nil
                            } else {
                                fenceLines.removeAll()
                                labels.removeAll()
                            }
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }

                        Divider().frame(height: 24)

                        // Satellite toggle
                        if !jobAddress.isEmpty {
                            Button {
                                showSatellite.toggle()
                                if showSatellite && satelliteImage == nil {
                                    fetchSatelliteImage()
                                }
                            } label: {
                                Image(systemName: showSatellite ? "globe.americas.fill" : "globe.americas")
                                    .foregroundStyle(showSatellite ? .green : .secondary)
                                    .font(.title3)
                            }
                        }

                        Divider().frame(height: 24)

                        // Zoom controls
                        Button {
                            guard canvasScale < 5.0 else { return }
                            withAnimation(.easeInOut(duration: 0.2)) { canvasScale = min(canvasScale + 0.25, 5.0) }
                        } label: {
                            Image(systemName: "plus.magnifyingglass")
                                .foregroundStyle(canvasScale >= 5.0 ? Color.gray.opacity(0.3) : Theme.orange)
                                .font(.callout)
                        }
                        .disabled(canvasScale >= 5.0)
                        Button {
                            guard canvasScale > 0.5 else { return }
                            withAnimation(.easeInOut(duration: 0.2)) { canvasScale = max(canvasScale - 0.25, 0.5) }
                        } label: {
                            Image(systemName: "minus.magnifyingglass")
                                .foregroundStyle(canvasScale <= 0.5 ? Color.gray.opacity(0.3) : Theme.orange)
                                .font(.callout)
                        }
                        .disabled(canvasScale <= 0.5)
                        if canvasScale != 1.0 || canvasOffset != .zero {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    canvasScale = 1.0
                                    lastCanvasScale = 1.0
                                    canvasOffset = .zero
                                    lastCanvasOffset = .zero
                                    satelliteScale = 1.0
                                    satelliteOffset = .zero
                                }
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .foregroundStyle(Theme.orange)
                                    .font(.callout)
                            }
                        }

                        // Add label
                        Button {
                            tapLocation = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                            showLabelInput = true
                        } label: {
                            Image(systemName: "textformat")
                                .foregroundStyle(.blue)
                                .font(.title3)
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))

                // Mode hint + editing toolbar
                if isMoving {
                    HStack(spacing: 10) {
                        if selectedLineID != nil {
                            // Copy
                            Button {
                                if let line = fenceLines.first(where: { $0.id == selectedLineID }) {
                                    clipboard = line
                                }
                            } label: {
                                VStack(spacing: 2) {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 16))
                                    Text("Copy")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .foregroundStyle(.blue)
                            }
                            .buttonStyle(.plain)

                            // Paste
                            Button {
                                pasteFromClipboard()
                            } label: {
                                VStack(spacing: 2) {
                                    Image(systemName: "doc.on.clipboard")
                                        .font(.system(size: 16))
                                    Text("Paste")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .foregroundStyle(clipboard != nil ? .green : .gray)
                            }
                            .buttonStyle(.plain)
                            .disabled(clipboard == nil)

                            Divider().frame(height: 28)

                            // Rotate Left 90°
                            Button {
                                rotateSelected(degrees: -90)
                            } label: {
                                VStack(spacing: 2) {
                                    Image(systemName: "rotate.left")
                                        .font(.system(size: 16))
                                    Text("Left")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .foregroundStyle(Theme.orange)
                            }
                            .buttonStyle(.plain)

                            // Rotate Right 90°
                            Button {
                                rotateSelected(degrees: 90)
                            } label: {
                                VStack(spacing: 2) {
                                    Image(systemName: "rotate.right")
                                        .font(.system(size: 16))
                                    Text("Right")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .foregroundStyle(Theme.orange)
                            }
                            .buttonStyle(.plain)

                            // Rotate 45°
                            Button {
                                rotateSelected(degrees: 45)
                            } label: {
                                VStack(spacing: 2) {
                                    Image(systemName: "rotate.right")
                                        .font(.system(size: 14))
                                    Text("45°")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .foregroundStyle(.purple)
                            }
                            .buttonStyle(.plain)

                            Divider().frame(height: 28)

                            // Flip horizontal
                            Button {
                                flipSelected(horizontal: true)
                            } label: {
                                VStack(spacing: 2) {
                                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                        .font(.system(size: 14))
                                    Text("Flip")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .foregroundStyle(.teal)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            // Delete
                            Button {
                                fenceLines.removeAll { $0.id == selectedLineID }
                                selectedLineID = nil
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Image(systemName: "hand.draw.fill")
                                .foregroundStyle(Theme.orange)
                            Text("Tap a line to select, then drag to move")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if clipboard != nil {
                                Button {
                                    pasteFromClipboard()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "doc.on.clipboard")
                                        Text("Paste")
                                            .font(.caption2)
                                            .fontWeight(.medium)
                                    }
                                    .foregroundStyle(.green)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.orange.opacity(0.08))
                }

                // Section measurements reference
                if !sections.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sections) { section in
                                Button {
                                    labelText = "\(section.label): \(Int(section.footage))'"
                                    tapLocation = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                                    showLabelInput = true
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(section.label)
                                            .fontWeight(.medium)
                                        Text("\(Int(section.footage))'")
                                            .foregroundStyle(Theme.orange)
                                    }
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Theme.orange.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 6)
                    }
                    .background(Color(.secondarySystemGroupedBackground))
                }

                // Drawing canvas
                GeometryReader { geo in
                    ZStack {
                        // Background: satellite image or white grid
                        if showSatellite, let satImage = satelliteImage {
                            Image(uiImage: satImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geo.size.width * satelliteScale, height: geo.size.height * satelliteScale)
                                .offset(satelliteOffset)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .opacity(0.85)
                        } else {
                            Color.white
                        }

                        // Grid (dimmed over satellite, full on white)
                        Canvas { ctx, size in
                            let gridSpacing: CGFloat = 30
                            let opacity = showSatellite && satelliteImage != nil ? 0.08 : 0.15
                            for x in stride(from: 0, to: size.width, by: gridSpacing) {
                                var path = Path()
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: size.height))
                                ctx.stroke(path, with: .color(.gray.opacity(opacity)), lineWidth: 0.5)
                            }
                            for yPos in stride(from: 0, to: size.height, by: gridSpacing) {
                                var path = Path()
                                path.move(to: CGPoint(x: 0, y: yPos))
                                path.addLine(to: CGPoint(x: size.width, y: yPos))
                                ctx.stroke(path, with: .color(.gray.opacity(opacity)), lineWidth: 0.5)
                            }
                        }

                        // Loading indicator for satellite
                        if isLoadingSatellite {
                            VStack(spacing: 8) {
                                ProgressView()
                                    .scaleEffect(1.2)
                                Text("Loading satellite view...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(20)
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }

                        // Drawn lines
                        Canvas { ctx, _ in
                            for line in fenceLines {
                                guard line.points.count > 1 else { continue }
                                var path = Path()
                                let dx = line.offset.width
                                let dy = line.offset.height
                                path.move(to: CGPoint(x: line.points[0].x + dx, y: line.points[0].y + dy))
                                for pt in line.points.dropFirst() {
                                    path.addLine(to: CGPoint(x: pt.x + dx, y: pt.y + dy))
                                }
                                let isSelected = line.id == selectedLineID
                                ctx.stroke(path, with: .color(isSelected ? .blue : line.color),
                                           lineWidth: isSelected ? 4 : 2.5)
                            }
                            // Current line being drawn
                            if currentLine.count > 1 {
                                var path = Path()
                                path.move(to: currentLine[0])
                                for pt in currentLine.dropFirst() {
                                    path.addLine(to: pt)
                                }
                                ctx.stroke(path, with: .color(selectedColor), lineWidth: 2.5)
                            }
                        }

                        // Touch overlay
                        if isMoving {
                            LineMoveOverlay(
                                fenceLines: $fenceLines,
                                selectedLineID: $selectedLineID
                            )
                        } else {
                            DrawingOverlay(
                                onBegan: { pt in
                                    if isErasing {
                                        fenceLines.removeAll { line in
                                            line.points.contains { p in
                                                hypot(p.x + line.offset.width - pt.x,
                                                      p.y + line.offset.height - pt.y) < 20
                                            }
                                        }
                                    } else {
                                        currentLine = [pt]
                                    }
                                },
                                onMoved: { pt in
                                    if !isErasing { currentLine.append(pt) }
                                },
                                onEnded: {
                                    if !isErasing && currentLine.count > 1 {
                                        fenceLines.append(FenceLine(points: currentLine, color: selectedColor))
                                    }
                                    currentLine = []
                                },
                                onTap: { pt in
                                    if isMoving && !isErasing {
                                        tapLocation = pt
                                        labelText = ""
                                        showLabelInput = true
                                    }
                                }
                            )
                        }

                        // Labels
                        ForEach($labels) { $label in
                            DraggableLabelView(label: $label, isMovable: isMoving) {
                                labels.removeAll { $0.id == label.id }
                            }
                        }
                    }
                    .scaleEffect(canvasScale)
                    .offset(canvasOffset)
                    .clipShape(Rectangle())
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { value in
                                let newScale = lastCanvasScale * value.magnification
                                canvasScale = min(max(newScale, 0.5), 5.0)
                            }
                            .onEnded { value in
                                lastCanvasScale = canvasScale
                            }
                    )
                    .simultaneousGesture(
                        canvasScale > 1.0 && isMoving ?
                        DragGesture(minimumDistance: 5)
                            .onChanged { value in
                                canvasOffset = CGSize(
                                    width: lastCanvasOffset.width + value.translation.width,
                                    height: lastCanvasOffset.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                lastCanvasOffset = canvasOffset
                            }
                        : nil
                    )
                    .onAppear { canvasSize = geo.size }
                    .onChange(of: geo.size) { _, s in canvasSize = s }
                }
            }
            .navigationTitle("Draw Diagram")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let image = renderDiagram()
                        onSave(image)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert("Add Label", isPresented: $showLabelInput) {
                TextField("e.g. 45', Pool, Porch", text: $labelText)
                Button("Add") {
                    if !labelText.isEmpty {
                        labels.append(DiagramLabel(position: tapLocation, text: labelText, color: selectedColor))
                        labelText = ""
                    }
                }
                Button("Cancel", role: .cancel) { labelText = "" }
            } message: {
                Text("Type a measurement or label to place on the diagram")
            }
        }
    }

    // MARK: - Copy / Paste / Rotate / Flip

    private func pasteFromClipboard() {
        guard let source = clipboard else { return }
        // Offset pasted line by 25pt so it's visible next to the original
        let pastedPoints = source.points.map { CGPoint(x: $0.x + 25, y: $0.y + 25) }
        let newLine = FenceLine(points: pastedPoints, color: source.color)
        fenceLines.append(newLine)
        selectedLineID = newLine.id
    }

    private func rotateSelected(degrees: CGFloat) {
        guard let lineID = selectedLineID,
              let idx = fenceLines.firstIndex(where: { $0.id == lineID }) else { return }

        let points = fenceLines[idx].points
        guard !points.isEmpty else { return }

        // Calculate center of the line
        let cx = points.map(\.x).reduce(0, +) / CGFloat(points.count)
        let cy = points.map(\.y).reduce(0, +) / CGFloat(points.count)

        let radians = degrees * .pi / 180

        fenceLines[idx].points = points.map { pt in
            let dx = pt.x - cx
            let dy = pt.y - cy
            return CGPoint(
                x: cx + dx * cos(radians) - dy * sin(radians),
                y: cy + dx * sin(radians) + dy * cos(radians)
            )
        }
    }

    private func flipSelected(horizontal: Bool) {
        guard let lineID = selectedLineID,
              let idx = fenceLines.firstIndex(where: { $0.id == lineID }) else { return }

        let points = fenceLines[idx].points
        guard !points.isEmpty else { return }

        let cx = points.map(\.x).reduce(0, +) / CGFloat(points.count)
        let cy = points.map(\.y).reduce(0, +) / CGFloat(points.count)

        fenceLines[idx].points = points.map { pt in
            if horizontal {
                return CGPoint(x: cx - (pt.x - cx), y: pt.y)
            } else {
                return CGPoint(x: pt.x, y: cy - (pt.y - cy))
            }
        }
    }

    // MARK: - Render Professional Diagram

    private func renderDiagram() -> UIImage {
        let size = CGSize(width: 600, height: 500)
        let renderer = UIGraphicsImageRenderer(size: size)
        let lineColor = UIColor.black

        let scaleX = canvasSize.width > 0 ? size.width / canvasSize.width : 1
        let scaleY = canvasSize.height > 0 ? size.height / canvasSize.height : 1

        return renderer.image { ctx in
            // Background: satellite image or white
            if showSatellite, let satImage = satelliteImage {
                // Replicate the on-screen satellite appearance:
                // The satellite fills the canvas, then is scaled by satelliteScale and offset by satelliteOffset.
                // On top of that, the entire canvas is scaled by canvasScale and offset by canvasOffset.

                // First, calculate how the satellite image fills the canvas (scaledToFill)
                let imgW = satImage.size.width
                let imgH = satImage.size.height
                let canvasAspect = canvasSize.width / canvasSize.height
                let imgAspect = imgW / imgH
                var fillW: CGFloat, fillH: CGFloat
                if imgAspect > canvasAspect {
                    // Image is wider — match height
                    fillH = canvasSize.height
                    fillW = fillH * imgAspect
                } else {
                    // Image is taller — match width
                    fillW = canvasSize.width
                    fillH = fillW / imgAspect
                }

                // Apply satellite zoom
                fillW *= satelliteScale
                fillH *= satelliteScale

                // Center in canvas, then apply satellite offset
                let satX = (canvasSize.width - fillW) / 2 + satelliteOffset.width
                let satY = (canvasSize.height - fillH) / 2 + satelliteOffset.height

                // Now apply canvas zoom: the entire canvas is scaled by canvasScale around its center,
                // then shifted by canvasOffset
                let cx = canvasSize.width / 2
                let cy = canvasSize.height / 2

                // Transform satellite rect through canvas zoom
                let zoomedX = cx + (satX - cx) * canvasScale + canvasOffset.width
                let zoomedY = cy + (satY - cy) * canvasScale + canvasOffset.height
                let zoomedW = fillW * canvasScale
                let zoomedH = fillH * canvasScale

                // Scale to output image size
                let drawRect = CGRect(
                    x: zoomedX * scaleX,
                    y: zoomedY * scaleY,
                    width: zoomedW * scaleX,
                    height: zoomedH * scaleY
                )

                // Clip and draw
                ctx.cgContext.saveGState()
                ctx.cgContext.clip(to: CGRect(origin: .zero, size: size))
                satImage.draw(in: drawRect)
                ctx.cgContext.restoreGState()

                // Slight overlay for readability
                UIColor.white.withAlphaComponent(0.15).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
            } else {
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))

                // Dot grid (only on white background)
                UIColor.lightGray.withAlphaComponent(0.18).setFill()
                for x in stride(from: CGFloat(30), to: size.width - 10, by: 30) {
                    for yp in stride(from: CGFloat(46), to: size.height - 30, by: 30) {
                        UIBezierPath(ovalIn: CGRect(x: x - 1, y: yp - 1, width: 2, height: 2)).fill()
                    }
                }
            }

            // Title bar
            let titleBarRect = CGRect(x: 0, y: 0, width: size.width, height: 38)
            UIColor(white: 0.95, alpha: 1).setFill()
            UIBezierPath(rect: titleBarRect).fill()

            let totalFootage = sections.reduce(0.0) { $0 + $1.footage }
            let titleStr = totalFootage > 0
                ? "Fence Layout — \(Int(totalFootage))' Total"
                : "Fence Layout"
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 14),
                .foregroundColor: UIColor.black
            ]
            let titleSize = (titleStr as NSString).size(withAttributes: titleAttrs)
            (titleStr as NSString).draw(
                at: CGPoint(x: (size.width - titleSize.width) / 2, y: 11),
                withAttributes: titleAttrs
            )
            UIColor.lightGray.setStroke()
            let divider = UIBezierPath()
            divider.move(to: CGPoint(x: 0, y: 38))
            divider.addLine(to: CGPoint(x: size.width, y: 38))
            divider.lineWidth = 1
            divider.stroke()

            // Render fence lines — straightened
            // Apply canvas zoom: transform canvas coords through zoom before scaling to output
            let cx = canvasSize.width / 2
            let cy = canvasSize.height / 2

            for (_, line) in fenceLines.enumerated() {
                guard line.points.count > 1 else { continue }
                let dx = line.offset.width
                let dy = line.offset.height
                let shifted = line.points.map { pt -> CGPoint in
                    // Apply canvas zoom around center, then canvas offset, then scale to output
                    let zx = cx + (pt.x + dx - cx) * canvasScale + canvasOffset.width
                    let zy = cy + (pt.y + dy - cy) * canvasScale + canvasOffset.height
                    return CGPoint(x: zx * scaleX, y: zy * scaleY)
                }

                let simplified = rdpSimplify(shifted, epsilon: 12)
                let snapped = snapAngles(simplified)

                // Shadow
                let shadowPath = UIBezierPath()
                shadowPath.move(to: snapped[0])
                for pt in snapped.dropFirst() { shadowPath.addLine(to: pt) }
                shadowPath.lineWidth = 7
                shadowPath.lineCapStyle = .round
                shadowPath.lineJoinStyle = .round
                UIColor.black.withAlphaComponent(0.06).setStroke()
                shadowPath.stroke()

                // Main line
                let path = UIBezierPath()
                path.move(to: snapped[0])
                for pt in snapped.dropFirst() { path.addLine(to: pt) }
                path.lineWidth = 4
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                lineColor.setStroke()
                path.stroke()

                // Corner posts
                lineColor.setFill()
                for pt in snapped {
                    let sq: CGFloat = 8
                    UIBezierPath(roundedRect: CGRect(x: pt.x - sq/2, y: pt.y - sq/2, width: sq, height: sq), cornerRadius: 1.5).fill()
                }

                // Intermediate posts
                for s in 0..<(snapped.count - 1) {
                    let a = snapped[s], b = snapped[s + 1]
                    let segLen = hypot(b.x - a.x, b.y - a.y)
                    if segLen > 50 {
                        let numPosts = max(1, Int(segLen / 35))
                        for p in 1..<numPosts {
                            let t = CGFloat(p) / CGFloat(numPosts)
                            let px = a.x + (b.x - a.x) * t
                            let py = a.y + (b.y - a.y) * t
                            UIBezierPath(ovalIn: CGRect(x: px - 3, y: py - 3, width: 6, height: 6)).fill()
                        }
                    }
                }
            }

            // Render labels
            for label in labels {
                let zoomedLx = cx + (label.position.x - cx) * canvasScale + canvasOffset.width
                let zoomedLy = cy + (label.position.y - cy) * canvasScale + canvasOffset.height
                let lx = zoomedLx * scaleX
                let ly = zoomedLy * scaleY
                let labelFont = UIFont.boldSystemFont(ofSize: 13)
                let textAttrs: [NSAttributedString.Key: Any] = [
                    .font: labelFont,
                    .foregroundColor: UIColor.black
                ]
                let textSize = (label.text as NSString).size(withAttributes: textAttrs)
                let pad: CGFloat = 7
                let badgeRect = CGRect(
                    x: lx - textSize.width / 2 - pad,
                    y: ly - textSize.height / 2 - pad / 2,
                    width: textSize.width + pad * 2,
                    height: textSize.height + pad
                )
                UIColor.white.setFill()
                let badge = UIBezierPath(roundedRect: badgeRect, cornerRadius: 5)
                badge.fill()
                UIColor.lightGray.setStroke()
                badge.lineWidth = 1
                badge.stroke()
                (label.text as NSString).draw(
                    at: CGPoint(x: lx - textSize.width / 2, y: ly - textSize.height / 2),
                    withAttributes: textAttrs
                )
            }

            // Legend
            let legendY = size.height - 26
            let legendBg = CGRect(x: 0, y: legendY - 6, width: size.width, height: 32)
            UIColor(white: 0.97, alpha: 1).setFill()
            UIBezierPath(rect: legendBg).fill()
            UIColor.lightGray.withAlphaComponent(0.3).setStroke()
            let legendLine = UIBezierPath()
            legendLine.move(to: CGPoint(x: 0, y: legendY - 6))
            legendLine.addLine(to: CGPoint(x: size.width, y: legendY - 6))
            legendLine.lineWidth = 0.5
            legendLine.stroke()

            let legendAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9),
                .foregroundColor: UIColor.gray
            ]
            ("■ Post   ── Fence Line   ● Intermediate Post" as NSString).draw(
                at: CGPoint(x: 20, y: legendY),
                withAttributes: legendAttrs
            )
            let compassAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 11),
                .foregroundColor: UIColor.gray
            ]
            ("N ↑" as NSString).draw(at: CGPoint(x: size.width - 40, y: legendY), withAttributes: compassAttrs)

            // Border
            UIColor.lightGray.withAlphaComponent(0.4).setStroke()
            let border = UIBezierPath(rect: CGRect(x: 0.5, y: 0.5, width: size.width - 1, height: size.height - 1))
            border.lineWidth = 1
            border.stroke()
        }
    }

    // MARK: - Line straightening

    private func rdpSimplify(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var maxDist: CGFloat = 0
        var maxIdx = 0
        let first = points.first!, last = points.last!
        for i in 1..<(points.count - 1) {
            let d = perpendicularDistance(points[i], lineStart: first, lineEnd: last)
            if d > maxDist { maxDist = d; maxIdx = i }
        }
        if maxDist > epsilon {
            let left = rdpSimplify(Array(points[0...maxIdx]), epsilon: epsilon)
            let right = rdpSimplify(Array(points[maxIdx...]), epsilon: epsilon)
            return Array(left.dropLast()) + right
        }
        return [first, last]
    }

    private func perpendicularDistance(_ point: CGPoint, lineStart: CGPoint, lineEnd: CGPoint) -> CGFloat {
        let dx = lineEnd.x - lineStart.x, dy = lineEnd.y - lineStart.y
        let len = hypot(dx, dy)
        guard len > 0 else { return hypot(point.x - lineStart.x, point.y - lineStart.y) }
        return abs(dy * point.x - dx * point.y + lineEnd.x * lineStart.y - lineEnd.y * lineStart.x) / len
    }

    private func snapAngles(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count > 1 else { return points }
        var result = [points[0]]
        let threshold: CGFloat = 15
        for i in 1..<points.count {
            let prev = result.last!
            let curr = points[i]
            let angle = abs(atan2(curr.y - prev.y, curr.x - prev.x) * 180 / .pi)
            var snapped = curr
            if angle < threshold || angle > (180 - threshold) {
                snapped = CGPoint(x: curr.x, y: prev.y)
            } else if abs(angle - 90) < threshold {
                snapped = CGPoint(x: prev.x, y: curr.y)
            }
            result.append(snapped)
        }
        return result
    }

    // MARK: - Satellite Image

    private func fetchSatelliteImage() {
        guard !jobAddress.isEmpty else { return }
        isLoadingSatellite = true

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = jobAddress
        let search = MKLocalSearch(request: request)

        search.start { response, error in
            guard let mapItem = response?.mapItems.first else {
                isLoadingSatellite = false
                return
            }
            let coordinate = mapItem.location.coordinate
            guard CLLocationCoordinate2DIsValid(coordinate) else {
                isLoadingSatellite = false
                return
            }

            let options = MKMapSnapshotter.Options()
            options.region = MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: 80,
                longitudinalMeters: 80
            )
            options.mapType = .satellite
            options.size = CGSize(width: 800, height: 800)
            options.scale = UITraitCollection.current.displayScale

            let snapshotter = MKMapSnapshotter(options: options)
            snapshotter.start { snapshot, error in
                DispatchQueue.main.async {
                    isLoadingSatellite = false
                    if let snapshot {
                        satelliteImage = snapshot.image
                    }
                }
            }
        }
    }
}

// MARK: - Draggable Label

struct DraggableLabelView: View {
    @Binding var label: DiagramLabel
    let isMovable: Bool
    let onRemove: () -> Void

    var body: some View {
        Text(label.text)
            .font(.caption)
            .fontWeight(.bold)
            .foregroundStyle(label.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.white.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isMovable ? Color.blue.opacity(0.5) : label.color.opacity(0.3),
                            lineWidth: isMovable ? 1.5 : 0.5)
            )
            .position(label.position)
            .gesture(
                isMovable ?
                DragGesture()
                    .onChanged { value in label.position = value.location }
                : nil
            )
            .contextMenu {
                Button(role: .destructive) { onRemove() } label: {
                    Label("Remove", systemImage: "trash")
                }
            }
    }
}

// MARK: - Drawing Overlay (freehand)

struct DrawingOverlay: UIViewRepresentable {
    let onBegan: (CGPoint) -> Void
    let onMoved: (CGPoint) -> Void
    let onEnded: () -> Void
    let onTap: (CGPoint) -> Void

    func makeUIView(context: Context) -> DrawingUIView {
        let view = DrawingUIView()
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: DrawingUIView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    class Coordinator: NSObject, DrawingUIViewDelegate {
        var parent: DrawingOverlay
        init(parent: DrawingOverlay) { self.parent = parent }
        func drawingBegan(at point: CGPoint) { parent.onBegan(point) }
        func drawingMoved(to point: CGPoint) { parent.onMoved(point) }
        func drawingEnded() { parent.onEnded() }
        func tapped(at point: CGPoint) { parent.onTap(point) }
    }
}

// MARK: - Line Move Overlay

struct LineMoveOverlay: UIViewRepresentable {
    @Binding var fenceLines: [FenceLine]
    @Binding var selectedLineID: UUID?

    func makeUIView(context: Context) -> LineMoveUIView {
        let view = LineMoveUIView()
        view.backgroundColor = .clear
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: LineMoveUIView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    class Coordinator: NSObject {
        var parent: LineMoveOverlay
        var dragStart: CGPoint?
        var dragLineID: UUID?

        init(parent: LineMoveOverlay) { self.parent = parent }

        func began(at point: CGPoint) {
            var bestDist: CGFloat = 30
            var bestID: UUID?
            for line in parent.fenceLines {
                let dx = line.offset.width
                let dy = line.offset.height
                for pt in line.points {
                    let d = hypot(pt.x + dx - point.x, pt.y + dy - point.y)
                    if d < bestDist { bestDist = d; bestID = line.id }
                }
            }
            parent.selectedLineID = bestID
            dragLineID = bestID
            dragStart = point
        }

        func moved(to point: CGPoint) {
            guard let start = dragStart, let lineID = dragLineID,
                  let idx = parent.fenceLines.firstIndex(where: { $0.id == lineID }) else { return }
            let dx = point.x - start.x
            let dy = point.y - start.y
            parent.fenceLines[idx].offset = CGSize(
                width: parent.fenceLines[idx].offset.width + dx,
                height: parent.fenceLines[idx].offset.height + dy
            )
            dragStart = point
        }

        func ended() {
            guard let lineID = dragLineID,
                  let idx = parent.fenceLines.firstIndex(where: { $0.id == lineID }) else { return }
            let dx = parent.fenceLines[idx].offset.width
            let dy = parent.fenceLines[idx].offset.height
            parent.fenceLines[idx].points = parent.fenceLines[idx].points.map {
                CGPoint(x: $0.x + dx, y: $0.y + dy)
            }
            parent.fenceLines[idx].offset = .zero
            dragStart = nil
            dragLineID = nil
        }
    }
}

class LineMoveUIView: UIView {
    weak var coordinator: LineMoveOverlay.Coordinator?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let pt = touches.first?.location(in: self) else { return }
        coordinator?.began(at: pt)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let pt = touches.first?.location(in: self) else { return }
        coordinator?.moved(to: pt)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        coordinator?.ended()
    }
}

// MARK: - Drawing UIView

protocol DrawingUIViewDelegate: AnyObject {
    func drawingBegan(at point: CGPoint)
    func drawingMoved(to point: CGPoint)
    func drawingEnded()
    func tapped(at point: CGPoint)
}

class DrawingUIView: UIView {
    weak var delegate: DrawingUIViewDelegate?
    private var hasMoved = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        hasMoved = false
        delegate?.drawingBegan(at: point)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        hasMoved = true
        delegate?.drawingMoved(to: point)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if !hasMoved, let point = touches.first?.location(in: self) {
            delegate?.tapped(at: point)
        }
        delegate?.drawingEnded()
    }
}

#Preview {
    DiagramDrawingView(sections: [
        FenceSection(label: "Section 1", footage: 52, hasGate: false, gateType: "Walk"),
        FenceSection(label: "Section 2", footage: 45, hasGate: true, gateType: "Walk"),
        FenceSection(label: "Section 3", footage: 22, hasGate: false, gateType: "Walk"),
    ]) { _ in }
}
