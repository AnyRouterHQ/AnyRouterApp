import Foundation

extension ToolCall {
    /// The call's name and its arguments written again with sorted keys and no spacing, so the same call with its keys in
    /// another order is the same call (agent v2 U21). Arguments that are not JSON count as written.
    var fingerprint: String {
        guard let object = try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8), options: .fragmentsAllowed),
              let sorted = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed])
        else { return name + "\n" + argumentsJSON }
        return name + "\n" + String(decoding: sorted, as: UTF8.self)
    }
}
