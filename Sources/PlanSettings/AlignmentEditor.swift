import PlanCore
import SwiftUI

struct AlignmentEditor: View {
    let paths: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var preview: AlignmentPreview?
    @State private var points: [[CGPoint]] = [[], []]
    @State private var notice = ""
    @State private var busy = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Repair alignment").font(.title2.bold())
            Text("Pick two widely spaced landmarks on each drawing in the same order. Only this pair will be compared.")
            if let preview {
                Text(preview.caption).font(.callout).lineLimit(2)
                HStack {
                    ForEach(0..<2, id: \.self) { side in
                        if let image = NSImage(data: preview.images[side]) {
                            Image(nsImage: image).resizable().scaledToFit()
                                .overlay {
                                    GeometryReader { proxy in
                                        ZStack {
                                            Color.clear.contentShape(Rectangle()).onTapGesture { location in
                                                guard points[side].count < 2 else { return }
                                                points[side].append(CGPoint(x: location.x / proxy.size.width,
                                                                            y: location.y / proxy.size.height))
                                            }
                                            ForEach(points[side].indices, id: \.self) { index in
                                                let point = points[side][index]
                                                Text("\(index + 1)").font(.caption.bold()).foregroundStyle(.white)
                                                    .frame(width: 18, height: 18).background(.blue, in: Circle())
                                                    .position(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
                                                    .allowsHitTesting(false)
                                            }
                                        }
                                    }
                                }
                                .border(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .frame(height: 385)
                .disabled(busy)
            }
            if busy { ProgressView().controlSize(.small) }
            if !notice.isEmpty { Text(notice).foregroundStyle(.secondary) }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                if let preview {
                    Button("Reset points") { points = [[], []] }
                    Button("Next uncertain pair") { Task { await load(preview.next) } }
                    Spacer()
                    Button("Compare this pair") { Task { await compare(preview.token) } }
                        .disabled(points.contains { $0.count != 2 })
                }
            }.disabled(busy)
        }
        .padding(22).frame(width: min(1050, (NSScreen.main?.visibleFrame.width ?? 1060) - 60))
        .interactiveDismissDisabled(busy)
        .task { await load(0) }
    }

    private func load(_ start: Int) async {
        busy = true
        notice = ""
        let files = paths
        do {
            preview = try await Task.detached { try PlanComparison.preview(paths: files, start: start) }.value
            points = [[], []]
        } catch { notice = CompareError.diagnostic(for: error) }
        busy = false
    }

    private func compare(_ token: String) async {
        busy = true
        let files = paths
        let coordinates = points.joined().flatMap { [Double($0.x), Double($0.y)] }
        do {
            let output = try await Task.detached {
                try PlanComparison.repair(paths: files, token: token, points: coordinates)
            }.value
            NSWorkspace.shared.activateFileViewerSelecting([output])
            dismiss()
        } catch { notice = CompareError.diagnostic(for: error) }
        busy = false
    }
}
