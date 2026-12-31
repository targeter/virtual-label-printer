import Foundation

struct PrinterStatus {
    enum Media {
        case ready
        case paperOut
        case waitingForFeed
    }

    enum Action {
        case simulatePaperOut
        case refill
        case feed
        case setPaused(Bool)
        case setCoverOpen(Bool)
        case setUnreachable(Bool)
    }

    private(set) var media: Media = .ready
    private(set) var isManuallyPaused = false
    private(set) var isCoverOpen = false
    private(set) var isUnreachable = false

    var isPaused: Bool { isManuallyPaused || media == .waitingForFeed }
    var canPrint: Bool { media == .ready && !isManuallyPaused && !isCoverOpen }

    mutating func apply(_ action: Action) {
        switch action {
        case .simulatePaperOut where media == .ready: media = .paperOut
        case .refill where media == .paperOut: media = .waitingForFeed
        case .feed where media == .waitingForFeed: media = .ready
        case .setPaused(let value): isManuallyPaused = value
        case .setCoverOpen(let value): isCoverOpen = value
        case .setUnreachable(let value): isUnreachable = value
        default: break
        }
    }
}

final class PrinterSpool {
    private struct Job {
        let printer: ServerPrinter
        let zpl: String
    }

    private struct PrinterState {
        var status = PrinterStatus()
        var waitingJobs: [Job] = []
        var activeJobID: UUID?
        var readBuffer = ""
        var printSettings = PrinterPrintSettings()
    }

    private let condition = NSCondition()
    private static let readTimeout: TimeInterval = 0.5
    private let printLabel: (ServerPrinter, PrintJob) async -> Void
    private let storage: UserDefaults?
    private static let settingsKey = "emulator.printer-print-settings"
    private static let jobNumberKey = "emulator.print-job-number"
    private var nextJobNumber: Int
    private var states: [UUID: PrinterState] = [:]

    init(printLabel: @escaping (ServerPrinter, String) async -> Void) {
        self.storage = nil
        self.nextJobNumber = 0
        self.printLabel = { printer, job in await printLabel(printer, job.original) }
    }

    init(storage: UserDefaults, printJob: @escaping (ServerPrinter, PrintJob) async -> Void) {
        self.storage = storage
        self.nextJobNumber = storage.integer(forKey: Self.jobNumberKey)
        self.printLabel = printJob
    }

    func configure(printers: [ServerPrinter]) {
        condition.withLock {
            let ids = Set(printers.map(\.id))
            states = states.filter { ids.contains($0.key) }
            let stored: [UUID: StoredPrintSettings] = storage?.data(forKey: Self.settingsKey)
                .flatMap { try? JSONDecoder().decode([UUID: StoredPrintSettings].self, from: $0) } ?? [:]
            for id in ids where states[id] == nil {
                var state = PrinterState()
                state.printSettings = PrinterPrintSettings(stored: stored[id] ?? StoredPrintSettings())
                states[id] = state
            }
            if stored.keys.contains(where: { !ids.contains($0) }) { persistSettings() }
            condition.broadcast()
        }
    }

    func status(for id: UUID) -> PrinterStatus {
        condition.withLock { states[id]?.status ?? PrinterStatus() }
    }

    func apply(_ action: PrinterStatus.Action, to id: UUID) {
        condition.withLock {
            guard var state = states[id] else { return }
            state.status.apply(action)
            if state.status.isUnreachable {
                state.readBuffer = ""
            }
            states[id] = state
            startNextJob(for: id)
            condition.broadcast()
        }
    }

    func printSettings(for id: UUID) -> PrinterPrintSettings {
        condition.withLock { states[id]?.printSettings ?? PrinterPrintSettings() }
    }

    func setPrintDefault(_ value: Double, for setting: PrintSetting, printer id: UUID) {
        condition.withLock {
            states[id]?.printSettings.setDefault(value, for: setting)
            persistSettings()
        }
    }

    func restorePrintSettings(for id: UUID, clearSaved: Bool = false) {
        condition.withLock {
            if clearSaved {
                states[id]?.printSettings.clearSaved()
                persistSettings()
            } else {
                states[id]?.printSettings.restore()
            }
        }
    }

    // Called with the condition locked, alongside state changes.
    private func persistSettings() {
        guard let storage,
              let data = try? JSONEncoder().encode(states.mapValues { $0.printSettings.stored }) else { return }
        storage.set(data, forKey: Self.settingsKey)
    }

    // A disconnected transport fails before it can accept any printer data.
    func write(_ zpl: String, to printer: ServerPrinter) -> Bool {
        condition.withLock {
            guard var state = states[printer.id], !state.status.isUnreachable else { return false }

            let command = zpl.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let response: String
            switch command {
            case "~HS":
                response = hostStatus(for: printer, state: state)
            case "~HQES":
                response = errorStatus(for: state.status)
            case "~PP":
                state.status.apply(.setPaused(true))
                response = ""
            case "~PS":
                state.status.apply(.setPaused(false))
                response = ""
            default:
                if PrintJob.canProcess(zpl) {
                    state.waitingJobs.append(Job(printer: printer, zpl: zpl))
                }
                response = ""
            }
            state.readBuffer += response
            states[printer.id] = state
            if !response.isEmpty {
                condition.broadcast()
            }
            startNextJob(for: printer.id)
            return true
        }
    }

    // nil represents a connection failure. An empty string represents a read timeout.
    func read(from id: UUID) -> String? {
        condition.withLock {
            let deadline = Date().addingTimeInterval(Self.readTimeout)
            while let state = states[id], !state.status.isUnreachable {
                if !state.readBuffer.isEmpty {
                    states[id]?.readBuffer = ""
                    return state.readBuffer
                }
                guard condition.wait(until: deadline) else {
                    return states[id]?.status.isUnreachable == false ? "" : nil
                }
            }
            return nil
        }
    }

    private func hostStatus(for printer: ServerPrinter, state: PrinterState) -> String {
        // Zebra does not respond to ~HS while it is out of media or the head is open.
        guard state.status.media != .paperOut, !state.status.isCoverOpen else { return "" }
        let paused = state.status.isPaused ? 1 : 0
        let labelLength = String(format: "%04d", printer.labelLengthDots)
        let waitingCount = String(format: "%03d", min(state.waitingJobs.count, 999))
        let lines = [
            "000,0,\(paused),\(labelLength),\(waitingCount),0,0,0,000,0,0,0",
            "000,0,0,0,1,2,0,0,00000000,1,000",
            "0000,0"
        ]
        return lines.map { "\u{02}\($0)\u{03}\r\n" }.joined()
    }

    private func errorStatus(for status: PrinterStatus) -> String {
        // ~HQES group 1 uses separate bits for pause, head open and media out.
        var errors: UInt32 = 0
        if status.isPaused { errors |= 0x00010000 }
        if status.isCoverOpen { errors |= 0x00000004 }
        if status.media == .paperOut { errors |= 0x00000001 }
        let flag = errors == 0 ? 0 : 1
        let group = String(format: "%08X", errors)
        return "\u{02}PRINTER STATUS\r\nERRORS:        \(flag) 00000000 \(group)\r\nWARNINGS:      0 00000000 00000000\u{03}"
    }

    // Called with the condition locked. One worker per printer preserves acceptance order.
    // Mechanical faults and pause stop the next job, while network loss affects transport only.
    private func startNextJob(for id: UUID) {
        guard var state = states[id], state.status.canPrint,
              state.activeJobID == nil, !state.waitingJobs.isEmpty else { return }

        let job = state.waitingJobs.removeFirst()
        let jobID = UUID()
        state.activeJobID = jobID
        nextJobNumber += 1
        storage?.set(nextJobNumber, forKey: Self.jobNumberKey)
        let interpreted = PrintJob.interpret(job.zpl, number: nextJobNumber, settings: &state.printSettings)
        states[id] = state
        if interpreted.didSave { persistSettings() }
        Task.detached(priority: .userInitiated) { [weak self, printLabel] in
            await printLabel(job.printer, interpreted)
            guard let self else { return }
            self.condition.withLock {
                guard self.states[id]?.activeJobID == jobID else { return }
                self.states[id]?.activeJobID = nil
                self.startNextJob(for: id)
            }
        }
    }
}
