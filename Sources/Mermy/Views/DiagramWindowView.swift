import AppKit
import SwiftUI

struct DiagramWindowView: View {
    @ObservedObject private var document: DiagramDocument
    @State private var editorWidth: CGFloat = 340
    @State private var editorDragStartWidth: CGFloat?

    init(document: DiagramDocument) {
        self.document = document
    }

    var body: some View {
        HStack(spacing: 0) {
            if document.isEditMode {
                editorPane
                    .frame(width: editorWidth)
                    .transition(.move(edge: .leading).combined(with: .opacity))

                editorResizeHandle
            }

            viewerPane
                .frame(minWidth: 420, minHeight: 320)
                .layoutPriority(1)
        }
        .frame(minWidth: 640, minHeight: 420)
        .tint(Color(red: 0.42, green: 0.23, blue: 0.78))
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    withAnimation(.smooth(duration: 0.22)) {
                        document.isEditMode.toggle()
                    }
                } label: {
                    Label(document.isEditMode ? "Hide Editor" : "Open Editor", systemImage: "sidebar.left")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .help(document.isEditMode ? "Hide editor" : "Show editor")
            }
        }
        .toolbarBackground(.regularMaterial, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .animation(.smooth(duration: 0.22), value: document.isEditMode)
        .onChange(of: document.draftDefinition) { _, _ in
            document.renderStatus = .checking
        }
    }

    private var editorPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Editor")
                    .font(.headline)

                if case .invalid(let message, let line) = document.renderStatus {
                    Label(line.map { "Invalid on line \($0)" } ?? "Invalid", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color(red: 0.65, green: 0.22, blue: 0.72))
                        .help(message)
                }

                Spacer()

                Button {
                    document.draftDefinition = MermaidFormatter.format(document.draftDefinition)
                    document.renderStatus = .checking
                } label: {
                    Label("Format", systemImage: "text.alignleft")
                }
                .labelStyle(.iconOnly)
                .help("Format diagram")
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            MermaidCodeEditor(text: $document.draftDefinition, renderStatus: document.renderStatus)
        }
        .background {
            ZStack {
                Color(red: 0.52, green: 0.38, blue: 0.88).opacity(0.1)
                Rectangle().fill(.thinMaterial)
            }
        }
    }

    private var editorResizeHandle: some View {
        ZStack {
            Divider()

            Rectangle()
                .fill(Color.clear)
                .frame(width: 10)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if editorDragStartWidth == nil {
                                editorDragStartWidth = editorWidth
                            }

                            let proposedWidth = (editorDragStartWidth ?? editorWidth) + value.translation.width
                            editorWidth = min(max(proposedWidth, 240), 640)
                        }
                        .onEnded { _ in
                            editorDragStartWidth = nil
                        }
                )
                .onHover { isHovering in
                    if isHovering {
                        NSCursor.resizeLeftRight.push()
                    } else {
                        NSCursor.pop()
                    }
                }
                .help("Resize editor")
        }
        .frame(width: 10)
    }

    private var viewerPane: some View {
        ZStack(alignment: .bottomTrailing) {
            MermaidWebView(
                definition: document.draftDefinition,
                command: document.viewerCommand,
                zoomPercent: $document.zoomPercent,
                renderStatus: $document.renderStatus
            )
            .ignoresSafeArea(.container, edges: .all)

            floatingZoomControls
                .padding(14)
        }
    }

    private func sendViewerCommand(_ command: ViewerCommand) {
        document.viewerCommand = ViewerCommandRequest(command: command)
    }

    private var floatingZoomControls: some View {
        HStack(spacing: 8) {
            Button {
                sendViewerCommand(.fit)
            } label: {
                Label("Fit", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .labelStyle(.iconOnly)
            .help("Fit")

            Button {
                sendViewerCommand(.actualSize)
            } label: {
                Text("1:1")
                    .font(.caption.monospacedDigit())
                    .frame(minWidth: 24)
            }
            .help("Actual size")

            Divider()
                .frame(height: 18)

            Button {
                sendViewerCommand(.zoomOut)
            } label: {
                Label("Zoom Out", systemImage: "minus.magnifyingglass")
            }
            .labelStyle(.iconOnly)
            .help("Zoom out")

            Text("\(document.zoomPercent)%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Color(red: 0.45, green: 0.38, blue: 0.62))
                .frame(width: 54)

            Button {
                sendViewerCommand(.zoomIn)
            } label: {
                Label("Zoom In", systemImage: "plus.magnifyingglass")
            }
            .labelStyle(.iconOnly)
            .help("Zoom in")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .glassEffect(in: Capsule())
    }
}
