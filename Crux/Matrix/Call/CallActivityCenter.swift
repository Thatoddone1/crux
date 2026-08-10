import Foundation

///knowning when a call starts, across the entire app
@Observable
@MainActor
final class CallActivityCenter {
    static let shared = CallActivityCenter()

    struct Alert: Identifiable {
        let roomId: String
        let roomName: String
        var id: String { roomId }
    }

    var alert: Alert?

    func announce(roomId: String, roomName: String) {
        alert = Alert(roomId: roomId, roomName: roomName)
    }

    func dismiss() {
        alert = nil
    }
}
