#!/bin/bash
set -euo pipefail
CORE=(app/TingFlow/Core/Models.swift app/TingFlow/Core/PlaybackResource.swift app/TingFlow/Playback/ListeningSession.swift app/TingFlow/Core/ServerArtworkCache.swift app/TingFlow/Core/ServerArtworkDiagnostic.swift)
NCM=(app/TingFlow/Netease/NeteaseModels.swift app/TingFlow/Netease/NeteaseAudioPolicy.swift app/TingFlow/Netease/NeteasePlaybackDiagnostic.swift app/TingFlow/Netease/NeteaseCloudPolicy.swift app/TingFlow/Netease/NeteaseHistoryPolicy.swift app/TingFlow/Netease/NeteaseCrypto.swift app/TingFlow/Netease/NeteaseXEAPI.swift app/TingFlow/Netease/NeteaseXEAPISession.swift app/TingFlow/Netease/NeteaseWire.swift app/TingFlow/Netease/NeteaseClient.swift app/TingFlow/Netease/SongCommentModels.swift)
EMBY=(app/TingFlow/Emby/EmbyClient.swift app/TingFlow/Emby/EmbyPaging.swift app/TingFlow/Emby/EmbyPlaybackDiagnostic.swift app/TingFlow/Emby/EmbyStore.swift)
SOURCES=(app/TingFlow/Sources/SourceModels.swift app/TingFlow/Sources/SourceSelection.swift app/TingFlow/Sources/SourceHTTP.swift app/TingFlow/Sources/SourceRuntime.swift app/TingFlow/Sources/SourceStore.swift)
TMP=${RUNNER_TEMP:-/tmp}
python3 scripts/check_transitions.py
# Unlike the pure envelope executable below, this compiles the actual MediaToolbox callbacks.
# Release app build/link remains a separate required public Actions gate.
IOS_SDK=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc -swift-version 5 -sdk "$IOS_SDK" -target arm64-apple-ios16.0 -typecheck app/TingFlow/Playback/PlaybackTransition.swift app/TingFlow/Playback/BeatTransitionAnalysis.swift app/TingFlow/Playback/PlaybackOnsetEnvelope.swift app/TingFlow/Playback/PlaybackOnsetTap.swift
node --check app/TingFlow/Sources/SourceBootstrap.js
xcrun swiftc -swift-version 5 app/TingFlow/Sources/SourceFileImport.swift app/TingFlow/Sources/SourceImportSession.swift tests/SourceImportLifecycleChecks.swift -o "$TMP/source-import-lifecycle-checks"
"$TMP/source-import-lifecycle-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/ServerArtworkDiagnostic.swift app/TingFlow/Core/ServerArtworkCache.swift tests/ServerArtworkCacheChecks.swift -o "$TMP/server-artwork-cache-checks"
"$TMP/server-artwork-cache-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/PublicArtworkCache.swift tests/PublicArtworkCacheChecks.swift -o "$TMP/public-artwork-cache-checks"
"$TMP/public-artwork-cache-checks"
xcrun --sdk iphoneos swiftc -swift-version 5 -sdk "$IOS_SDK" -target arm64-apple-ios16.0 -typecheck app/TingFlow/Core/Models.swift app/TingFlow/Core/PublicArtworkCache.swift app/TingFlow/UI/ArtworkLoader.swift
xcrun swiftc -swift-version 5 "${CORE[@]}" "${EMBY[@]}" app/TingFlow/Subsonic/SubsonicClient.swift app/TingFlow/Subsonic/SubsonicStore.swift tests/ServerArtworkTransportChecks.swift -o "$TMP/server-artwork-transport-checks"
"$TMP/server-artwork-transport-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" app/TingFlow/Subsonic/SubsonicClient.swift app/TingFlow/Subsonic/SubsonicStore.swift tests/ServerArtworkDiagnosticChecks.swift -o "$TMP/server-artwork-diagnostic-checks"
"$TMP/server-artwork-diagnostic-checks"
node tests/NeteaseVectors.js
node tests/NeteaseXEAPIVectors.js --check
xcrun swiftc -swift-version 5 app/TingFlow/Netease/NeteaseXEAPI.swift tests/NeteaseXEAPIChecks.swift -lz -o "$TMP/netease-xeapi-checks"
"$TMP/netease-xeapi-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz tests/NeteaseXEAPIServerFixture.swift tests/NeteaseXEAPITransportChecks.swift -o "$TMP/netease-xeapi-transport-checks"
"$TMP/netease-xeapi-transport-checks"
cat app/TingFlow/Core/Models.swift tests/ModelChecks.swift > "$TMP/TingFlowModelChecks.swift"
swift "$TMP/TingFlowModelChecks.swift"
cat app/TingFlow/Playback/PlaybackPolicy.swift tests/PlaybackChecks.swift > "$TMP/TingFlowPlaybackChecks.swift"
swift "$TMP/TingFlowPlaybackChecks.swift"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz tests/NeteaseChecks.swift -o "$TMP/netease-checks"
"$TMP/netease-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" app/TingFlow/Sources/SourceModels.swift app/TingFlow/Netease/EnhancedMatchClient.swift app/TingFlow/Netease/NeteasePlaybackResolver.swift -lz tests/EnhancedMatchChecks.swift -o "$TMP/enhanced-match-checks"
"$TMP/enhanced-match-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz app/TingFlow/Netease/NeteaseQRWindow.swift app/TingFlow/Netease/NeteaseStore.swift tests/NeteaseFlowFixture.swift tests/NeteaseFlowChecks.swift -o "$TMP/netease-flow-checks"
"$TMP/netease-flow-checks"
cat "${CORE[@]}" app/TingFlow/Emby/EmbyClient.swift tests/EmbyChecks.swift > "$TMP/TingFlowEmbyChecks.swift"
swift "$TMP/TingFlowEmbyChecks.swift"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${EMBY[@]}" tests/EmbyPagingFixture.swift tests/EmbyPagingChecks.swift -o "$TMP/emby-paging-checks"
"$TMP/emby-paging-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${EMBY[@]}" tests/EmbyPagingFixture.swift tests/EmbyPlaybackChecks.swift -o "$TMP/emby-playback-checks"
"$TMP/emby-playback-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Netease/NeteaseQRWindow.swift app/TingFlow/Emby/EmbyPlaybackDiagnostic.swift tests/QRPlaybackChecks.swift -o "$TMP/qr-playback-checks"
"$TMP/qr-playback-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" app/TingFlow/Sources/SourceModels.swift app/TingFlow/Sources/SourceHostSuggestions.swift tests/SourceChecks.swift -o "$TMP/source-checks"
"$TMP/source-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${SOURCES[@]}" tests/SourceRuntimeChecks.swift -o "$TMP/source-runtime-checks"
"$TMP/source-runtime-checks" app/TingFlow/Sources/SourceBootstrap.js
xcrun swiftc -swift-version 5 "${CORE[@]}" app/TingFlow/Subsonic/SubsonicClient.swift tests/SubsonicChecks.swift -o "$TMP/subsonic-checks"
"$TMP/subsonic-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" app/TingFlow/Subsonic/SubsonicClient.swift app/TingFlow/Subsonic/SubsonicStore.swift tests/SubsonicFlowFixture.swift tests/SubsonicFlowChecks.swift -o "$TMP/subsonic-flow-checks"
"$TMP/subsonic-flow-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Updates/UpdatePolicy.swift tests/UpdateChecks.swift -o "$TMP/update-checks"
"$TMP/update-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz app/TingFlow/Netease/NeteaseQRWindow.swift app/TingFlow/Netease/NeteaseStore.swift tests/NeteaseFlowFixture.swift tests/NeteaseXEAPIServerFixture.swift tests/NeteaseQualityFixture.swift tests/NeteaseQualityChecks.swift -o "$TMP/netease-quality-checks"
"$TMP/netease-quality-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Playback/NowPlayingArtworkPolicy.swift tests/NowPlayingArtworkChecks.swift -o "$TMP/now-playing-artwork-checks"
"$TMP/now-playing-artwork-checks"
xcrun swiftc -swift-version 5 -parse-as-library tests/NowPlayingSessionChecks.swift -o "$TMP/now-playing-session-checks"
"$TMP/now-playing-session-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Sources/SourceMatchPolicy.swift tests/SourceMatchChecks.swift -o "$TMP/source-match-checks"
"$TMP/source-match-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${SOURCES[@]}" app/TingFlow/Sources/SourceFileImport.swift tests/SourceFileImportChecks.swift -o "$TMP/source-file-import-checks"
"$TMP/source-file-import-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz app/TingFlow/Netease/NeteaseQRWindow.swift app/TingFlow/Netease/NeteaseStore.swift tests/NeteaseCloudFixture.swift tests/NeteaseCloudChecks.swift -o "$TMP/netease-cloud-checks"
"$TMP/netease-cloud-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Playback/ListeningSession.swift tests/ListeningSessionChecks.swift -o "$TMP/listening-checks"
"$TMP/listening-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz tests/NeteaseHistoryPolicyChecks.swift -o "$TMP/netease-history-policy-checks"
"$TMP/netease-history-policy-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz app/TingFlow/Netease/NeteaseQRWindow.swift app/TingFlow/Netease/NeteaseStore.swift tests/NeteaseCloudFixture.swift tests/NeteaseHistoryFlowChecks.swift -o "$TMP/netease-history-flow-checks"
"$TMP/netease-history-flow-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Netease/NeteasePlaylistLoadController.swift tests/NeteasePlaylistLoadChecks.swift -o "$TMP/playlist-load-checks"
"$TMP/playlist-load-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz app/TingFlow/Netease/NeteaseQRWindow.swift app/TingFlow/Netease/NeteaseStore.swift tests/NeteaseFlowFixture.swift tests/NeteasePlaylistTransportChecks.swift -o "$TMP/playlist-transport-checks"
"$TMP/playlist-transport-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Services/ExternalMetadata.swift tests/ExternalMetadataChecks.swift -o "$TMP/external-metadata-checks"
"$TMP/external-metadata-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Core/SearchAggregationPolicy.swift app/TingFlow/Services/CatalogArtworkMapping.swift tests/SearchPolicyChecks.swift -o "$TMP/search-policy-checks"
"$TMP/search-policy-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Sources/SourceModels.swift app/TingFlow/Sources/SourceSelection.swift tests/SourceSelectionChecks.swift -o "$TMP/source-selection-checks"
"$TMP/source-selection-checks"
python3 scripts/check_search_comments.py
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Core/SearchAggregationPolicy.swift app/TingFlow/Core/Stores.swift tests/SearchStoreChecks.swift -o "$TMP/search-store-checks"
"$TMP/search-store-checks"
python3 scripts/check_integration.py
python3 scripts/check_kugou.py --native
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Core/PlaybackResource.swift app/TingFlow/Netease/NeteaseModels.swift app/TingFlow/Netease/NeteaseAudioPolicy.swift app/TingFlow/Netease/NeteasePlaybackDiagnostic.swift app/TingFlow/Netease/SongCommentModels.swift tests/SongCommentFixture.swift tests/SongCommentMappingChecks.swift -o "$TMP/song-comment-mapping-checks"
"$TMP/song-comment-mapping-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Core/Models.swift app/TingFlow/Core/PlaybackResource.swift app/TingFlow/Netease/NeteaseModels.swift app/TingFlow/Netease/NeteaseAudioPolicy.swift app/TingFlow/Netease/NeteasePlaybackDiagnostic.swift app/TingFlow/Netease/SongCommentModels.swift app/TingFlow/Netease/SongCommentStore.swift tests/SongCommentFixture.swift tests/SongCommentStoreChecks.swift -o "$TMP/song-comment-store-checks"
"$TMP/song-comment-store-checks"
xcrun swiftc -swift-version 5 "${CORE[@]}" "${NCM[@]}" -lz app/TingFlow/Netease/NeteaseQRWindow.swift app/TingFlow/Netease/NeteaseStore.swift tests/SongCommentFixture.swift tests/SongCommentTransportFixture.swift tests/SongCommentTransportChecks.swift -o "$TMP/song-comment-transport-checks"
"$TMP/song-comment-transport-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Playback/PlaybackTransition.swift app/TingFlow/Playback/BeatTransitionAnalysis.swift app/TingFlow/Playback/PlaybackOnsetEnvelope.swift tests/PlaybackTransitionChecks.swift -o "$TMP/playback-transition-checks"
"$TMP/playback-transition-checks"
xcrun swiftc -swift-version 5 app/TingFlow/Playback/PlaybackTransition.swift app/TingFlow/Playback/BeatTransitionAnalysis.swift app/TingFlow/Playback/PlaybackOnsetEnvelope.swift tests/PlaybackOnsetTapChecks.swift -o "$TMP/playback-onset-envelope-checks"
"$TMP/playback-onset-envelope-checks"
