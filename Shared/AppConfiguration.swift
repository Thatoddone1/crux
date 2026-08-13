//
//  AppConfiguration.swift
//  Crux
//

import Foundation

/// Identifiers shared by the app and the notification service extension.
nonisolated enum AppConfiguration {
    static let clientName = "Crux"

    static let appGroup = "group.me.joshuarocks.crux"
    static let keychainAccessGroup = "72FYH894PU.me.joshuarocks.crux"

    /// The app writes preferences here so the extension can read them.
    static let defaults = UserDefaults(suiteName: appGroup) ?? .standard

    enum Push {
        static let gatewayURL = "https://push-crux.joshuarocks.me/_matrix/push/v1/notify"

        #if DEBUG
        static let appId = "me.joshuarocks.crux.ios.dev"
        #else
        static let appId = "me.joshuarocks.crux.ios.prod"
        #endif

        static let defaultPayload = #"{"aps":{"mutable-content":1,"alert":{"loc-key":"Notification","loc-args":[]}}}"#

        static let messageCategory = "me.joshuarocks.crux.message"
        static let replyAction = "me.joshuarocks.crux.reply"

        static let locationCategory = "me.joshuarocks.crux.location"

        static let callCategory = "me.joshuarocks.crux.call"
        static let joinCallAction = "me.joshuarocks.crux.call.join"
        static let declineCallAction = "me.joshuarocks.crux.call.decline"


        private static let reactionActionPrefix = "me.joshuarocks.crux.react."

        static func reactionAction(for key: String) -> String { reactionActionPrefix + key }

        static func reactionKey(forAction identifier: String) -> String? {
            identifier.hasPrefix(reactionActionPrefix)
                ? String(identifier.dropFirst(reactionActionPrefix.count))
                : nil
        }

        static let timeSensitiveMentionsKey = "push.timeSensitiveMentions"

        /// has primed notifications with user, only try once
        static let hasPrimedKey = "push.hasPrimed"

        static var timeSensitiveMentions: Bool {
            AppConfiguration.defaults.object(forKey: timeSensitiveMentionsKey) as? Bool ?? true
        }

        static let roomIdKey = "room_id"
        static let eventIdKey = "event_id"
    }


    enum Mountain {
        static let mentionWeightKey = "mountain.weight.mention"
        static let favoriteWeightKey = "mountain.weight.favorite"
        static let directMessagesWeightKey = "mountain.weight.directMessages"
        static let groupChatsWeightKey = "mountain.weight.groupChats"
        static let lowPriorityWeightKey = "mountain.weight.lowPriority"
        static let toneWeightKey = "mountain.weight.tone"
        static let aiEnabledKey = "mountain.ai.enabled"
        /// Raw input to `refineProfile()`, not read by scoring runs
        static let personalNotesKey = "mountain.personalNotes"
        /// JSON-encoded `[MountainModel.LabeledExample]
        static let labeledExamplesKey = "mountain.labeledExamples"
        static let learnedProfileKey = "mountain.learnedProfile"

        static var aiEnabled: Bool {
            defaults.object(forKey: aiEnabledKey) as? Bool ?? true
        }
    }

    enum RoomList {
        static let orphanedOnlyKey = "roomList.orphanedOnly"

        static var orphanedOnly: Bool {
            defaults.object(forKey: orphanedOnlyKey) as? Bool ?? true
        }
    }

    enum Location {
        /// Meters of movement required before a live share sends an updated position.
        static let distanceFilterKey = "location.distanceFilter"

        static var distanceFilter: Double {
            let stored = defaults.double(forKey: distanceFilterKey)
            return stored > 0 ? stored : 25
        }
        static let minimumIntervalKey = "location.minimumInterval"

        static var minimumInterval: TimeInterval {
            let stored = defaults.double(forKey: minimumIntervalKey)
            return stored > 0 ? stored : 30
        }
    }
}
