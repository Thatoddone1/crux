import Foundation
import MatrixRustSDK

enum CredentialError: LocalizedError {
    case invalidURL
    case sfuNotFound
    case requestFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: "Couldn't build a request URL."
        case .sfuNotFound: "This homeserver doesn't advertise a LiveKit focus (no org.matrix.msc4143.rtc_foci in .well-known)."
        case .requestFailed: "The LiveKit SFU rejected the token exchange."
        }
    }
}

/// Discovers the homeserver's LiveKit SFU and exchanges an OpenID token for a room-scoped LiveKit URL + JWT
struct LiveKitCredentialFetcher {
    let client: Client
    let deviceId: String

    /// `focusUrl` is the JWT-service URL from `.well-known` discovery different than`url`, the actual LiveKit media server the `/sfu/get` exchange resolved to.
    func fetchCredentials(roomId: String) async throws -> (url: String, jwt: String, focusUrl: String) {
        async let sfu = discoverSFU()
        async let openId = client.requestOpenidToken()
        let focusUrl = try await sfu
        let (url, jwt) = try await exchangeForLiveKitToken(sfuUrl: focusUrl, roomId: roomId, openIdToken: openId)
        return (url, jwt, focusUrl)
    }

    private func discoverSFU() async throws -> String {
        let serverName = try client.userIdServerName()
        guard let url = URL(string: "https://\(serverName)/.well-known/matrix/client") else {
            throw CredentialError.invalidURL
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let foci = json["org.matrix.msc4143.rtc_foci"] as? [[String: Any]],
              let livekitFocus = foci.first(where: { $0["type"] as? String == "livekit" }),
              let sfuUrl = livekitFocus["livekit_service_url"] as? String
        else {
            throw CredentialError.sfuNotFound
        }
        return sfuUrl
    }

    private func exchangeForLiveKitToken(sfuUrl: String, roomId: String, openIdToken: OpenIdToken) async throws -> (url: String, jwt: String) {
        let trimmed = sfuUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)/sfu/get") else { throw CredentialError.invalidURL }

        struct OpenIdTokenPayload: Encodable {
            let access_token: String
            let token_type: String
            let matrix_server_name: String
            let expires_in: Int
        }
        struct SFURequest: Encodable {
            let room: String
            let openid_token: OpenIdTokenPayload
            let device_id: String
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(SFURequest(
            room: roomId,
            openid_token: OpenIdTokenPayload(
                access_token: openIdToken.accessToken,
                token_type: openIdToken.tokenType,
                matrix_server_name: openIdToken.matrixServerName,
                expires_in: Int(openIdToken.expiresInSeconds)
            ),
            device_id: deviceId
        ))

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw CredentialError.requestFailed
        }

        struct TokenResponse: Decodable {
            let url: String
            let jwt: String
        }
        let tokenResp = try JSONDecoder().decode(TokenResponse.self, from: data)
        return (tokenResp.url, tokenResp.jwt)
    }
}
