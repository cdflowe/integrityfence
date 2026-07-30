import SwiftUI

struct SignatureCaptureView: View {
    let customerName: String
    let estimateTotal: String
    let onSave: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var lines: [[CGPoint]] = []
    @State private var currentLine: [CGPoint] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    if !customerName.isEmpty {
                        Text(customerName)
                            .font(.headline)
                    }
                    Text("Estimate Total: \(estimateTotal)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Sign below to approve this estimate")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding()

                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                        )

                    Canvas { context, size in
                        for line in lines {
                            drawLine(line, in: &context)
                        }
                        if !currentLine.isEmpty {
                            drawLine(currentLine, in: &context)
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                currentLine.append(value.location)
                            }
                            .onEnded { _ in
                                lines.append(currentLine)
                                currentLine = []
                            }
                    )

                    if lines.isEmpty && currentLine.isEmpty {
                        Text("Sign Here")
                            .font(.title2)
                            .foregroundStyle(.gray.opacity(0.3))
                            .allowsHitTesting(false)
                    }
                }
                .frame(height: 200)
                .padding(.horizontal)

                HStack {
                    Spacer()
                    Text("X")
                        .font(.title2)
                        .foregroundStyle(.gray)
                    Rectangle()
                        .fill(Color.gray.opacity(0.5))
                        .frame(height: 1)
                }
                .padding(.horizontal, 32)
                .padding(.top, 4)

                Spacer()

                HStack(spacing: 16) {
                    Button {
                        lines = []
                        currentLine = []
                    } label: {
                        Text("Clear")
                            .fontWeight(.medium)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.red.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        if let image = renderSignature() {
                            onSave(image)
                            dismiss()
                        }
                    } label: {
                        Text("Accept & Sign")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(lines.isEmpty ? Color.gray : Color.green)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(lines.isEmpty)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Signature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func drawLine(_ points: [CGPoint], in context: inout GraphicsContext) {
        guard points.count > 1 else { return }
        var path = Path()
        path.move(to: points[0])
        for i in 1..<points.count {
            path.addLine(to: points[i])
        }
        context.stroke(path, with: .color(.black), lineWidth: 2.5)
    }

    private func renderSignature() -> UIImage? {
        let size = CGSize(width: 600, height: 200)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            let screenWidth = (UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds.width }
                .first ?? 390)
            let scaleX = size.width / (screenWidth - 32)
            let scaleY = size.height / 200.0

            let path = UIBezierPath()
            for line in lines {
                guard let first = line.first else { continue }
                path.move(to: CGPoint(x: first.x * scaleX, y: first.y * scaleY))
                for point in line.dropFirst() {
                    path.addLine(to: CGPoint(x: point.x * scaleX, y: point.y * scaleY))
                }
            }
            UIColor.black.setStroke()
            path.lineWidth = 2.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
    }
}
