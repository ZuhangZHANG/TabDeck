public struct History<ID: Hashable> {
    public private(set) var ordered: [ID] = []
    public init() {}
    public mutating func used(_ id: ID) {
        guard ordered.first != id else { return }
        remove(id)
        ordered.insert(id, at: 0)
    }
    public mutating func remove(_ id: ID) { ordered.removeAll { $0 == id } }
    public mutating func reconcile(_ running: [ID]) {
        let available = Set(running)
        ordered.removeAll { !available.contains($0) }
        var seen = Set(ordered)
        for id in running where seen.insert(id).inserted { ordered.append(id) }
    }
}
