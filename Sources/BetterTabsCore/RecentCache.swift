/// Keeps values until together they cost more than a limit. Then it forgets the ones that were stored first.
public struct RecentCache<Key: Hashable, Value> {
    private let limit: Int
    private var entries: [Key: (value: Value, cost: Int)] = [:]
    private var order: [Key] = [] // the oldest first
    private var total = 0

    public init(limit: Int) { self.limit = limit }

    public subscript(key: Key) -> Value? { entries[key]?.value }

    public mutating func store(_ value: Value, for key: Key, cost: Int) {
        remove(key)
        entries[key] = (value, cost)
        order.append(key)
        total += cost
        while total > limit, let oldest = order.first { remove(oldest) }
    }

    public mutating func removeAll(where isUnwanted: (Key) -> Bool) {
        for key in order where isUnwanted(key) { remove(key) }
    }

    private mutating func remove(_ key: Key) {
        guard let entry = entries.removeValue(forKey: key) else { return }
        total -= entry.cost
        order.removeAll { $0 == key }
    }
}
