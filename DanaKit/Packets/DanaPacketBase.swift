import Foundation

protocol DanaKitBasePacket {
    var name: String { get }
    var opCode: UInt8 { get }
    /// Overrides how long to wait for the response. Nil uses the default
    var responseTimeout: TimeInterval? { get }

    func generate() throws -> Data
    func parse(data: Data, usingUtc: Bool?) -> any DanaParsePacketProtocol
}

extension DanaKitBasePacket {
    var responseTimeout: TimeInterval? { nil }
}

protocol DanaParsePacketProtocol: Codable {
    var success: Bool { get }
    var command: UInt16? { get set }
    var opCode: UInt8? { get set }
    var notifyType: UInt16? { get set }
    associatedtype PayloadType
    var rawData: Data { get }
    var data: PayloadType? { get }
}

struct DanaParsePacket<T: Codable>: DanaParsePacketProtocol {
    let success: Bool
    var command: UInt16? = nil
    var opCode: UInt8? = nil
    var notifyType: UInt16? = nil
    let rawData: Data
    let data: T?
}

let TypeIndex = 0
let OpCodeIndex = 1
let DataStart = 2
