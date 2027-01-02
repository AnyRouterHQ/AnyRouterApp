import SwiftUI
import Testing

@testable import AnyRouter

/// The catalog's logos. The markup here is cut from live files.
@MainActor
struct SVGMarkTests {
    private func mark(_ body: String, root: String = #"viewBox="0 0 24 24" fill="none""#) -> SVGMark? {
        SVGMark(Data(#"<svg xmlns="http://www.w3.org/2000/svg" \#(root)>\#(body)</svg>"#.utf8))
    }

    private func bounds(_ d: String) -> CGRect? { SVGScanner.path(d)?.boundingRect }

    private func isClose(_ a: CGRect?, _ b: CGRect) -> Bool {
        guard let a else { return false }
        return abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01
            && abs(a.maxX - b.maxX) < 0.01 && abs(a.maxY - b.maxY) < 0.01
    }

    @Test func aStrokedMarkTakesItsGroupsStyleAndTheTextColor() throws {
        let group = #"<g stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">"#
        let drawn = try #require(mark("<title>R</title>\(group)<path d=\"M12 3 20 12 12 21 4 12Z\"/></g><circle cx=\"2\" cy=\"2\" r=\"1\" fill=\"black\" opacity=\"0.5\"/>"))
        #expect(drawn.box == CGRect(x: 0, y: 0, width: 24, height: 24))
        #expect(drawn.shapes.count == 2 && drawn.isTemplate)
        let (line, dot) = (drawn.shapes[0], drawn.shapes[1])
        #expect(line.style.fill == nil && line.style.stroke == .ink && line.style.lineWidth == 1.5)
        #expect(line.style.cap == .round && line.style.join == .round)
        #expect(dot.style.fill == .ink && dot.style.stroke == nil && dot.style.opacity == 0.5)
        #expect(drawn.image(side: 20).renderingMode == .alwaysTemplate)
        #expect(drawn.image(side: 20).size == CGSize(width: 20, height: 20))
    }

    @Test func aColorMarkKeepsItsColorsAndItsShape() throws {
        let wide = try #require(mark(##"<rect width="8" height="4" fill="#FFE237"/><path d="M0 0H8" style="fill:#abc; opacity:0.98"/>"##, root: #"viewBox="0 0 48 24""#))
        #expect(!wide.isTemplate)
        #expect(wide.shapes.map(\.style.fill) == [.rgb(0xFFE237), .rgb(0xAABBCC)])
        #expect(wide.image(side: 20).renderingMode == .alwaysOriginal)
        #expect(wide.image(side: 20).size == CGSize(width: 20, height: 10))
    }

    @Test func aFileThatCannotBeDrawnWholeIsNotDrawn() {
        #expect(mark(#"<rect width="48" height="48"/><text x="24" y="31">A</text>"#) == nil)
        #expect(mark(#"<image href="data:image/webp;base64,UklG"/>"#) == nil)
        #expect(mark(#"<path fill="url(#a)" d="M0 0H8"/>"#) == nil)
        #expect(mark(#"<path d="M0 0 X 3"/>"#) == nil)
        #expect(mark(#"<path transform="skewX(3)" d="M0 0H8"/>"#) == nil)
        #expect(mark(#"<path d="M0 0H8"/>"#, root: "") == nil, "no size")
        #expect(mark("") == nil)
        #expect(SVGMark(Data("<html>".utf8)) == nil)
    }

    @Test func packedNumbersAndRelativeCommandsAreRead() {
        #expect(isClose(bounds("M1.5.5-2-3"), CGRect(x: -2, y: -3, width: 3.5, height: 3.5)))
        #expect(isClose(bounds("m1 1 2 0v3h-2z m5 5h1v1e1"), CGRect(x: 1, y: 1, width: 6, height: 15)))
        #expect(SVGScanner.path("M1") == nil && SVGScanner.path("3 4") == nil)
    }

    @Test func aSmoothCurveMirrorsTheLastControlPoint() {
        #expect(SVGScanner.path("M0 0C0 4 4 4 4 0S8-4 8 0") == SVGScanner.path("M0 0C0 4 4 4 4 0C4-4 8-4 8 0"))
        #expect(SVGScanner.path("M0 0Q2 4 4 0T8 0") == SVGScanner.path("M0 0Q2 4 4 0Q6-4 8 0"))
        #expect(SVGScanner.path("M0 0S4 4 4 0") == SVGScanner.path("M0 0C0 0 4 4 4 0"), "nothing to mirror")
    }

    @Test func arcsTurnTheWayTheirFlagsSay() {
        // A half circle on a 2-unit chord, each way round, with the flags packed as minifiers write them.
        #expect(isClose(bounds("M0 0A1 1 0 012 0"), CGRect(x: 0, y: -1, width: 2, height: 1)))
        #expect(isClose(bounds("M0 0A1 1 0 002 0"), CGRect(x: 0, y: 0, width: 2, height: 1)))
        // Radii too short for the chord grow to reach it.
        #expect(isClose(bounds("M0 0A.1.1 0 012 0"), CGRect(x: 0, y: -1, width: 2, height: 1)))
        // Three quarters of a circle about (0, 0).
        #expect(isClose(bounds("M1 0A1 1 0 110-1"), CGRect(x: -1, y: -1, width: 2, height: 2)))
        #expect(isClose(bounds("M0 0A0 1 0 012 0"), CGRect(x: 0, y: 0, width: 2, height: 0)), "no radius is a line")
    }

    @Test func theLastTransformAppliesFirst() {
        let about = SVGScanner.transform("translate(24,24) scale(2) translate(-24,-24)")
        #expect(about.map { CGPoint(x: 25, y: 24).applying($0) } == CGPoint(x: 26, y: 24))
        #expect(SVGScanner.transform("matrix(1 2 3 4 5 6)") == CGAffineTransform(a: 1, b: 2, c: 3, d: 4, tx: 5, ty: 6))
        let turned = SVGScanner.transform("rotate(90 1 1)").map { CGPoint(x: 2, y: 1).applying($0) } ?? .zero
        #expect(abs(turned.x - 1) < 0.001 && abs(turned.y - 2) < 0.001)
    }

    @Test func aLogoIsFetchedOnceForEverySizeAndAskedAgainAfterAFailure() async throws {
        let requests = CatalogRequestCount()
        let isDown = Flag()
        isDown.value = true
        let api = StubbedAPI { _ in
            requests.add()
            let body = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 4 4"><path d="M0 0H4V4Z"/></svg>"#
            return StubRegistry.Reply(status: isDown.value ? 503 : 200, body: Data(body.utf8))
        }
        let url = try #require(URL(string: "https://\(api.host)/logo.svg"))
        #expect(await LogoImage.load(url, side: 20, session: api.session) == nil)
        isDown.value = false
        #expect(await LogoImage.load(url, side: 20, session: api.session)?.size.width == 20)
        #expect(await LogoImage.load(url, side: 30, session: api.session)?.size.width == 30)
        #expect(LogoImage.drawn(url, side: 20) != nil && LogoImage.drawn(url, side: 30) != nil)
        #expect(requests.value == 2)
    }
}
