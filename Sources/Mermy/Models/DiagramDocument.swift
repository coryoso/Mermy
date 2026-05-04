import Foundation

@MainActor
final class DiagramDocument: ObservableObject {
    let title: String
    let sourceURL: URL?

    @Published var draftDefinition: String
    @Published var isEditMode: Bool
    @Published var viewerCommand: ViewerCommandRequest?
    @Published var zoomPercent = 100
    @Published var renderStatus: RenderStatus = .checking

    init(request: DiagramRequest) {
        title = request.title
        sourceURL = request.sourceURL
        draftDefinition = request.definition
        isEditMode = request.startsInEditMode
    }
}
