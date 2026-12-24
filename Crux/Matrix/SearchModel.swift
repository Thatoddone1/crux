//
//  SearchModel.swift
//  Crux
//

import Foundation
import MatrixRustSDK

/// this is **not** full text search. Maybe later?
@Observable
@MainActor
final class SearchModel {
    enum Scope { case mine, global }

    enum Result: Identifiable {
        case room(RoomModel)
        case space(SpaceNode)
        case person(UserProfile) //assuming there is no DM yet
        case unjoinedRoom(String)
        /// A room found in the homeserver's public directory that we haven't joined.
        case publicRoom(RoomDescription)

        var id: String {
            switch self {
            case .room(let room): "room:\(room.id)"
            case .space(let space): "space:\(space.id)"
            case .person(let person): "person:\(person.userId)"
            case .unjoinedRoom(let idOrAlias): "unjoined:\(idOrAlias)"
            case .publicRoom(let room): "public:\(room.roomId)"
            }
        }
    }

    private(set) var results: [Result] = []
    private(set) var isSearchingDirectory = false

    private let session: UserSession
    private var searchTask: Task<Void, Never>?

    /// Raw hits from the homeserver's public room directory for the in-flight query.
    private var publicRooms: [RoomDescription] = []
    private var cachedPeople: [Result] = []
    private var lastGlobalQuery = ""

    private var directorySearch: RoomDirectorySearch?
    private var directoryEntriesHandle: TaskHandle?

    init(session: UserSession) {
        self.session = session
    }

    func search(_ query: String, scope: Scope) {
        searchTask?.cancel()
        isSearchingDirectory = false

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            publicRooms = []
            cachedPeople = []
            lastGlobalQuery = ""
            directoryResultsQuery = ""
            return
        }
        if let linkResult = resolveLink(trimmed) {
            results = (scope == .mine && Self.isGlobalOnly(linkResult)) ? [] : [linkResult]
            return
        }

        let local = localMatches(trimmed)
        results = local
        guard scope == .global, trimmed.count >= 2 else { return }

        lastGlobalQuery = trimmed

        // Debounced
        isSearchingDirectory = true
        searchTask = Task {
            defer { isSearchingDirectory = false }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, lastGlobalQuery == trimmed else { return }

            let users = await session.searchUsers(trimmed, limit: 8)
            guard !Task.isCancelled, lastGlobalQuery == trimmed else { return }
            cachedPeople = users.map(personOrExistingDM)
            refreshGlobalResults()

            // Room-directory hits stream in separately via `applyDirectory`, so
            // this just kicks the search off rather than awaiting a result set.
            let directory = ensureDirectorySearch()
            try? await directory.search(filter: trimmed, batchSize: 20, viaServerName: nil)
        }
    }

    /// Joins an unjoined result, so the caller can open it once it lands.
    func join(_ idOrAlias: String) async throws -> String {
        try await session.client.joinRoomByIdOrAlias(roomIdOrAlias: idOrAlias, serverNames: []).id()
    }

    // MARK: - Public room directory

    private func ensureDirectorySearch() -> RoomDirectorySearch {
        if let directorySearch { return directorySearch }
        let search = session.client.roomDirectorySearch()
        let bridge = RoomDirectorySearchBridge { [weak self] updates in
            Task { @MainActor in self?.applyDirectory(updates) }
        }
        Task { [weak self] in
            let handle = await search.results(listener: bridge)
            self?.directoryEntriesHandle = handle
        }
        directorySearch = search
        return search
    }

    
    private var directoryResultsQuery = ""

    private func applyDirectory(_ updates: [RoomDirectorySearchEntryUpdate]) {
        for update in updates {
            switch update {
            case .append(let values): publicRooms.append(contentsOf: values)
            case .clear:
                publicRooms.removeAll()
                directoryResultsQuery = lastGlobalQuery
            case .pushFront(let value): publicRooms.insert(value, at: 0)
            case .pushBack(let value): publicRooms.append(value)
            case .popFront: publicRooms.removeFirst()
            case .popBack: publicRooms.removeLast()
            case .insert(let index, let value): publicRooms.insert(value, at: Int(index))
            case .set(let index, let value): publicRooms[Int(index)] = value
            case .remove(let index): publicRooms.remove(at: Int(index))
            case .truncate(let length): publicRooms.removeSubrange(Int(length)...)
            case .reset(let values):
                publicRooms = values
                directoryResultsQuery = lastGlobalQuery
            }
        }
        // Still waiting on the reset for the latest query
        guard directoryResultsQuery == lastGlobalQuery else { return }
        refreshGlobalResults()
    }

    private func refreshGlobalResults() {
        guard !lastGlobalQuery.isEmpty else { return }
        let joinedIds = Set(session.roomList.summaries.map(\.id) + session.spaces.nodes.map(\.id))
        let rooms = publicRooms
            .filter { !joinedIds.contains($0.roomId) }
            .map(Result.publicRoom)
        results = Self.merging(cachedPeople + rooms, into: localMatches(lastGlobalQuery))
    }

    /// Opens (or starts) a DM with someone found via search.
    func startDM(with userId: String) async throws -> String {
        try await session.createDM(with: userId)
    }

    // MARK: - Local matches

    private func localMatches(_ query: String) -> [Result] {
        let roomMatches: [(Int, Result)] = session.roomList.summaries.compactMap { room in
            let names = [room.name, room.canonicalAlias].compactMap { $0 } + room.alternativeAliases
            guard let score = Self.bestScore(query, in: names) else { return nil }
            return (score, .room(room))
        }
        let spaceMatches: [(Int, Result)] = session.spaces.nodes.compactMap { node in
            let names = [node.spaceRoom.displayName, node.spaceRoom.canonicalAlias].compactMap { $0 }
            guard let score = Self.bestScore(query, in: names) else { return nil }
            return (score, .space(node))
        }
        return (roomMatches + spaceMatches)
            .sorted { $0.0 > $1.0 }
            .map(\.1)
    }

    private static func bestScore(_ query: String, in candidates: [String]) -> Int? {
        candidates.compactMap { FuzzyMatch.score(query, in: $0) }.max()
    }

    private static func isGlobalOnly(_ result: Result) -> Bool {
        switch result {
        case .unjoinedRoom, .person, .publicRoom: true
        case .room, .space: false
        }
    }

    /// Appends `extra` results not already represented in `base` (by id) — so a
    /// directory hit for someone whose DM already surfaced as a local match
    /// doesn't show up twice.
    private static func merging(_ extra: [Result], into base: [Result]) -> [Result] {
        var seen = Set(base.map(\.id))
        var combined = base
        for result in extra where seen.insert(result.id).inserted {
            combined.append(result)
        }
        return combined
    }

    // MARK: - People
    private func personOrExistingDM(_ user: UserProfile) -> Result {
        existingDM(for: user.userId).map(Result.room) ?? .person(user)
    }

    private func existingDM(for userId: String) -> RoomModel? {
        session.roomList.summaries.first { $0.isOneToOne && $0.directHeroId == userId }
    }

    // MARK: - Links and bare ids

    /// A matrix.to link, `matrix:` URI, or a bare `@user:server` / `#alias:server`
    /// / `!roomid:server` typed directly.
    private func resolveLink(_ text: String) -> Result? {
        let id: MatrixId
        if let entity = parseMatrixEntityFrom(uri: text) {
            id = entity.id
        } else if text.contains(":"), let prefix = text.first {
            switch prefix {
            case "@": id = .user(id: text)
            case "#": id = .roomAlias(alias: text)
            case "!": id = .room(id: text)
            default: return nil
            }
        } else {
            return nil
        }

        switch id {
        case .user(let userId):
            return personOrExistingDM(UserProfile(userId: userId, displayName: nil, avatarUrl: nil, status: nil, call: nil))
        case .room(let roomId):
            return roomResult(for: roomId)
        case .roomAlias(let alias):
            return roomResult(for: alias)
        case .eventOnRoomId(let roomId, _):
            return roomResult(for: roomId)
        case .eventOnRoomAlias(let alias, _):
            return roomResult(for: alias)
        }
    }

    /// A resolved room/space if it's already joined, else `.unjoinedRoom`, to
    /// join and open on tap. `idOrAlias` matches either a room id or an alias.
    private func roomResult(for idOrAlias: String) -> Result {
        if let joined = session.roomList.summaries.first(where: {
            $0.id == idOrAlias || $0.canonicalAlias == idOrAlias || $0.alternativeAliases.contains(idOrAlias)
        }) {
            return .room(joined)
        }
        if let space = session.spaces.nodes.first(where: {
            $0.id == idOrAlias || $0.spaceRoom.canonicalAlias == idOrAlias
        }) {
            return .space(space)
        }
        return .unjoinedRoom(idOrAlias)
    }
}

/// Forwards public-room-directory diff updates from the SDK's background threads.
nonisolated final class RoomDirectorySearchBridge: RoomDirectorySearchEntriesListener {
    private let handler: @Sendable ([RoomDirectorySearchEntryUpdate]) -> Void

    init(_ handler: @escaping @Sendable ([RoomDirectorySearchEntryUpdate]) -> Void) {
        self.handler = handler
    }

    func onUpdate(roomEntriesUpdate: [RoomDirectorySearchEntryUpdate]) {
        handler(roomEntriesUpdate)
    }
}
