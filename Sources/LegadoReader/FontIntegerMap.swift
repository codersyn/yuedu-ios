/// Integer-key insertion order used by the original font reverse-map construction.
/// Only put/iteration are needed; this is not a general Java HashMap bridge.
final class FontIntegerMap {
    private struct Node {
        let key: Int
        let hash: Int
        var value: Int
        var next: Int? = nil
        var previous: Int? = nil
        var parent: Int? = nil
        var left: Int? = nil
        var right: Int? = nil
        var red = false
    }
    private struct Bucket { var head: Int?; var tree = false }
    private var nodes: [Node] = []
    private var index: [Int: Int] = [:]
    private var buckets: [Bucket] = []
    var count: Int { nodes.count }
    func put(_ key: Int, _ value: Int) {
        if let old = index[key] { nodes[old].value = value; return }
        if buckets.isEmpty { buckets = Array(repeating: Bucket(), count: 16) }
        let bits = UInt32(truncatingIfNeeded: key)
        let hash = Int(Int32(bitPattern: bits ^ (bits >> 16)))
        let bucket = hash & (buckets.count - 1), added = nodes.count
        nodes.append(Node(key: key, hash: hash, value: value)); index[key] = added
        if let head = buckets[bucket].head {
            if buckets[bucket].tree {
                let parent = insertTree(added, root: head)
                let next = nodes[parent].next
                nodes[added].previous = parent; nodes[added].next = next
                nodes[parent].next = added
                if let next { nodes[next].previous = added }
                front(balance(added, root: head), bucket: bucket)
            } else {
                var tail = head, length = 1
                while let next = nodes[tail].next { tail = next; length += 1 }
                nodes[tail].next = added; nodes[added].previous = tail
                if length >= 8 {
                    if buckets.count < 64 { resize() } else { treeify(bucket) }
                }
            }
        } else { buckets[bucket].head = added }
        if nodes.count > buckets.count * 3 / 4 { resize() }
    }
    func entries() -> [(Int, Int)] {
        var result: [(Int, Int)] = []; result.reserveCapacity(nodes.count)
        for bucket in buckets {
            var cursor = bucket.head
            while let value = cursor {
                result.append((nodes[value].key, nodes[value].value)); cursor = nodes[value].next
            }
        }
        return result
    }
    private func resize() {
        let old = buckets, capacity = old.count
        buckets = Array(repeating: Bucket(), count: capacity * 2)
        for (i, bucket) in old.enumerated() {
            var low: [Int] = [], high: [Int] = [], cursor = bucket.head
            while let value = cursor {
                if nodes[value].hash & capacity == 0 { low.append(value) } else { high.append(value) }
                cursor = nodes[value].next
            }
            for (target, values, other) in [(i, low, high), (i + capacity, high, low)] where !values.isEmpty {
                for (j, value) in values.enumerated() {
                    nodes[value].previous = j > 0 ? values[j - 1] : nil
                    nodes[value].next = j + 1 < values.count ? values[j + 1] : nil
                }
                let tree = bucket.tree && values.count > 6
                buckets[target] = Bucket(head: values[0], tree: tree)
                if tree && !other.isEmpty { treeify(target) }
            }
        }
    }
    private func precedes(_ lhs: Int, _ rhs: Int) -> Bool {
        nodes[lhs].hash == nodes[rhs].hash ? nodes[lhs].key < nodes[rhs].key : nodes[lhs].hash < nodes[rhs].hash
    }
    private func insertTree(_ value: Int, root: Int) -> Int {
        var current = root
        while true {
            let left = precedes(value, current)
            if let next = left ? nodes[current].left : nodes[current].right { current = next }
            else {
                nodes[value].parent = current
                if left { nodes[current].left = value } else { nodes[current].right = value }
                return current
            }
        }
    }
    private func treeify(_ bucket: Int) {
        guard let head = buckets[bucket].head else { return }
        var root = head, cursor: Int? = head
        while let value = cursor {
            cursor = nodes[value].next
            nodes[value].left = nil; nodes[value].right = nil; nodes[value].parent = nil; nodes[value].red = false
            if value != head { _ = insertTree(value, root: root); root = balance(value, root: root) }
        }
        buckets[bucket].tree = true; front(root, bucket: bucket)
    }
    private func front(_ root: Int, bucket: Int) {
        guard let head = buckets[bucket].head, root != head else { return }
        if let prior = nodes[root].previous { nodes[prior].next = nodes[root].next }
        if let next = nodes[root].next { nodes[next].previous = nodes[root].previous }
        nodes[root].previous = nil; nodes[root].next = head
        nodes[head].previous = root; buckets[bucket].head = root
    }
    private func rotate(_ value: Int, left: Bool, root: Int) -> Int {
        guard let child = left ? nodes[value].right : nodes[value].left else { return root }
        let inner = left ? nodes[child].left : nodes[child].right, parent = nodes[value].parent
        if left { nodes[value].right = inner; nodes[child].left = value }
        else { nodes[value].left = inner; nodes[child].right = value }
        if let inner { nodes[inner].parent = value }
        nodes[child].parent = parent; nodes[value].parent = child
        if let parent {
            if nodes[parent].left == value { nodes[parent].left = child } else { nodes[parent].right = child }
            return root
        }
        nodes[child].red = false; return child
    }
    private func balance(_ added: Int, root initial: Int) -> Int {
        var value = added, root = initial; nodes[value].red = true
        while let parent = nodes[value].parent {
            guard nodes[parent].red, let grand = nodes[parent].parent else { return root }
            let left = nodes[grand].left == parent, uncle = left ? nodes[grand].right : nodes[grand].left
            if let uncle, nodes[uncle].red {
                nodes[parent].red = false; nodes[uncle].red = false; nodes[grand].red = true; value = grand
            } else {
                if (left ? nodes[parent].right : nodes[parent].left) == value {
                    value = parent; root = rotate(value, left: left, root: root)
                }
                let pivot = nodes[value].parent!
                nodes[pivot].red = false
                if let grand = nodes[pivot].parent {
                    nodes[grand].red = true; root = rotate(grand, left: !left, root: root)
                }
                return root
            }
        }
        nodes[value].red = false; return value
    }
}
