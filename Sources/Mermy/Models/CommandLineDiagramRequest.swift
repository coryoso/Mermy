import Foundation

func requestFromArguments(_ arguments: [String]) -> DiagramRequest? {
    var title = "Mermaid Diagram"
    var filePath: String?
    var inlineDefinition: String?

    var index = 1
    while index < arguments.count {
        switch arguments[index] {
        case "--title" where index + 1 < arguments.count:
            title = arguments[index + 1]
            index += 2
        case "--file" where index + 1 < arguments.count:
            filePath = arguments[index + 1]
            index += 2
        case "--definition" where index + 1 < arguments.count:
            inlineDefinition = arguments[index + 1]
            index += 2
        default:
            index += 1
        }
    }

    if let filePath,
       let definition = try? String(contentsOf: URL(fileURLWithPath: filePath), encoding: .utf8) {
        return DiagramRequest(title: title, definition: definition, sourceURL: URL(fileURLWithPath: filePath))
    }

    if let inlineDefinition {
        return DiagramRequest(title: title, definition: inlineDefinition)
    }

    return nil
}
