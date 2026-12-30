import Darwin
import Foundation

/// Expect exactly eight request bytes plus EOF. Do not read an unbounded frame.
private func readExactRequest(_ input: FileHandle) throws -> Bool {
    let exact: [UInt8] = [109, 111, 110, 111, 45, 109, 115, 10] // mono-ms\n
    for expected in exact {
        guard let next = try input.read(upToCount: 1), next.count == 1, next.first == expected
        else { return false }
    }
    if let tail = try input.read(upToCount: 1), !tail.isEmpty { return false }
    return true
}

guard CommandLine.arguments.count == 1 else { Darwin.exit(2) }
do {
    // Deliberately launching this adapter with the exact request is the explicit opt-in.
    guard try readExactRequest(.standardInput),
          let sample = InsiMonotonicV0.sampleMilliseconds(optedIn: true) else {
        Darwin.exit(2)
    }
    let reply = Data((String(sample) + "\n").utf8)
    // Send one completed and bounded record; no stdout until all validation succeeds.
    try FileHandle.standardOutput.write(contentsOf: reply)
} catch {
    // No input echo or host diagnostics. Callers discard all bytes on a transport failure.
    Darwin.exit(2)
}
