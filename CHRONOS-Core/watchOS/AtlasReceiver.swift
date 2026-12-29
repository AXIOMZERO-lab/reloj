import Foundation

// A single durable partial file, never a directory of accumulated chunks.
enum AtlasReceiver {
    private static let lock = NSLock()
    private static let fm = FileManager.default
    private static var partial: URL { AtlasBlockDisk.root.appendingPathComponent("partial.atlas") }
    private static var checkpoint: URL { AtlasBlockDisk.root.appendingPathComponent("incoming.json") }
    private static let finishedKey = "chronos.atlas.finished.v2"
    private static let cancelledKey = "chronos.atlas.cancelled.v2"
    private static func load() -> AtlasCheckpoint? {
        guard let data = try? Data(contentsOf: checkpoint),
              let value = try? JSONDecoder().decode(AtlasCheckpoint.self, from: data), value.valid else { return nil }
        return value
    }
    private static func persist(_ value: AtlasCheckpoint) throws {
        try JSONEncoder().encode(value).write(to: checkpoint, options: .atomic)
        AtlasBlockDisk.markExcluded(checkpoint)
    }
    private static func purge() {
        AtlasBlockDisk.remove(partial)
        AtlasBlockDisk.remove(checkpoint)
    }
    static func recover() {
        lock.lock(); defer { lock.unlock() }
        guard let state = load() else { purge(); return }
        // If interrupted mid-append, discard uncommitted bytes only.
        if !state.complete {
            let size = AtlasBlockDisk.size(partial)
            if size < state.committed { purge() }
            else if size > state.committed {
                if let handle = try? FileHandle(forWritingTo: partial) {
                    try? handle.truncate(atOffset: UInt64(state.committed))
                    try? handle.close()
                }
            }
        }
    }
    static func cursor(_ id: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        guard let value = load(), value.id == id else { return 0 }
        // A receipt of the last block is not valid until installation completes.
        return min(value.next, AtlasBlock.count(value.total) - 1)
    }
    static var hasPartial: Bool {
        lock.lock(); defer { lock.unlock() }
        return load() != nil
    }
    static func cancelCurrent() -> String? {
        lock.lock()
        let id = load()?.id
        lock.unlock()
        if let id { cancel(id) }
        return id
    }
    static func cancel(_ id: String) {
        lock.lock(); defer { lock.unlock() }
        guard UUID(uuidString: id) != nil else { return }
        var cancelled = UserDefaults.standard.stringArray(forKey: cancelledKey) ?? []
        cancelled.removeAll { $0 == id }
        cancelled.append(id)
        UserDefaults.standard.set(Array(cancelled.suffix(32)), forKey: cancelledKey)
        if load()?.id == id { purge() }
    }
    static func accept(_ block: AtlasBlock, url: URL) throws -> AtlasCheckpoint {
        lock.lock(); defer { lock.unlock() }
        guard block.valid else { throw AtlasBlockError.invalid }
        let defaults = UserDefaults.standard
        guard !(defaults.stringArray(forKey: cancelledKey) ?? []).contains(block.id) else { throw AtlasBlockError.cancelled }
        if defaults.string(forKey: finishedKey) == block.id, AtlasStore.installed(block.target),
           AtlasBlockDisk.size(AtlasStore.url(block.target)) == block.total {
            return AtlasCheckpoint(id: block.id, total: block.total, next: AtlasBlock.count(block.total), package: block.target)
        }
        try AtlasBlockDisk.prepare()
        var state: AtlasCheckpoint
        if let saved = load(), saved.id == block.id && saved.total == block.total && saved.target == block.target {
            state = saved
        } else {
            guard block.index == 0 else { throw AtlasBlockError.order }
            purge()
            guard AtlasBlockDisk.available() > block.total + 32 * 1024 * 1024 else { throw AtlasBlockError.space }
            state = AtlasCheckpoint(id: block.id, total: block.total, package: block.target)
            guard fm.createFile(atPath: partial.path, contents: nil) else { throw AtlasBlockError.space }
            AtlasBlockDisk.markExcluded(partial)
            try persist(state)
        }
        if state.complete {
            try finish(state, last: block)
            return state
        }
        if block.index < state.next { return state }
        guard block.index == state.next else { throw AtlasBlockError.order }
        guard AtlasBlockDisk.size(partial) >= state.committed else { purge(); throw AtlasBlockError.missing }
        guard AtlasBlockDisk.size(url) > 0, AtlasBlockDisk.size(url) <= Int64(block.rawCount) else { throw AtlasBlockError.invalid }
        let raw = try block.decode(Data(contentsOf: url))
        let handle = try FileHandle(forWritingTo: partial)
        do {
            try handle.truncate(atOffset: UInt64(state.committed))
            try handle.seek(toOffset: UInt64(state.committed))
            try handle.write(contentsOf: raw)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        state.next += 1
        try persist(state)
        if state.complete { try finish(state, last: block) }
        return state
    }
    private static func finish(_ state: AtlasCheckpoint, last block: AtlasBlock) throws {
        if fm.fileExists(atPath: partial.path) {
            guard AtlasBlockDisk.size(partial) == state.total else { throw AtlasBlockError.invalid }
            try AtlasStore.adopt(partial, package: state.target)
        } else {
            // Recovery if the app stopped after atomic replacement but before writing receipt.
            guard block.index == AtlasBlock.count(state.total)-1,
                  AtlasBlockDisk.size(AtlasStore.url(block.target)) == state.total,
                  AtlasBlock.hash(try AtlasBlock.read(AtlasStore.url(block.target), index: block.index, total: block.total)) == block.digest else {
                throw AtlasBlockError.missing
            }
            try AtlasStore.validate(AtlasStore.url(block.target), package: block.target)
        }
        UserDefaults.standard.set(state.id, forKey: finishedKey)
        purge()
    }
}

