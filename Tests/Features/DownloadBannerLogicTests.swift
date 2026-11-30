import Testing
@testable import AnyRouter

struct DownloadBannerLogicTests {
    private func item(_ name: String, _ state: DownloadState) -> DownloadBannerLogic.Item {
        DownloadBannerLogic.Item(name: name, state: state)
    }

    @Test func nothingRunningShowsNoBanner() {
        let items = [
            item("A", .notInstalled),
            item("B", .installed),
            item("C", .paused(progress: 0.4)),
            item("D", .failed("offline")),
        ]
        #expect(DownloadBannerLogic.banner(items) == nil)
    }

    @Test func oneDownloadShowsItsNameAndPercent() {
        let banner = DownloadBannerLogic.banner([item("Inkling", .downloading(progress: 0.42))])
        #expect(banner == DownloadBanner(title: "Downloading Inkling", detail: "42%"))
    }

    @Test func anUnknownSizeShowsAnEllipsis() {
        let banner = DownloadBannerLogic.banner([item("Inkling", .downloading(progress: nil))])
        #expect(banner?.detail == "…")
    }

    @Test func verifyingNamesTheCheck() {
        let banner = DownloadBannerLogic.banner([item("Inkling", .verifying)])
        #expect(banner == DownloadBanner(title: "Checking Inkling", detail: "You can keep using the app"))
    }

    @Test func twoDownloadsCountInsteadOfNamingOne() {
        let banner = DownloadBannerLogic.banner([
            item("Inkling", .downloading(progress: 0.1)),
            item("Voice", .verifying),
        ])
        #expect(banner == DownloadBanner(title: "Downloading 2 models", detail: "You can keep using the app"))
    }
}
