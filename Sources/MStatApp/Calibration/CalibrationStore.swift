import Foundation
import MStatLayout

/// Saved calibrations (~/Library/Application Support/mStat/calibrations.json).
@MainActor
final class CalibrationStore: ObservableObject {
    @Published private(set) var history: CalibrationHistory

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("mStat/calibrations.json")
    }

    init() {
        history = CalibrationHistory.load(from: Self.fileURL)
    }

    func add(_ record: CalibrationRecord) {
        history.records.append(record)
        try? history.save(to: Self.fileURL)
    }

    func remove(_ id: UUID) {
        history.records.removeAll { $0.id == id }
        try? history.save(to: Self.fileURL)
    }

    /// Wear of `record` versus the first calibration, nil for the first one itself.
    func wear(of record: CalibrationRecord) -> CalibrationAnalysis.WearReport? {
        guard let reference = history.reference, reference.id != record.id else { return nil }
        return CalibrationAnalysis.wear(current: record, reference: reference)
    }
}
