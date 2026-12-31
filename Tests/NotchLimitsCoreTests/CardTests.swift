import XCTest
@testable import NotchLimitsCore

final class CardTests: XCTestCase {
    private func line(_ id: String = "demo", items: String = "[]", tone: String = "ok") -> Data {
        Data(#"{"card":{"id":"\#(id)","title":"Demo","icon":"star","status":"Fine","tone":"\#(tone)","items":\#(items)}}"#.utf8)
    }

    private func error(_ reply: CardReply) -> String? {
        if case .error(let message) = reply { message } else { nil }
    }

    func testCardIsShownAndUpdated() {
        var registry = CardRegistry()
        XCTAssertEqual(registry.receive(line(), from: 1), .shown)
        XCTAssertEqual(registry.receive(line(tone: "alert"), from: 1), .shown)
        XCTAssertEqual(registry.cards.map(\.tone), [.alert])
    }

    func testBadInputIsRefusedAndNotShown() {
        var registry = CardRegistry()
        XCTAssertEqual(error(registry.receive(Data("{oops".utf8), from: 1)), "not a card: invalid JSON")
        XCTAssertEqual(error(registry.receive(Data(#"{"card":{"id":"x"}}"#.utf8), from: 1)), "not a card: card.title is missing")
        XCTAssertEqual(error(registry.receive(line(items: #"[{"type":"video"}]"#), from: 1)),
                       "not a card: card.items.[0].type is wrong")
        XCTAssertTrue(registry.cards.isEmpty)
    }

    func testBadUpdateTakesTheCardAway() {
        var registry = CardRegistry()
        XCTAssertEqual(registry.receive(line(), from: 1), .shown)
        XCTAssertNotNil(error(registry.receive(line(items: #"[{"type":"button","label":"No id"}]"#), from: 1)))
        XCTAssertTrue(registry.cards.isEmpty)
    }

    func testItemRules() {
        var registry = CardRegistry()
        let twice = #"[{"type":"button","id":"a","label":"A"},{"type":"menu","items":[{"type":"button","id":"a","label":"A"}]}]"#
        XCTAssertEqual(error(registry.receive(line(items: twice), from: 1)), #"item id "a" is used twice"#)
        let slider = #"[{"type":"slider","id":"v","label":"V","value":1,"min":2,"max":2}]"#
        XCTAssertNotNil(error(registry.receive(line(items: slider), from: 1)))
        XCTAssertNotNil(error(registry.receive(line(items: #"[{"type":"toggle","id":"t","label":"T"}]"#), from: 1)))
        XCTAssertNotNil(error(registry.receive(line(items: #"[{"type":"menu"}]"#), from: 1)))
    }

    func testControlsThePanelCannotDrawAreRefused() {
        let go = #"{"type":"button","id":"go","label":"Go"}"#
        let slider = #"{"type":"slider","id":"g","label":"Gain","value":1,"min":0,"max":2}"#
        let refused = [
            #"[{"type":"menu","items":[]},{"type":"menu","label":"Controls","items":[\#(go)]}]"#: "a second menu needs a detail",
            #"[{"type":"menu","items":[\#(slider)]}]"#: "a slider cannot be in a menu",
            #"[{"type":"menu","detail":"Mon","label":"Row","items":[{"type":"menu","label":"Sub","items":[\#(slider)]}]}]"#: "a slider cannot be in a menu",
            #"[{"type":"menu","items":[{"type":"menu","items":[\#(go)]}]}]"#: "a menu in a menu needs a label",
        ]
        for (items, message) in refused {
            var registry = CardRegistry()
            XCTAssertEqual(error(registry.receive(line(items: items), from: 1)), message)
            XCTAssertEqual(registry.receive(line(), from: 1), .shown)
            XCTAssertEqual(error(registry.receive(line(items: items), from: 1)), message)
            XCTAssertTrue(registry.cards.isEmpty)
        }
    }

    func testMenuRowsAndSubmenusAreShown() {
        var registry = CardRegistry()
        let items = #"[{"type":"menu","detail":"Mon","label":"A","items":[]},{"type":"menu","detail":"Tue","label":"B","items":[]},{"type":"menu","items":[{"type":"menu","label":"Sub","items":[]},{"type":"menu","label":"Sub 2","items":[]}]}]"#
        XCTAssertEqual(registry.receive(line(items: items), from: 1), .shown)
    }

    func testTakenIdIsRefusedUntilItsOwnerLeaves() {
        var registry = CardRegistry()
        XCTAssertEqual(registry.receive(line(), from: 1), .shown)
        XCTAssertNotNil(error(registry.receive(line(), from: 2)))
        XCTAssertEqual(registry.owner(of: "demo"), 1)
        XCTAssertEqual(registry.cards.count, 1)

        registry.disconnect(2)
        XCTAssertEqual(registry.owner(of: "demo"), 1)
        registry.disconnect(1)
        XCTAssertTrue(registry.cards.isEmpty)
        XCTAssertEqual(registry.receive(line(), from: 2), .shown)
        XCTAssertEqual(registry.owner(of: "demo"), 2)
    }

    func testCardsKeepOneOrder() {
        var registry = CardRegistry()
        _ = registry.receive(line("meet"), from: 1)
        _ = registry.receive(line("hush"), from: 2)
        XCTAssertEqual(registry.cards.map(\.id), ["hush", "meet"])
    }

    func testStripHasOnlyButtons() {
        var registry = CardRegistry()
        _ = registry.receive(line("a", items: #"[{"type":"button","id":"x","label":"X"}]"#), from: 1)
        _ = registry.receive(line("b", items: #"[{"type":"button","id":"x","label":"X"},{"type":"menu","items":[]}]"#), from: 2)
        XCTAssertEqual(registry.cards.map(\.isStrip), [true, false])
    }

    private func oneLine(_ items: String) -> Data {
        Data(#"{"card":{"id":"l","title":"L","icon":"star","status":"","tone":"ok","line":true,"items":\#(items)}}"#.utf8)
    }

    func testALineCardHoldsMenus() {
        var registry = CardRegistry()
        let items = #"[{"type":"button","id":"x","label":"X"},{"type":"menu","label":"Voice","items":[]},{"type":"menu","label":"Mode","items":[]},{"type":"menu","items":[]}]"#
        XCTAssertEqual(registry.receive(oneLine(items), from: 1), .shown)
        XCTAssertEqual(registry.cards.map(\.isStrip), [true])
    }

    func testALineCardRefusesWhatDoesNotFit() {
        let refused = [
            #"[{"type":"toggle","id":"t","label":"T","on":true}]"#: "a line has room only for buttons and menus without a detail",
            #"[{"type":"button","id":"b","label":"B","detail":"Mon"}]"#: "a line has room only for buttons and menus without a detail",
            #"[{"type":"menu","items":[]},{"type":"menu","items":[]}]"#: "a second menu in a line needs a label",
        ]
        for (items, message) in refused {
            var registry = CardRegistry()
            XCTAssertEqual(error(registry.receive(oneLine(items), from: 1)), message)
            XCTAssertTrue(registry.cards.isEmpty)
        }
    }

    func testReplyLines() {
        XCTAssertEqual(String(decoding: CardReply.shown.line, as: UTF8.self), "{\"type\":\"shown\"}\n")
        XCTAssertEqual(String(decoding: CardReply.action(item: "on", value: .bool(true)).line, as: UTF8.self),
                       "{\"item\":\"on\",\"type\":\"action\",\"value\":true}\n")
        XCTAssertEqual(String(decoding: CardReply.action(item: "go", value: nil).line, as: UTF8.self),
                       "{\"item\":\"go\",\"type\":\"action\"}\n")
    }
}
