import Testing
@testable import AnyRouter

struct StarterCardLayoutTests {
    @Test func anAccessibilityCardHasAFiniteWidthSoTheDetailCanWrap() {
        let width = StarterCardLayout.textWidth(isAccessibilitySize: true)
        #expect(width == StarterCardLayout.accessibilityWidth)
        #expect((width ?? 0) < 390, "narrower than an iPhone, so the last word is not cut at the edge")
    }

    @Test func aRegularCardKeepsTheWidthOfItsText() {
        #expect(StarterCardLayout.textWidth(isAccessibilitySize: false) == nil)
    }
}
