import Foundation

// MARK: - Diff walkthrough
//
// An agent on the Mac reads what a worktree changed and explains it step by
// step, in reading order by idea. It takes a minute or more, so the phone asks
// for it to start and then reads where it has got to.

/// One hunk of the diff being explained, with its own lines, so a phone needs
/// no second request to show the code beside the words.
public struct WalkthroughHunkDTO: Codable, Sendable, Equatable, Identifiable {
    /// The Mac's own id for it ("H4"), which steps name.
    public let id: String
    public let path: String
    /// The `@@ … @@` header.
    public let header: String
    /// Its lines, each starting with `+`, `-` or a space.
    public let text: String
    public init(id: String, path: String, header: String, text: String) {
        self.id = id; self.path = path; self.header = header; self.text = text
    }
}

public struct WalkthroughStepDTO: Codable, Sendable, Equatable {
    public let title: String
    /// Markdown.
    public let body: String
    public let hunkIDs: [String]
    public init(title: String, body: String, hunkIDs: [String]) {
        self.title = title; self.body = body; self.hunkIDs = hunkIDs
    }
}

public struct DiffWalkthroughDTO: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable {
        /// None yet for this diff.
        case none
        case running
        case ready
        case failed
        /// It cannot be made here: AI features are off, nothing has changed.
        case unavailable
        /// A state this build does not recognise.
        case unknown

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = State(rawValue: raw) ?? .unknown
        }
    }

    public var state: State
    /// Why it failed or is unavailable.
    public var message: String?
    /// When the running one started.
    public var startedAt: Date?
    /// Who reads the diff, or read it: "Claude (default model)".
    public var provider: String?
    /// What is compared: "feat/relay against origin/main".
    public var subject: String?
    /// The code changed since `steps` were written.
    public var isOutdated: Bool
    public var overview: String?
    /// Kept while a new one runs, and after one fails.
    public var steps: [WalkthroughStepDTO]
    public var hunks: [WalkthroughHunkDTO]

    public init(state: State, message: String? = nil, startedAt: Date? = nil, provider: String? = nil,
                subject: String? = nil, isOutdated: Bool = false, overview: String? = nil,
                steps: [WalkthroughStepDTO] = [], hunks: [WalkthroughHunkDTO] = []) {
        self.state = state; self.message = message; self.startedAt = startedAt; self.provider = provider
        self.subject = subject; self.isOutdated = isOutdated; self.overview = overview
        self.steps = steps; self.hunks = hunks
    }
}
