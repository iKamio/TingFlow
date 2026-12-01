#!/usr/bin/env python3
"""Offline source contracts only: never a substitute for native/device tests."""
from pathlib import Path
import json, plistlib
ROOT = Path(__file__).resolve().parents[1]
checks = 0

def text(path):
    return (ROOT / path).read_text()

def require(value, label):
    global checks
    if not value:
        raise AssertionError(label)
    checks += 1

content = text('app/TingFlow/ContentView.swift')
stores = {'emby': ('Emby/EmbyStore.swift', 'oldValue !== auth'),
          'subsonic': ('Subsonic/SubsonicStore.swift', 'oldValue !== auth'),
          'netease': ('Netease/NeteaseStore.swift', 'oldValue !== client'),
          'kugou': ('Kugou/KugouStore.swift', 'oldValue != credential')}
for name, (path, guard) in stores.items():
    source = text('app/TingFlow/' + path)
    require('@Published private(set) var playbackContextID = UUID()' in source,
            name + ': observable random epoch')
    require(guard + ' { playbackContextID = UUID() }' in source,
            name + ': replacement invalidates epoch')
    require('.onChange(of: ' + name + '.playbackContextID) { _ in player.transitionResolutionContextDidChange() }' in content,
            name + ': epoch reaches transition cancellation')
require('if player.queue.contains(where: { $0.platform == platform }) { player.stop() }' in content,
        'existing account-scope playback stop is preserved')
project = text('project.yml')
require('UIBackgroundModes:\n          - audio' in project, 'background audio declaration')
require('PRODUCT_BUNDLE_IDENTIFIER: com.ikamio.tingflow' in project, 'stable application identity')
player = text('app/TingFlow/Playback/PlayerStore.swift')
for marker in ('try audio.setCategory(.playback', 'try audio.setActive(true)',
               'private let nowPlayingInfoCenter = MPNowPlayingInfoCenter.default()',
               'private let remoteCommandCenter = MPRemoteCommandCenter.shared()',
               'nowPlayingInfoCenter.nowPlayingInfo = info', 'bind(center.playCommand)',
               'bind(center.pauseCommand)', 'bind(center.nextTrackCommand)'):
    require(marker in player, 'preserved media ownership contract: ' + marker)
require('UIApplication.shared.beginReceivingRemoteControlEvents()' in player and
        'UIApplication.shared.endReceivingRemoteControlEvents()' in player and
        'nowPlayingInfoCenter.nowPlayingInfo = nil' in player,
        'balanced app-level remote event and metadata lifecycle')
require('MPNowPlayingSession(' not in player and 'nowPlayingSession.' not in player,
        'no stale per-player Now Playing session wiring')
nav = text('ui-tests/NavigationSmokeTests.swift')
require('testBackgroundReturnPreservesCurrentSongAndPlayerNavigation' in nav and
        'app.activate()' in nav and 'runningBackground' in nav,
        'native app re-entry regression exists (not proof of OS media-card tap)')
native = text('scripts/check_native.sh')
for filename in ('check_search_comments.py', 'SearchStoreChecks.swift', 'check_kugou.py --native',
                 'check_transitions.py', 'check_integration.py', 'PlaybackOnsetTap.swift',
                 'SongCommentTransportChecks.swift', 'SourceImportLifecycleChecks.swift',
                 'NowPlayingSessionChecks.swift'):
    require(filename in native, 'required native gate: ' + filename)
workflow = text('.github/workflows/ios.yml')
subsonic = text('app/TingFlow/Subsonic/SubsonicViews.swift')
subsonic_loader = text('app/TingFlow/Playback/AuthenticatedAudioLoader.swift')
playback_policy = text('app/TingFlow/Playback/PlaybackPolicy.swift')
require('for a redirect' not in subsonic_loader and 'completionHandler(nil) // Reject ALL redirects' in subsonic_loader,
        'authenticated audio never forwards credentials to a redirect target')
require('最终 HTTPS 服务根地址' in subsonic and '反向代理路径前缀' in subsonic and 'ping 成功不代表' in subsonic,
        'Navidrome setup explains final base URL and stream redirect limitation')
require('已拒绝服务器重定向' in playback_policy or '为保护服务器凭据' in playback_policy,
        'redirect failure remains actionable and fail-closed')
source_suggestions = text('app/TingFlow/Sources/SourceHostSuggestions.swift')
source_ui = text('app/TingFlow/Sources/SourceManagerView.swift')
require('SourceHostSuggestions.extract' in source_ui and 'source.isTrusted' in source_ui and
        '尚未授权' in source_ui and 'try store.trust(source.id, hosts: hostText)' in source_ui,
        'new-source host hints are visible but explicit trust is required')
require('!labels.allSatisfy' in text('app/TingFlow/Sources/SourceModels.swift') and
        'Int(script[portRange]) == 443' in source_suggestions,
        'host suggestions stay HTTPS/public-domain constrained')
kugou_client = text('app/TingFlow/Kugou/KugouClient.swift')
kugou_ui = text('app/TingFlow/Kugou/KugouViews.swift')
require('func tracks(_ credential:' in kugou_client and 'func playback(' not in kugou_client,
        'Kugou QR/list does not invent a built-in stream endpoint')
require('选择酷狗播放音源' in kugou_ui and '支持酷狗 musicUrl' in kugou_ui,
        'Kugou library provides an explicit authorized parser path')
require('case .kugou:\n                        // KuGou login supplies the read-only library' in content and
        'guard let sources, sources.hasEnabledSources else' in content and
        'guard useSources, let sources, sources.hasEnabledSources' not in content,
        'Kugou source playback is independent from NetEase fallback toggle')
resolver = text('app/TingFlow/Netease/NeteasePlaybackResolver.swift')
require('NeteasePlaybackSafety.allowsSourceFallback(after: error)' in resolver and
        '未尝试备用匹配' in resolver and 'onStatus?("正在请求配置的 /song/url/match' in resolver and
        'safeSummary(_ error: Error)' in resolver,
        'match is observable and remains limited to allowed unavailable/preview cases')
player_errors = player
require('source.hasPrefix("api-enhanced · ")' in player_errors and
        '支持 HTTPS Range 的代理地址' in player_errors and 'currentResource?.sourceLabel' in player_errors,
        'api-enhanced redirect/range failures point to safe service-side proxy settings')
selection_view = text('app/TingFlow/Sources/SourceSelectionView.swift')
require('改用自动音源并重试此曲' in selection_view and
        'store.selection = .automatic' in selection_view and
        'source-auto-fallback-replay' in selection_view,
        'a failed manual parser can be explicitly retried across trusted enabled sources')
nowplaying = text('app/TingFlow/UI/NowPlayingView.swift')
require('选择播放音源 / 查看失败原因' in nowplaying and
        'player-source-failure-details' in nowplaying and
        'SourceSelectionView(store: sources)' in nowplaying,
        'selected-source playback errors have an in-player route to exact per-source attempts')
artwork_ui = text('app/TingFlow/UI/ServerCollectionArtwork.swift')
require('if showsStatus && diagnostic != nil' in artwork_ui and
        'accessibilityID + ".diagnostic"' in artwork_ui,
        'detail cover diagnostics remain accessible after a successful retry; rows have no diagnosis action')
comment_models = text('app/TingFlow/Netease/SongCommentModels.swift')
comment_view = text('app/TingFlow/Netease/SongCommentsView.swift')
require('avatarURL: NeteaseMapping.artworkURL(user["avatarUrl"] as? String)' in comment_models and
        'ArtworkLoader.shared.data(url)' in comment_view and '.task(id: url)' in comment_view,
        'comment avatars use official host validation, shared cache and task cancellation')
require('UIPolishFixture.url("a")' in comment_view and
        'scenario == "noavatar" ? nil' in comment_view,
        'comment UI tests use local-only image and missing-avatar scenarios')
require('continue-on-error:' not in workflow, 'no weakened CI failure semantics')
for marker in ('id: native-checks', 'id: release-build', 'id: ui-tests',
               'if: always()', 'build/NativeUI.xcresult', 'VERIFICATION_STATUS.json'):
    require(marker in workflow, 'verification evidence contract: ' + marker)
require('TingFlow-unsigned-' in workflow and 'Unsigned IPA; self-signing required.' in workflow and
        'VERIFICATION_STATUS.json' in workflow and 'if: github.event_name == \'push\' || inputs.run_tests' in workflow,
        'unsigned package and native-test status remain separately reported')
plist = ROOT / 'app/TingFlow/Info.plist'
if plist.exists():
    info = plistlib.loads(plist.read_bytes())
    require('audio' in info.get('UIBackgroundModes', []), 'generated app background mode')
    require(not info.get('UIFileSharingEnabled', False), 'Release file sharing remains disabled')
    require(not info.get('NSAppTransportSecurity', {}).get('NSAllowsArbitraryLoads', False),
            'Release arbitrary network loads remain disabled')
print(f'PASS: {checks} offline integration source contracts')
print('No Swift compilation, simulator/device media-card tap, account request or audio validation was performed.')
