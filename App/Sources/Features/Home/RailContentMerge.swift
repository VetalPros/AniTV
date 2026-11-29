/// Replaces a rail's content without moving what the viewer is pointing at.
///
/// The service re-sends the same releases in whatever order it currently ranks them, and a rail that
/// swaps its array wholesale jumps under the focus: the viewer is looking at a poster that moved one
/// slot left. When the fresh payload holds exactly the ids already on screen, the existing order wins
/// and only the elements themselves are replaced — `ForEach` keeps its identity, so the focus stays on
/// the card it was on. Any other payload is a real change of the list and is taken as it arrived.
enum RailContentMerge {
    /// - Parameters:
    ///   - fresh: Payload just received from the service.
    ///   - current: Items currently on screen.
    /// - Returns: `fresh` when the two do not hold the same ids, otherwise its elements in `current`'s order.
    static func merging<Item: Identifiable>(_ fresh: [Item], into current: [Item]) -> [Item] {
        guard fresh.count == current.count else { return fresh }
        let byID = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        guard current.allSatisfy({ byID[$0.id] != nil }) else { return fresh }
        return current.compactMap { byID[$0.id] }
    }
}
