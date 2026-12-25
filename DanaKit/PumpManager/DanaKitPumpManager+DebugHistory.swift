#if DEBUG
import Foundation
import LoopKit

/// A history record as the pump sent it. Nothing is interpreted, so records with an unknown code stay visible
struct DebugHistoryRecord {
    /// Code(1) + date and time(6) + param8(1) + value(2). Shorter when the pump sends something unexpected
    let bytes: Data
    private let usingUtc: Bool

    init(item: HistoryItem, usingUtc: Bool) {
        // HistoryItem.code is 0 for every unknown code, so only the raw data tells which one it was
        bytes = Data(item.raw.dropFirst(DataStart))
        self.usingUtc = usingUtc
    }

    private var isComplete: Bool {
        bytes.count >= 10
    }

    var code: UInt8? {
        bytes.first
    }

    var date: Date? {
        isComplete ? bytes.date(at: 1, usingUtc) : nil
    }

    var param8: UInt8? {
        isComplete ? bytes[7] : nil
    }

    var value: UInt16? {
        isComplete ? UInt16(bytes[8]) << 8 + UInt16(bytes[9]) : nil
    }

    var text: String {
        let raw = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        guard let code, let date, let param8, let value else {
            return "Incomplete record, raw: \(raw)"
        }

        return [
            String(format: "code: 0x%02X", code),
            "raw: \(raw)",
            "date: \(Self.dateFormatter.string(from: date))",
            String(format: "byte 7: 0x%02X (%d)", param8, Int(param8)),
            String(format: "value: 0x%04X (%d)", value, Int(value))
        ].joined(separator: ", ")
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return formatter
    }()
}

struct DebugHistoryResult {
    var records: [DebugHistoryRecord] = []
    var errors: [String] = []

    var text: String {
        (errors.map { "ERROR: \($0)" } + ["\(records.count) record(s)"] + records.map(\.text)).joined(separator: "\n\n")
    }
}

extension DanaKitPumpManager {
    /// Reads the temp basal history of the last day, to find out what the pump stores in it.
    /// Read only: it reports no pump events and leaves `lastStatusPumpDateTime` alone.
    func debugReadTempBasalHistory(_ completion: @escaping (DebugHistoryResult) -> Void) {
        // Same queue as syncPump, so a normal sync waits for this instead of failing halfway
        delegateQueue.async {
            // Connecting resets the bolus state, and disconnecting reports a pending bolus as done
            guard self.state.bolusState == .noBolus, self.state.bolusDose == nil else {
                completion(self.logDebugHistory(DebugHistoryResult(errors: ["A bolus is running or not synced yet"])))
                return
            }

            self.bluetooth.ensureConnected { result in
                guard case .success = result else {
                    completion(self.logDebugHistory(DebugHistoryResult(errors: ["Could not connect: \(result)"])))
                    return
                }

                let history = self.fetchDebugTempBasalHistory(from: Date.now.addingTimeInterval(-.days(1)))
                self.disconnect()
                completion(self.logDebugHistory(history))
            }
        }
    }

    private func fetchDebugTempBasalHistory(from date: Date) -> DebugHistoryResult {
        var history = DebugHistoryResult()

        do {
            history.records = try requestDebugTempBasalHistory(from: date)
        } catch {
            history.errors.append("Reading failed: \(error)")
        }

        // Always, also when turning it on failed: the pump may have done it without us getting the response
        if !turnOffDebugHistoryUploadMode() {
            history.errors.append("Could not confirm that history upload mode is off")
        }

        return history
    }

    private func requestDebugTempBasalHistory(from date: Date) throws -> [DebugHistoryRecord] {
        let uploadModeOn = DanaGeneralSetHistoryUploadMode(options: PacketGeneralSetHistoryUploadMode(mode: 1))
        guard try bluetooth.writeMessage(uploadModeOn).success else {
            throw NSError(domain: "Pump refused to turn history upload mode on", code: 0)
        }

        let usingUtc = state.usingUtc
        let packet = DanaHistoryTemporary(options: PacketHistoryBase(from: date, usingUtc: usingUtc))
        guard let items = try bluetooth.writeMessage(packet).data as? [HistoryItem] else {
            throw NSError(domain: "Unexpected response to the temp basal history request", code: 0)
        }

        return items.map { DebugHistoryRecord(item: $0, usingUtc: usingUtc) }
    }

    private func turnOffDebugHistoryUploadMode() -> Bool {
        let uploadModeOff = DanaGeneralSetHistoryUploadMode(options: PacketGeneralSetHistoryUploadMode(mode: 0))

        // One retry, since a response can get lost
        for _ in 0 ..< 2 {
            if let result = try? bluetooth.writeMessage(uploadModeOff), result.success {
                return true
            }
        }

        return false
    }

    private func logDebugHistory(_ history: DebugHistoryResult) -> DebugHistoryResult {
        history.errors.forEach { log.error("Temp basal history: \($0)") }
        log.info("Temp basal history: \(history.records.count) record(s)")
        history.records.forEach { log.info("Temp basal history: \($0.text)") }
        return history
    }
}
#endif
