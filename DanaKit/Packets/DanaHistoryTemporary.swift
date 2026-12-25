import Foundation

class DanaHistoryTemporary: HistoryPacket, DanaKitBasePacket {
    let name = "Review_TemporaryBasal"
    let opCode = DanaPacketType.OPCODE_REVIEW__TEMPORARY
    /// The pump sends a day of records before it is done, which can take longer than the default
    let responseTimeout: TimeInterval? = .seconds(21)

    func generate() throws -> Data {
        generatePacketHistoryData()
    }

    func parse(data: Data, usingUtc: Bool?) -> any DanaParsePacketProtocol {
        super.parse(data: data, usingUtc: usingUtc)
    }
}
