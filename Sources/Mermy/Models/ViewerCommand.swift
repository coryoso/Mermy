import Foundation

enum ViewerCommand: String {
    case fit
    case actualSize
    case zoomIn
    case zoomOut
}

struct ViewerCommandRequest: Equatable {
    let id = UUID()
    let command: ViewerCommand
}
