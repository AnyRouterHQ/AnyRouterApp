import Foundation

extension Bundle {
    func infoString(_ key: String, default fallback: String) -> String {
        infoDictionary?[key] as? String ?? fallback
    }
}
