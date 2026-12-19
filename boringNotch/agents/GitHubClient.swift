//
//  GitHubClient.swift
//  boringNotch
//

import AgentsKit
import Foundation

enum GitHubError: Error, Equatable {
    case unauthorized
    case notAccessible
    case http(Int)
    case network(String)
}

struct GitHubClient {
    enum RunsResult {
        case notModified
        case runs([WorkflowRun], etag: String?)
    }

    var session: URLSession = .shared
    static let api = URL(string: "https://api.github.com")!

    func runs(repo: String, actor: String, token: String, etag: String?) async throws -> RunsResult {
        var components = URLComponents(url: Self.api.appendingPathComponent("repos/\(repo)/actions/runs"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "actor", value: actor), URLQueryItem(name: "per_page", value: "10")]
        var request = apiRequest(components.url!, token: token)
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, response) = try await send(request)
        switch response.statusCode {
        case 200:
            return .runs(try WorkflowRun.decodeRuns(data), etag: response.value(forHTTPHeaderField: "ETag"))
        case 304:
            return .notModified
        default:
            throw Self.error(for: response.statusCode)
        }
    }

    /// Returns the login of the token's user.
    func login(token: String) async throws -> String {
        let (data, response) = try await send(apiRequest(Self.api.appendingPathComponent("user"), token: token))
        guard response.statusCode == 200 else { throw Self.error(for: response.statusCode) }
        struct User: Decodable { let login: String }
        return try JSONDecoder().decode(User.self, from: data).login
    }

    // MARK: OAuth (device flow)

    func requestDeviceCode(clientID: String) async throws -> DeviceCode {
        let (data, response) = try await send(oauthRequest("login/device/code", ["client_id": clientID]))
        guard response.statusCode == 200 else { throw GitHubError.http(response.statusCode) }
        return try JSONDecoder().decode(DeviceCode.self, from: data)
    }

    func pollToken(clientID: String, deviceCode: String) async throws -> TokenPollResult {
        let (data, _) = try await send(oauthRequest("login/oauth/access_token", [
            "client_id": clientID,
            "device_code": deviceCode,
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
        ]))
        return parseTokenResponse(data, now: Date())
    }

    func refresh(clientID: String, refreshToken: String) async throws -> TokenPollResult {
        let (data, _) = try await send(oauthRequest("login/oauth/access_token", [
            "client_id": clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ]))
        return parseTokenResponse(data, now: Date())
    }

    // MARK: Helpers

    private func apiRequest(_ url: URL, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    private func oauthRequest(_ path: String, _ form: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://github.com/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw GitHubError.network("Risposta non valida") }
            return (data, http)
        } catch let error as GitHubError {
            throw error
        } catch {
            throw GitHubError.network(error.localizedDescription)
        }
    }

    private static func error(for status: Int) -> GitHubError {
        switch status {
        case 401: return .unauthorized
        case 403, 404: return .notAccessible
        default: return .http(status)
        }
    }
}
