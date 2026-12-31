import Foundation

/// A card another program shows in the panel. The wire format is described in docs/api.md.
public struct Card: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    /// SF Symbol name, or any short text such as an emoji.
    public let icon: String
    public let status: String
    public let tone: Tone
    public let items: [Item]
    /// Asks for one narrow line, menus included. A card with only buttons is one anyway.
    public var line: Bool?

    public enum Tone: String, Codable, Sendable { case idle, ok, warn, alert }

    public struct Item: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case text, toggle, slider, button, menu, divider }

        public let type: Kind
        /// What `action` carries back. Required for toggle, slider and button.
        public var id: String?
        public var label: String?
        /// Buttons and menus with a detail are drawn as list rows, the detail in front.
        public var detail: String?
        public var primary: Bool?
        public var disabled: Bool?
        /// Drawn faded, still works.
        public var dim: Bool?
        public var on: Bool?
        public var value: Double?
        public var min: Double?
        public var max: Double?
        public var step: Double?
        /// The slider's value as text, e.g. "89%".
        public var text: String?
        public var items: [Item]?
    }

    /// Drawn as one narrow line across the panel.
    public var isStrip: Bool {
        line == true || !items.isEmpty && items.allSatisfy { $0.type == .button && $0.detail == nil }
    }

    func validate() throws {
        guard !id.isEmpty else { throw CardError("card.id is empty") }
        guard !title.isEmpty else { throw CardError("card.title is empty") }
        var seen = Set<String>()
        if line == true { try validateLine() }
        try Self.validate(items, inMenu: false, inLine: line == true, seen: &seen)
    }

    private func validateLine() throws {
        guard items.allSatisfy({ ($0.type == .button || $0.type == .menu) && $0.detail == nil }) else {
            throw CardError("a line has room only for buttons and menus without a detail")
        }
        if items.filter({ $0.type == .menu && $0.label == nil }).count > 1 {
            throw CardError("a second menu in a line needs a label")
        }
    }

    /// Also refuses what the panel would not draw: `shown` promises that every control can be reached.
    private static func validate(_ items: [Item], inMenu: Bool, inLine: Bool = false, seen: inout Set<String>) throws {
        if !inMenu, !inLine, items.filter({ $0.type == .menu && $0.detail == nil }).count > 1 {
            throw CardError("a second menu needs a detail")
        }
        for item in items {
            switch item.type {
            case .divider:
                continue
            case .toggle, .slider, .button:
                guard let id = item.id, !id.isEmpty else { throw CardError("\(item.type.rawValue) needs an id") }
                guard seen.insert(id).inserted else { throw CardError("item id \"\(id)\" is used twice") }
            case .text, .menu:
                break
            }
            if item.type != .menu, item.label == nil { throw CardError("\(item.type.rawValue) needs a label") }
            if item.type == .toggle, item.on == nil { throw CardError("toggle needs \"on\"") }
            if item.type == .slider {
                if inMenu { throw CardError("a slider cannot be in a menu") }
                guard item.value != nil, let low = item.min, let high = item.max, low < high, (item.step ?? 1) > 0 else {
                    throw CardError("slider needs value, min < max and a positive step")
                }
            }
            if item.type == .menu {
                if inMenu, item.label == nil { throw CardError("a menu in a menu needs a label") }
                guard let children = item.items else { throw CardError("menu needs items") }
                try validate(children, inMenu: true, seen: &seen)
            }
        }
    }
}

public struct CardError: Error, Equatable {
    public let message: String
    init(_ message: String) { self.message = message }
}

public enum CardReply: Equatable, Sendable {
    case shown
    case error(String)
    case action(item: String, value: ActionValue?)

    /// One JSON object and a newline.
    public var line: Data {
        var object: [String: Any]
        switch self {
        case .shown: object = ["type": "shown"]
        case .error(let message): object = ["type": "error", "message": message]
        case .action(let item, let value):
            object = ["type": "action", "item": item]
            switch value {
            case .bool(let on): object["value"] = on
            case .number(let number): object["value"] = number
            case nil: break
            }
        }
        var data = (try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys)) ?? Data()
        data.append(0x0A)
        return data
    }
}

public enum ActionValue: Equatable, Sendable {
    case bool(Bool)
    case number(Double)
}

/// Which connection shows which card. A connection has one card; an id belongs
/// to the connection that took it first, until that one closes.
public struct CardRegistry {
    public typealias Connection = Int

    private var byConnection: [Connection: Card] = [:]

    public init() {}

    public var cards: [Card] { byConnection.values.sorted { $0.id < $1.id } }

    public func owner(of id: Card.ID) -> Connection? {
        byConnection.first { $0.value.id == id }?.key
    }

    private struct Message: Decodable { let card: Card }

    public mutating func receive(_ line: Data, from connection: Connection) -> CardReply {
        do {
            let card = try JSONDecoder().decode(Message.self, from: line).card
            try card.validate()
            if let owner = owner(of: card.id), owner != connection {
                return .error("card id \"\(card.id)\" is taken by another program")
            }
            if byConnection[connection] != card { byConnection[connection] = card }
            return .shown
        } catch let error as CardError {
            byConnection[connection] = nil
            return .error(error.message)
        } catch {
            byConnection[connection] = nil
            return .error("not a card: \(Self.describe(error))")
        }
    }

    public mutating func disconnect(_ connection: Connection) {
        byConnection[connection] = nil
    }

    private static func describe(_ error: Error) -> String {
        guard let error = error as? DecodingError else { return "\(error)" }
        let context: DecodingError.Context
        switch error {
        case .keyNotFound(let key, let c): return "\(path(c.codingPath + [key])) is missing"
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c): context = c
        @unknown default: return "\(error)"
        }
        return context.codingPath.isEmpty ? "invalid JSON" : "\(path(context.codingPath)) is wrong"
    }

    private static func path(_ keys: [CodingKey]) -> String {
        keys.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }
}
