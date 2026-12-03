import Foundation

extension ExtractSession {
    static let demoName = "receipt.png"
    static let demoText = "CAFE SAIGON\nPho bo 65,000\nTra da 15,000\nTOTAL 80,000\nCảm ơn quý khách"
    static let demoReply = ##"""
        [{"name":"Merchant","value":"Cafe Saigon","quote":"CAFE SAIGON"},
         {"name":"Date","value":"","quote":""},
         {"name":"Total","value":"80,000","quote":"TOTAL 80,000"},
         {"name":"Tax","value":"8,000","quote":"VAT 10% 8,000"}]
        """##

    static var demoStage: String? {
        DemoData.isEnabled ? UserDefaults.standard.string(forKey: "ARDemoExtract") : nil
    }
}
