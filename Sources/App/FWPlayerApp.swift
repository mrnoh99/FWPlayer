import SwiftUI

@main
struct FWPlayerApp: App {
    // @StateObject 로 두면 App 이 모든 @Published 변경(재생 시간 등)마다 다시 그려진다.
    // 객체는 한 번만 만들면 되므로 관찰하지 않는 보관함에 두고, 화면 쪽만 environmentObject 로 관찰한다.
    private let services: Services
    private var registry: SourceRegistry { services.registry }
    private var playlists: PlaylistManager { services.playlists }
    private var artwork: ArtworkStore { services.artwork }
    private var player: AudioPlayer { services.player }
    private var remoteServer: RemoteControlServer { services.remoteServer }
    @Environment(\.scenePhase) private var scenePhase
    /// 백그라운드에서는 화면을 비워 SwiftUI 갱신(CPU)을 0으로 만든다. 재생·연결은 그대로 둔다.
    /// (백그라운드 CPU 80%/60초 초과 시 iOS 가 앱을 종료한다)
    @State private var uiVisible = true

    init() {
        let registry = SourceRegistry()
        let playlists = PlaylistManager()
        let artwork = ArtworkStore()
        let player = AudioPlayer(registry: registry, playlists: playlists, artwork: artwork)
        services = Services(
            registry: registry, playlists: playlists, artwork: artwork, player: player,
            remoteServer: RemoteControlServer(player: player, registry: registry,
                                              playlists: playlists, artwork: artwork))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if uiVisible {
                    ContentView()
                        .environmentObject(registry)
                        .environmentObject(player)
                        .environmentObject(playlists)
                        .environmentObject(artwork)
                        .environmentObject(remoteServer)
                } else {
                    Color.black.ignoresSafeArea()
                }
            }
                .onAppear {
                    // 화면이 다시 나타날 때마다 실행되지 않도록 한 번만 시작한다
                    guard !services.started else { return }
                    services.started = true
                    registry.loadPersisted()
                    playlists.load()
                    remoteServer.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { uiVisible = false }
                    if phase == .active { uiVisible = true }
                }
        }
    }
}

/// 앱 전체가 공유하는 객체 보관함. ObservableObject 가 아니므로 App 이 변경을 구독하지 않는다.
private final class Services {
    let registry: SourceRegistry
    let playlists: PlaylistManager
    let artwork: ArtworkStore
    let player: AudioPlayer
    let remoteServer: RemoteControlServer
    var started = false
    init(registry: SourceRegistry, playlists: PlaylistManager, artwork: ArtworkStore,
         player: AudioPlayer, remoteServer: RemoteControlServer) {
        self.registry = registry; self.playlists = playlists; self.artwork = artwork
        self.player = player; self.remoteServer = remoteServer
    }
}
