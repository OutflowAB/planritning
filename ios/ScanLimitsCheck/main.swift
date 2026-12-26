import Foundation

// Checks when something is said during a scan, second for second, and that nothing is said in an ordinary flat. No phone, no Xcode:
// ios/checks.sh ScanLimitsCheck

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

/// Everything that comes and goes on the screen during a scan: "300:largeHome", and "312:-" when it is gone.
func said(
    _ minutes: Double, heat: (Double) -> ProcessInfo.ThermalState = { _ in .nominal }, area: (Double) -> Double? = { _ in nil }, battery: Double? = nil
) -> [String] {
    var limits = ScanLimits(), last: ScanLimits.Notice?, said: [String] = []
    for second in 0...Int(minutes * 60) {
        let time = Double(second), now = limits.notice(after: time, heat: heat(time), area: area(time), battery: battery)
        if now != last { said.append("\(second):\(now.map { "\($0)" } ?? "-")") }
        last = now
    }
    return said
}
func expect(_ got: [String], _ wanted: [String], _ message: String, line: Int = #line) { check(got == wanted, "\(message): \(got)", line: line) }

expect(said(9.9, heat: { _ in .fair }, area: { min($0 / 4, 62) }), [], "an ordinary flat, and a phone that is a little warm")
expect(said(20), ["600:longScan", "612:-"], "a long scan, once")
expect(said(20, area: { $0 / 2 }), ["300:largeHome", "312:-"], "a large home, once, and not that it is long as well")
expect(said(20, heat: { $0 >= 605 ? .critical : .fair }), ["600:longScan", "605:hotPhone", "617:-"], "the phone's own trouble goes first")
expect(said(20, heat: { $0 >= 595 ? .serious : .fair }), ["595:hotPhone", "607:longScan", "619:-"], "the size waits for its turn")
expect(said(20, heat: { $0 > 100 && $0.truncatingRemainder(dividingBy: 60) > 30 ? .serious : .fair }), ["101:hotPhone", "113:-", "600:longScan", "612:-"], "warm, cooler, warm again: once")
expect(said(9, battery: 0.14), ["0:lowBattery", "12:-"], "little battery, when the camera comes up")
expect(said(9, battery: 0.15), [], "enough battery")
expect(said(1, heat: { _ in .serious }, battery: 0.05), ["0:hotPhone", "12:-"], "both at once: one line, and the one that stops the scan")

// A clock that goes back an hour does not leave the line there for an hour.
var limits = ScanLimits()
check(limits.notice(after: 3600, heat: .serious, area: nil, battery: nil) == .hotPhone, "said")
check(limits.notice(after: 10, heat: .serious, area: nil, battery: nil) == nil, "gone when the time is another")
// Nothing is said about what is switched off.
for notice in [ScanLimits.Notice.largeHome, .longScan] { check(notice.words.hasSuffix(ScanParts.anotherRoom ? "så tar du resten sedan." : "rummet är färdigt."), notice.words) }
print("ScanLimitsCheck: OK")
