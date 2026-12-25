#if DEBUG
import CoreBluetooth
@testable import DanaKit
import Foundation
import LoopKit
import Testing

/// All records are made up
struct DebugHistoryTests {
    /// Unknown code 0x08 at 11:00:05 UTC on 2023-12-05
    private let unknownRecord = Data([0xB2, 0x17, 0x08, 23, 12, 5, 11, 0, 5, 0x4F, 0x12, 0x34])
    private let bolusRecord = Data([0xB2, 0x17, 0x02, 23, 12, 5, 11, 30, 0, 0x80, 0x00, 0x96])
    private let recordDate = Date(timeIntervalSince1970: 1_701_774_005)

    private func makePumpManager(_ bluetooth: FakeBluetoothManager) -> DanaKitPumpManager {
        var state = DanaKitPumpManagerState()
        state.hwModel = 0x09 // Dana-i, which keeps its history in UTC

        let pumpManager = DanaKitPumpManager(state: state)
        pumpManager.delegateQueue = DispatchQueue(label: "DebugHistoryTests")
        pumpManager.bluetooth = bluetooth
        return pumpManager
    }

    private func read(_ pumpManager: DanaKitPumpManager) async -> DebugHistoryResult {
        await withCheckedContinuation { continuation in
            pumpManager.debugReadTempBasalHistory { continuation.resume(returning: $0) }
        }
    }

    @Test func unknownRecordKeepsItsCodeAndBytes() async throws {
        let result = await read(makePumpManager(FakeBluetoothManager(history: [unknownRecord, bolusRecord])))

        #expect(result.errors.isEmpty)
        #expect(result.records.map(\.code) == [0x08, 0x02])

        let record = try #require(result.records.first)
        #expect(record.bytes == Data([0x08, 23, 12, 5, 11, 0, 5, 0x4F, 0x12, 0x34]))
        #expect(record.date == recordDate)
        #expect(record.param8 == 0x4F)
        #expect(record.value == 0x1234)
        #expect(result.text.contains("code: 0x08, raw: 08 17 0C 05 0B 00 05 4F 12 34"))
        #expect(result.text.contains("byte 7: 0x4F (79), value: 0x1234 (4660)"))
    }

    @Test func incompleteRecordIsShownRaw() async {
        let result = await read(makePumpManager(FakeBluetoothManager(history: [Data([0xB2, 0x17, 0x08])])))

        #expect(result.records.map(\.text) == ["Incomplete record, raw: 08"])
    }

    @Test func onlyReadsAndLeavesTheSyncDateAlone() async {
        let bluetooth = FakeBluetoothManager(history: [unknownRecord])
        let pumpManager = makePumpManager(bluetooth)
        let syncDate = pumpManager.state.lastStatusPumpDateTime

        _ = await read(pumpManager)

        #expect(bluetooth.sent == ["mode 1", "temp history", "mode 0"])
        #expect(pumpManager.state.lastStatusPumpDateTime == syncDate)
    }

    @Test(arguments: ["mode 1", "temp history"]) func uploadModeIsTurnedOffAfterAnError(failing: String) async {
        let bluetooth = FakeBluetoothManager(history: [unknownRecord], failing: [failing])
        let result = await read(makePumpManager(bluetooth))

        #expect(result.errors.count == 1)
        #expect(bluetooth.sent.last == "mode 0")
    }

    @Test func failureToTurnUploadModeOffIsRetriedAndReported() async {
        let bluetooth = FakeBluetoothManager(history: [unknownRecord], failing: ["mode 0"])
        let result = await read(makePumpManager(bluetooth))

        #expect(bluetooth.sent == ["mode 1", "temp history", "mode 0", "mode 0"])
        #expect(result.records.count == 1)
        #expect(result.errors == ["Could not confirm that history upload mode is off"])
    }

    @Test func bothErrorsAreReportedWhenReadingAndTurningOffFail() async {
        let bluetooth = FakeBluetoothManager(history: [], failing: ["temp history", "mode 0"])
        let result = await read(makePumpManager(bluetooth))

        #expect(result.errors.count == 2)
    }

    @Test func nothingIsSentDuringABolus() async {
        let bluetooth = FakeBluetoothManager(history: [unknownRecord])
        let pumpManager = makePumpManager(bluetooth)
        pumpManager.state.bolusState = .inProgress

        let result = await read(pumpManager)

        #expect(result.errors.count == 1)
        #expect(bluetooth.sent.isEmpty)
    }

    @Test func onlyTheTempBasalHistoryOverridesTheTimeout() {
        let options = PacketHistoryBase(from: nil, usingUtc: true)

        #expect(DanaHistoryTemporary(options: options).responseTimeout == 21)
        #expect((DanaHistoryAll(options: options) as DanaKitBasePacket).responseTimeout == nil)
    }
}

/// Answers a temp basal history request with fixed records, and keeps track of what was sent
private class FakeBluetoothManager: NSObject, BluetoothManager {
    private let history: [Data]
    private let failing: Set<String>
    private(set) var sent: [String] = []

    init(history: [Data], failing: Set<String> = []) {
        self.history = history
        self.failing = failing
    }

    var peripheral: CBPeripheral?
    var peripheralManager: PeripheralManager?
    let log = DanaLogger(category: "FakeBluetoothManager")
    var manager: CBCentralManager!
    let managerQueue = DispatchQueue(label: "FakeBluetoothManager")
    weak var pumpManager: DanaKitPumpManager?
    let isConnected = false
    var autoConnectUUID: String?
    var scanTimeout: DispatchWorkItem?
    var connectionCompletion: ((ConnectionResult) -> Void)?
    var devices: [DanaPumpScan] = []

    func writeMessage(_ packet: DanaKitBasePacket) throws -> (any DanaParsePacketProtocol) {
        let name: String
        switch packet {
        case is DanaGeneralSetHistoryUploadMode:
            name = "mode \(try packet.generate()[0])"
        case is DanaHistoryTemporary:
            name = "temp history"
        default:
            name = packet.name
        }

        sent.append(name)
        if failing.contains(name) {
            throw NSError(domain: "Timeout has been hit...", code: 0)
        }

        guard packet is DanaHistoryTemporary else {
            return DanaParsePacket<Data>(success: true, rawData: Data(), data: nil)
        }

        let items = history.flatMap { packet.parse(data: $0, usingUtc: true).data as? [HistoryItem] ?? [] }
        return DanaParsePacket<[HistoryItem]>(success: true, rawData: Data(), data: items)
    }

    func disconnect(_: CBPeripheral, force _: Bool) {}
    func ensureConnected(_ completion: @escaping (ConnectionResult) -> Void, _: String) { completion(.success) }
    func centralManagerDidUpdateState(_: CBCentralManager) {}
}
#endif
