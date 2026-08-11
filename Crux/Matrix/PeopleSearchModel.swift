//
//  PeopleSearchModel.swift
//  Crux
//

import Foundation
import MatrixRustSDK

/// search for people locally and across directory
@Observable
@MainActor
final class PeopleSearchModel {
    private(set) var suggestions: [UserProfile] = []

    private let session: UserSession
    private var searchTask: Task<Void, Never>?

    init(session: UserSession) {
        self.session = session
    }

    func search(_ query: String, excluding: Set<String> = []) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            suggestions = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let results = await session.searchUsers(trimmed, limit: 8)
            guard !Task.isCancelled else { return }
            suggestions = results.filter { !excluding.contains($0.userId) }
        }
    }

    func clear() {
        searchTask?.cancel()
        suggestions = []
    }
}
