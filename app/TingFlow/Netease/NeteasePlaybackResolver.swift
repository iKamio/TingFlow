import Foundation

/// Keep platform safety decisions separate from the optional, anonymous matching service.
enum NeteasePlaybackResolver {
    typealias Status = @MainActor (String?) -> Void

    @MainActor static func resolve(
        native: () async throws -> PlaybackResource,
        prefersUserSource: Bool,
        userSource: (() async throws -> PlaybackResource)?,
        match: (() async throws -> PlaybackResource)?,
        onStatus: Status? = nil
    ) async throws -> PlaybackResource {
        onStatus?(nil)
        let resource: PlaybackResource
        do { resource = try await native() }
        catch {
            try Task.checkCancellation()
            if error is CancellationError { throw CancellationError() }
            guard NeteasePlaybackSafety.allowsSourceFallback(after: error) else {
                onStatus?("未尝试备用匹配：" + safeSummary(error))
                throw error
            }
            onStatus?("平台未提供可用完整音频，正在尝试已配置的备用来源。")
            return try await fallback(prefersUserSource: prefersUserSource, userSource: userSource,
                                      match: match, original: error, onStatus: onStatus)
        }
        try Task.checkCancellation()
        if prefersUserSource {
            guard let userSource else { throw MusicError.unsupported("所选音源当前不可用，请检查启用和授权状态。") }
            do {
                let result = try await userSource()
                onStatus?("已使用手动选择的解析音源；实际音质及播放授权由平台决定。")
                return result
            } catch {
                try checkSourceTermination(error)
                onStatus?("手动选择的解析音源失败：" + safeSummary(error))
                throw error
            }
        }
        if resource.isPreview {
            onStatus?("平台仅返回试听，正在尝试已配置的备用来源。")
            do {
                return try await fallback(prefersUserSource: false, userSource: userSource,
                                          match: match, original: NeteaseError.unavailable, onStatus: onStatus)
            } catch {
                try checkSourceTermination(error)
                onStatus?("备用来源未成功，保留平台试听：" + safeSummary(error))
                return resource
            }
        }
        return resource
    }

    @MainActor private static func fallback(
        prefersUserSource: Bool,
        userSource: (() async throws -> PlaybackResource)?,
        match: (() async throws -> PlaybackResource)?, original: Error,
        onStatus: Status?
    ) async throws -> PlaybackResource {
        if prefersUserSource {
            guard let userSource else { throw MusicError.unsupported("所选音源当前不可用，请检查启用和授权状态。") }
            let result = try await userSource()
            onStatus?("已使用手动选择的解析音源；实际音质及播放授权由平台决定。")
            return result
        }
        var failure = original
        if let userSource {
            do {
                let result = try await userSource()
                onStatus?("已使用受信任的自定义音源；实际音质及播放授权由来源决定。")
                return result
            } catch {
                try checkSourceTermination(error)
                failure = error
                onStatus?("自定义音源未返回可用地址，正在尝试配置的匿名匹配服务。")
            }
        }
        try Task.checkCancellation()
        if let match {
            onStatus?("正在请求配置的 /song/url/match；不会发送网易云 Cookie。")
            do {
                let result = try await match()
                onStatus?("匹配服务已返回 HTTPS 音频地址；实际播放仍需由播放器验证。")
                return result
            } catch {
                try checkSourceTermination(error)
                onStatus?("备用匹配失败：" + safeSummary(error))
                throw error
            }
        }
        onStatus?("未启用可用的备用匹配服务；已停止自动回退。")
        throw failure
    }

    private static func safeSummary(_ error: Error) -> String {
        if let value = error as? EnhancedMatchFailure { return value.localizedDescription ?? "匹配服务错误" }
        if let value = error as? NeteaseError { return value.localizedDescription ?? "网易云请求失败" }
        if let value = error as? SourceFailure { return value.localizedDescription ?? "自定义音源失败" }
        if let value = error as? MusicError { return value.localizedDescription ?? "播放失败" }
        return "请求未完成；未记录服务端原文或地址。"
    }

    private static func checkSourceTermination(_ error: Error) throws {
        try Task.checkCancellation()
        if error is CancellationError || (error as? SourceFailure) == .cancelled { throw CancellationError() }
        if (error as? SourceFailure) == .busy { throw error }
    }
}
