import ScriptRunnerBarCore
import SwiftUI

/// How an outcome looks everywhere: shape and colour, never colour alone.
extension RunOutcome {
    var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .killed: "stop.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .success: Theme.success
        case .failure: Theme.failure
        case .killed: Theme.warning
        }
    }
}
