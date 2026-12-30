import Foundation

enum PrinterMediaState {
    case ready
    case paperOut
    case waitingForFeed

    enum Action {
        case simulatePaperOut
        case refill
        case feed
    }

    mutating func apply(_ action: Action) {
        switch (self, action) {
        case (.ready, .simulatePaperOut): self = .paperOut
        case (.paperOut, .refill): self = .waitingForFeed
        case (.waitingForFeed, .feed): self = .ready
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
        var media: PrinterMediaState = .ready
        var waitingJobs: [Job] = []
        var activeJobID: UUID?
        var readBuffer = ""
    }

    private let queue = DispatchQueue(label: "PrinterSpool")
    private let printLabel: (ServerPrinter, String) async -> Void
    private var states: [UUID: PrinterState] = [:]

    init(printLabel: @escaping (ServerPrinter, String) async -> Void) {
        self.printLabel = printLabel
    }

    func configure(printers: [ServerPrinter]) {
        queue.sync {
            let ids = Set(printers.map(\.id))
            states = states.filter { ids.contains($0.key) }
            for id in ids where states[id] == nil {
                states[id] = PrinterState()
            }
        }
    }

    @discardableResult
    func apply(_ action: PrinterMediaState.Action, to id: UUID) -> PrinterMediaState? {
        queue.sync {
            guard var state = states[id] else { return nil }
            state.media.apply(action)
            states[id] = state
            startNextJob(for: id)
            return state.media
        }
    }

    func submit(_ zpl: String, to printer: ServerPrinter) {
        queue.sync {
            guard states[printer.id] != nil else { return }
            states[printer.id]?.waitingJobs.append(Job(printer: printer, zpl: zpl))
            startNextJob(for: printer.id)
        }
    }

    func requestHostStatus(for printer: ServerPrinter) {
        queue.sync {
            guard let state = states[printer.id] else { return }
            let paperOut = state.media == .paperOut ? 1 : 0
            let paused = state.media == .ready ? 0 : 1
            let labelLength = String(format: "%04d", printer.labelLengthDots)
            let waitingCount = String(format: "%03d", min(state.waitingJobs.count, 999))

            // Zebra ~HS uses three STX/ETX-framed lines. Include the paper flag
            // during a fault so Browser Print clients can distinguish it from a timeout.
            let lines = [
                "000,\(paperOut),\(paused),\(labelLength),\(waitingCount),0,0,0,000,0,0,0",
                "000,0,0,0,1,2,0,0,00000000,1,000",
                "0000,0"
            ]
            states[printer.id]?.readBuffer += lines.map { "\u{02}\($0)\u{03}\r\n" }.joined()
        }
    }

    func read(from id: UUID) -> String {
        queue.sync {
            let response = states[id]?.readBuffer ?? ""
            states[id]?.readBuffer = ""
            return response
        }
    }

    // Called on queue. One worker per printer preserves acceptance order and
    // lets an active label finish if paper-out is armed before the next label.
    private func startNextJob(for id: UUID) {
        guard var state = states[id], state.media == .ready,
              state.activeJobID == nil, !state.waitingJobs.isEmpty else { return }

        let job = state.waitingJobs.removeFirst()
        let jobID = UUID()
        state.activeJobID = jobID
        states[id] = state
        Task.detached(priority: .userInitiated) { [weak self, printLabel] in
            await printLabel(job.printer, job.zpl)
            guard let self else { return }
            self.queue.sync {
                guard self.states[id]?.activeJobID == jobID else { return }
                self.states[id]?.activeJobID = nil
                self.startNextJob(for: id)
            }
        }
    }
}
