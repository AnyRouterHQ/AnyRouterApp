import Foundation

extension ExtractSession {
    static let demoName = "receipt.png"
    static let demoText = "CAFE SAIGON\n31/12/2026, paid in cash\nPho bo 65,000 + Tra da 15,000\nTOTAL 80,000\nVAT 10% included: 7,273"
    static let demoReply = ##"""
        [{"name":"Merchant","value":"Cafe Saigon","quote":"CAFE SAIGON"},
         {"name":"Date","value":"31/12/2026","quote":"31/12/2026"},
         {"name":"Total","value":"80,000","quote":"TOTAL 80,000"},
         {"name":"Tax","value":"7,273","quote":"VAT 10% included: 7,273"},
         {"name":"Payment method","value":"Cash","quote":"paid in cash"}]
        """##

    static var demoStage: String? {
        DemoData.isEnabled ? UserDefaults.standard.string(forKey: "ARDemoExtract") : nil
    }
}
