import Foundation

/// Petit cache clé → valeur, borné (plus ancienne entrée retirée), sûr entre fils.
final class Memo<Key: Hashable, Value>: @unchecked Sendable {
    private let lock = NSLock()
    private let capacity: Int
    private var values: [Key: Value] = [:]
    private var order: [Key] = []

    init(capacity: Int) {
        self.capacity = capacity
    }

    func value(for key: Key) -> Value? {
        lock.withLock { values[key] }
    }

    func store(_ value: Value, for key: Key) {
        lock.withLock {
            if values.updateValue(value, forKey: key) == nil { order.append(key) }
            if order.count > capacity { values[order.removeFirst()] = nil }
        }
    }
}
