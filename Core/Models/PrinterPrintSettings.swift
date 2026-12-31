import Foundation

enum PrintSetting: String, CaseIterable, Identifiable, Codable {
    case orientation, width, left, top, darkness, darknessAdjustment, speed

    var id: Self { self }

    var title: String {
        switch self {
        case .orientation: return "Orientation"
        case .width: return "Print Width"
        case .left: return "Left Position"
        case .top: return "Label Top"
        case .darkness: return "Darkness"
        case .darknessAdjustment: return "Darkness Adjustment"
        case .speed: return "Print Speed"
        }
    }

    var defaultValue: Double {
        switch self {
        case .width: return 800
        case .darkness: return 10
        case .speed: return 6
        default: return 0
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .orientation: return 0...1
        case .width: return 2...832
        case .left: return -9999...9999
        case .top: return -120...120
        case .darkness: return 0...30
        case .darknessAdjustment: return -30...30
        case .speed: return 2...6
        }
    }

    var step: Double { self == .darkness || self == .darknessAdjustment ? 0.1 : 1 }

    var canSave: Bool { self != .orientation && self != .darknessAdjustment }

    var unit: String? {
        switch self {
        case .orientation, .darkness, .darknessAdjustment: return nil
        case .speed: return "ips"
        case .width, .left, .top: return "dots"
        }
    }

    func display(_ value: Double, includingUnit: Bool = true) -> String {
        if self == .orientation { return value == 0 ? "Normal" : "180°" }
        let number = value.formatted(.number.precision(.fractionLength(0...1)))
        guard includingUnit, let unit else { return number }
        return "\(number) \(unit)"
    }
}

struct PrintSettingSource: Codable, Equatable {
    let command: String
    let job: Int
    let date: Date

    var summary: String { "\(command) · Job #\(job)" }
}

struct PrintSettingValue: Codable, Equatable {
    let value: Double
    let source: PrintSettingSource?
}

struct StoredPrintSettings: Codable {
    var defaults: [PrintSetting: Double] = [:]
    var saved: [PrintSetting: PrintSettingValue] = [:]
}

struct PrinterPrintSettings {
    var stored = StoredPrintSettings()
    var overrides: [PrintSetting: PrintSettingValue] = [:]

    init(stored: StoredPrintSettings = StoredPrintSettings()) {
        self.stored = stored
        restore()
    }

    func defaultValue(_ setting: PrintSetting) -> Double {
        stored.defaults[setting] ?? setting.defaultValue
    }

    func current(_ setting: PrintSetting) -> PrintSettingValue {
        overrides[setting] ?? PrintSettingValue(value: defaultValue(setting), source: nil)
    }

    var effectiveDarkness: Double {
        min(30, max(0, current(.darkness).value + current(.darknessAdjustment).value))
    }

    mutating func setDefault(_ value: Double, for setting: PrintSetting) {
        guard value.isFinite, setting.range.contains(value) else { return }
        stored.defaults[setting] = (value / setting.step).rounded() * setting.step
    }

    mutating func save(source: PrintSettingSource) -> [PrintSetting] {
        let settings = PrintSetting.allCases.filter(\.canSave)
        let changed = settings.filter { stored.saved[$0]?.value != current($0).value }
        for setting in settings {
            let saved = PrintSettingValue(value: current(setting).value, source: source)
            stored.saved[setting] = saved
            if overrides[setting] == nil { overrides[setting] = saved }
        }
        return changed
    }

    mutating func restore() {
        overrides = stored.saved
    }

    mutating func recallSaved() {
        for setting in PrintSetting.allCases where setting.canSave {
            overrides[setting] = stored.saved[setting]
        }
    }

    mutating func clearSaved() {
        stored.saved.removeAll()
        restore()
    }
}

struct PrintJob {
    struct Label {
        let zpl: String
        let settings: PrinterPrintSettings
        let quantity: Int
    }

    let number: Int
    let original: String
    var labels: [Label] = []
    var changes: [String] = []
    var summary: [String] = []
    var didSave = false
    var passthrough = false

    static func canProcess(_ zpl: String) -> Bool {
        zpl.contains("^XA") || zpl.contains("~SD") || zpl.contains("^JU")
    }

    static func interpret(_ zpl: String, number: Int, settings: inout PrinterPrintSettings) -> Self {
        var job = Self(number: number, original: zpl)
        let before = settings
        let date = Date()
        // Alternate command prefixes require a different parser. Keep those jobs on the original rendering path.
        if zpl.contains("^CC") || zpl.contains("~CC") || zpl.contains("^CT") || zpl.contains("~CT")
            || zpl.contains("^CD") || zpl.contains("~CD") {
            job.passthrough = true
            job.labels = [Label(zpl: zpl, settings: settings, quantity: 1)]
            return job
        }
        let tokens = zpl.splitBeforeZPLCommands()
        var format: String?
        var preamble = ""
        var quantity = 1
        var affectsFormat = false

        for token in tokens {
            let code = String(token.prefix(3))
            let argument = token.dropFirst(3).trimmingCharacters(in: .whitespacesAndNewlines)
            let first = argument.components(separatedBy: ",")[0]
            let command = code + argument
            let source = PrintSettingSource(command: command, job: number, date: date)

            switch code {
            case "^XA":
                format = token
                quantity = 1
                affectsFormat = false
            case "^XZ":
                if let format, affectsFormat {
                    job.labels.append(Label(zpl: preamble + format + token, settings: settings, quantity: quantity))
                    preamble = ""
                }
                format = nil
            case "^PQ":
                if let count = Int(first), (1...99_999_999).contains(count) {
                    quantity = count
                } else {
                    job.changes.append("\(command) ignored · Invalid print quantity")
                }
            case "^JU" where first == "S":
                let changed = settings.save(source: source)
                job.didSave = true
                let summary = changed.isEmpty ? "Saved settings · values unchanged" : "Saved \(changed.count) settings"
                let names = changed.map(\.title).joined(separator: ", ")
                job.changes.append(names.isEmpty ? "\(command) · \(summary)" : "\(command) · Saved \(names)")
                job.summary.append(summary)
            case "^JU" where first == "R":
                let prior = settings
                settings.recallSaved()
                let changes = PrintSetting.allCases.compactMap { setting -> String? in
                    let old = prior.current(setting).value
                    let new = settings.current(setting).value
                    guard old != new else { return nil }
                    return "\(setting.title) \(setting.display(old)) → \(setting.display(new))"
                }
                job.changes.append("\(command) · Recalled saved settings")
                job.changes.append(contentsOf: changes)
                job.summary.append("Recalled saved settings")
            case "^PO", "^PW", "^LS", "^LT", "~SD", "^MD", "^PR":
                let setting: PrintSetting
                var argumentValue = Double(first)
                switch code {
                case "^PO":
                    setting = .orientation
                    argumentValue = ["N": 0.0, "I": 1.0][first]
                case "^PW": setting = .width
                case "^LS": setting = .left
                case "^LT": setting = .top
                case "~SD": setting = .darkness
                case "^MD": setting = .darknessAdjustment
                default:
                    setting = .speed
                    argumentValue = argumentValue ?? ["A": 2, "B": 3, "C": 4, "D": 6][first]
                }
                guard let requested = argumentValue, requested.isFinite,
                      (setting == .width ? requested >= setting.range.lowerBound : setting.range.contains(requested)),
                      setting.step != 1 || requested.rounded() == requested else {
                    job.changes.append("\(command) ignored · Invalid \(setting.title.lowercased()) for ZD420")
                    continue
                }
                let value = min(requested, setting.range.upperBound)
                let old = settings.current(setting).value
                settings.overrides[setting] = PrintSettingValue(value: value, source: source)
                let effect = old == value ? "\(setting.title) unchanged" :
                    "\(setting.title) \(setting.display(old)) → \(setting.display(value))"
                let limitation = requested == value ? "" : " · Limited to ZD420 print width"
                job.changes.append("\(command) · \(effect)\(limitation)")
            default:
                if format != nil {
                    format?.append(token)
                    if !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       code != "^FX", code != "^FS" {
                        affectsFormat = true
                    }
                } else {
                    preamble += token
                }
            }
        }
        if format != nil && job.labels.isEmpty {
            job.passthrough = true
            job.labels.append(Label(zpl: zpl, settings: settings, quantity: quantity))
        }

        let changes = PrintSetting.allCases.compactMap { setting -> String? in
            let old = before.current(setting).value
            let new = settings.current(setting).value
            guard old != new else { return nil }
            return "\(setting.title) \(setting.display(old)) → \(setting.display(new))"
        }
        job.summary.insert(contentsOf: changes, at: 0)
        return job
    }
}

private extension String {
    func splitBeforeZPLCommands() -> [String] {
        // Use the standard command delimiters. Field hex escapes do not contain raw delimiters.
        var start = startIndex
        var tokens: [String] = []
        for index in indices where self[index] == "^" || self[index] == "~" {
            if index != start { tokens.append(String(self[start..<index])) }
            start = index
        }
        if start != endIndex { tokens.append(String(self[start...])) }
        return tokens
    }
}
