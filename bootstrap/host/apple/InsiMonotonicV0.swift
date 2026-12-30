import Dispatch

/// This is an Apple host adapter, not an Insi compiler, evaluator or guest import.
/// A trusted host must opt in to each invocation.
public enum InsiMonotonicV0 {
    public static func sampleMilliseconds(optedIn: Bool) -> Int64? {
        guard optedIn else { return nil }
        let milliseconds = DispatchTime.now().uptimeNanoseconds / 1_000_000
        return Int64(exactly: milliseconds)
    }
}
