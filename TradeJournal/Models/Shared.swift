import Foundation

/// Load state shared by every data screen: "loading / loaded / error" is always
/// explicit, so no screen can accidentally render a blank page.
enum LoadState {
    case loading
    case loaded
    case failed(String)

    var isFailed: Bool {
        if case .failed = self {
            return true
        }
        return false
    }
}

/// A one-line confirmation or error shown inside a page (not a modal).
struct Notice: Identifiable, Equatable {
    var id = UUID()
    var message: String
    var isError: Bool

    static func error(_ message: String) -> Notice {
        return Notice(message: message, isError: true)
    }

    static func info(_ message: String) -> Notice {
        return Notice(message: message, isError: false)
    }
}
