import SwiftUI

/// Full-screen player: a large cover on a backdrop tinted by it, the transport, and buttons for
/// lyrics, output and the queue. On a wide screen (iPad / Mac Catalyst) lyrics or the queue open
/// beside the player; on iPhone they open as sheets. The album's details follow below.
struct PlayerView: View {
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var artwork: ArtworkStore
    @EnvironmentObject private var playlists: PlaylistManager
    @Environment(\.dismiss) private var dismiss
    var onShowQueue: (() -> Void)? = nil

    @State private var isLoading = false
    @State private var draggingUpcoming: Int?
    @State private var artist: String?
    @State private var album: String?
    @State private var year: String?
    @State private var genre: String?
    @State private var sampleRate: Double?
    @State private var isPlaying = false
    @State private var currentTime: TimeInterval = 0
    @State private var duration: TimeInterval = 0
    @State private var canGoPrevious = false
    @State private var canGoNext = false
    @State private var isShuffled = false
    @State private var repeatMode: RepeatMode = .off

    /// Local scrub position while the user is dragging the slider.
    @State private var scrubTime: Double = 0
    @State private var isScrubbing = false
    @State private var trackToAdd: Track?
    /// The same from inside the queue sheet, which has to present it itself.
    @State private var queueTrackToAdd: Track?
    /// True when there's room for the two-pane (artwork + Up Next) layout. Based
    /// on actual width, since an iPad sheet reports a compact size class.
    @State private var isWide = false
    /// Whether the Apple Music Catalog details panel is expanded.
    @State private var detailsExpanded = false

    private enum Panel { case lyrics, queue }
    /// What's open beside the player on a wide screen.
    @State private var panel: Panel? = .queue
    @State private var showingLyrics = false
    @State private var showingQueue = false
    /// The colour of the current cover, behind everything.
    @State private var coverColor = ArtworkTheme.fallback

    private var cover: UIImage? { player.currentTrack.flatMap { artwork.image(for: $0) } }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Capsule()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 40, height: 5)
                    .padding(.top, 8)

                if isWide {
                    HStack(spacing: 32) {
                        nowPlayingColumn(size: CGSize(width: panel == nil ? 560 : min(geo.size.width * 0.42, 500),
                                                      height: geo.size.height - 45))
                            .frame(width: panel == nil ? 560 : min(geo.size.width * 0.42, 500))
                        if let panel {
                            Group {
                                switch panel {
                                case .lyrics: lyricsContent
                                case .queue: queueColumn.padding(16)
                                }
                            }
                            .frame(maxWidth: 680, maxHeight: .infinity)
                            .background(Color.black.opacity(0.28))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            // Clear of the close button.
                            .padding(.top, 36)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.easeInOut(duration: 0.25), value: panel)
                } else {
                    nowPlayingColumn(size: CGSize(width: geo.size.width - 52, height: geo.size.height - 13))
                        .padding(.horizontal, 26)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { isWide = geo.size.width > 680 }
            .onChange(of: geo.size.width) { _, width in isWide = width > 680 }
        }
        .foregroundStyle(.white)
        .background { PlayerBackdrop(color: coverColor) }
        // A new cover recolours the backdrop; until it arrives the last colour stays.
        .task(id: cover.map { ObjectIdentifier($0) }) {
            guard let cover, let color = await ArtworkTheme.color(of: cover) else { return }
            coverColor = color
        }
        // An always-present close control: Mac Catalyst sheets don't swipe to
        // dismiss and show no drag indicator, so without this the full player
        // can't be closed. Esc / ⌘W also dismiss it.
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
        }
        .environment(\.colorScheme, .dark)
        .presentationDragIndicator(.hidden)
        .sheet(isPresented: $showingLyrics) {
            panelSheet("Lyrics", isPresented: $showingLyrics) { lyricsContent }
        }
        .sheet(isPresented: $showingQueue) {
            panelSheet("Queue", isPresented: $showingQueue) { queueColumn.padding() }
                .sheet(item: $queueTrackToAdd) { track in
                    AddToPlaylistView(track: track)
                }
        }
        .sheet(item: $trackToAdd) { track in
            AddToPlaylistView(track: track)
        }
        .onAppear { refreshFromPlayer() }
        .onReceive(player.objectWillChange) { _ in
            Task { @MainActor in refreshFromPlayer() }
        }
    }

    // MARK: - Now Playing (left)

    /// The player fills the height it's given; the album's details follow when scrolled.
    private func nowPlayingColumn(size: CGSize) -> some View {
        let compact = size.height < 620
        // The controls under the cover take about this much; the cover gets the rest.
        let art = min(size.width - 8, max(150, size.height - (compact ? 330 : 380)), 460)
        return ScrollView {
            VStack(spacing: compact ? 12 : 20) {
                Spacer(minLength: 0)
                PlayerCover(image: cover, size: art, isPlaying: isPlaying, isLoading: isLoading)
                infoRow
                scrubber
                transportControls
                actionRow
                Spacer(minLength: 0)
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity, minHeight: max(0, size.height))

            VStack(spacing: 16) {
                catalogSummary
                catalogDetails
            }
            .frame(maxWidth: 520)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    /// Lyrics and queue in a sheet of their own (iPhone).
    private func panelSheet<Content: View>(_ title: LocalizedStringKey, isPresented: Binding<Bool>,
                                           @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { isPresented.wrappedValue = false }
                    }
                }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Apple Music Catalog details

    /// The core catalog fields, shown directly on the detail screen.
    @ViewBuilder
    private var catalogSummary: some View {
        if let info = player.currentCatalogInfo, info.hasDisplayableDetails {
            VStack(alignment: .leading, spacing: 6) {
                detailRow("Album", info.albumTitle)
                detailRow("Artist", info.artistName)
                detailRow("Genre", info.genres.isEmpty ? nil : info.genres.joined(separator: ", "))
                detailRow("Released", releasedText(info))
                detailRow("Tracks", info.trackCount.map { String($0) })
                detailRow("Label", info.recordLabel)

                Label("via \(info.source)",
                      systemImage: info.source == "file tags" ? "doc.text" : "music.note")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 4)
        }
    }

    /// The track's lyrics. Time-synced lyrics follow playback (tap a line to play from
    /// there); plain lyrics are shown as text.
    @ViewBuilder
    private var lyricsContent: some View {
        if let info = player.currentCatalogInfo, let plain = info.lyrics, !plain.isEmpty {
            if let lines = info.syncedLyrics, !lines.isEmpty {
                SyncedLyricsView(lines: lines, time: currentTime) { time in
                    Haptics.tap()
                    Task { @MainActor in player.seek(to: time) }
                }
                .id(player.currentTrack?.id)
            } else {
                ScrollView {
                    Text(verbatim: plain)
                        .font(.title3.weight(.medium))
                        .lineSpacing(8)
                        .foregroundStyle(.white.opacity(0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(24)
                }
            }
        } else {
            EmptyStateView(title: "No Lyrics", systemImage: "quote.bubble",
                           message: "No lyrics were found for this track.")
        }
    }

    /// The longer fields (rating, copyright, description), tucked into a
    /// collapsible panel so they don't crowd the screen.
    @ViewBuilder
    private var catalogDetails: some View {
        if let info = player.currentCatalogInfo, Self.hasExtended(info) {
            DisclosureGroup(isExpanded: $detailsExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    detailRow("Rating", info.contentRating)
                    detailRow("Copyright", info.copyright)
                    detailParagraph("About", info.editorialNotes)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            } label: {
                Label("More Info", systemImage: "info.circle")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(.secondary)
            .padding(.horizontal, 4)
        }
    }

    /// Whether the collapsible panel has anything beyond the always-shown summary.
    private static func hasExtended(_ info: MusicKitCatalog.AlbumInfo) -> Bool {
        info.contentRating != nil || info.copyright != nil
            || info.editorialNotes != nil
    }

    @ViewBuilder
    private func detailRow(_ label: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .leading)
                Text(value)
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func detailParagraph(_ label: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func releasedText(_ info: MusicKitCatalog.AlbumInfo) -> String? {
        if let date = info.releaseDate {
            return Self.releaseDateFormatter.string(from: date)
        }
        return info.year
    }

    private static let releaseDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private var infoRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                titleText
                    .font(.title3.bold())
                    .lineLimit(1)
                if let artist {
                    Text(verbatim: artist)
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
                // Shown only when the fuller catalog summary isn't (it would repeat
                // the album/year/genre otherwise).
                if player.currentCatalogInfo == nil, let albumYear = albumYearText {
                    Text(albumYear)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                formatBadges
            }
            Spacer(minLength: 0)

            if let track = player.currentTrack {
                Button {
                    Haptics.tap()
                    playlists.toggleFavorite(track)
                } label: {
                    PlayerRoundIcon(systemImage: playlists.isFavorite(track) ? "star.fill" : "star",
                                    color: playlists.isFavorite(track) ? .yellow : .white)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(playlists.isFavorite(track) ? "Remove from Favorites" : "Add to Favorites")

                Menu {
                    Button {
                        trackToAdd = track
                    } label: {
                        Label("Add to Playlist", systemImage: "text.badge.plus")
                    }
                    Button(role: playlists.isFavorite(track) ? .destructive : nil) {
                        playlists.toggleFavorite(track)
                    } label: {
                        Label(playlists.isFavorite(track) ? "Remove from Favorites" : "Add to Favorites",
                              systemImage: playlists.isFavorite(track) ? "star.slash" : "star")
                    }
                } label: {
                    PlayerRoundIcon(systemImage: "ellipsis")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More")
            }
        }
    }

    /// A track's title is shown as is; only the placeholder is translated.
    private var titleText: Text {
        if let track = player.currentTrack { return Text(verbatim: track.title) }
        return Text("Not Playing")
    }

    /// The track's rate, and whether the output runs at it.
    @ViewBuilder
    private var formatBadges: some View {
        if player.currentTrack != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let label = player.dopLabel.map({ "\($0) DoP" }) ?? player.dsdPCMLabel
                    ?? sampleRate.map({ AudioFormatReader.formatSampleRate($0) }) {
                    Text(verbatim: label)
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                }
                rateMatchBadge
            }
        }
    }

    /// Album title, release year, and genre, shown small below the title when
    /// known (year/genre may come from the Apple Music Catalog).
    private var albumYearText: String? {
        let parts = [album, year, genre].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var scrubberMax: Double {
        max(duration.isFinite ? duration : 0, 0.1)
    }

    private var displayedTime: Double {
        let time = isScrubbing ? scrubTime : currentTime
        guard time.isFinite else { return 0 }
        return min(max(time, 0), scrubberMax)
    }

    /// The position bar with elapsed and remaining time; drag to seek.
    private var scrubber: some View {
        let known = duration.isFinite && duration > 0
        return VStack(spacing: 2) {
            SlimBar(fraction: displayedTime / scrubberMax, label: "Position", isEnabled: known) { value in
                isScrubbing = true
                scrubTime = value * scrubberMax
            } onRelease: { value in
                let target = value * scrubberMax
                isScrubbing = false
                currentTime = target
                Haptics.tap()
                Task { @MainActor in player.seek(to: target) }
            }
            HStack {
                Text(verbatim: timeString(displayedTime))
                Spacer()
                Text(verbatim: known ? "-" + timeString(max(0, duration - displayedTime)) : "--:--")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    /// Shuffle · prev · play · next · repeat, matching Apple Music's transport row.
    private var transportControls: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.tap()
                Task { @MainActor in player.toggleShuffle() }
            } label: {
                modeIcon("shuffle", isOn: isShuffled)
            }
            .accessibilityLabel("Shuffle")
            .accessibilityAddTraits(isShuffled ? .isSelected : [])
            Spacer(minLength: 0)
            Button {
                Haptics.tap()
                Task { @MainActor in player.previous() }
            } label: {
                transportIcon("backward.fill", size: 30)
            }
            .disabled(!canGoPrevious)
            .opacity(canGoPrevious ? 1 : 0.35)
            .accessibilityLabel("Previous Track")
            Spacer(minLength: 0)
            if isLoading {
                // Preparing the track — a spinner you can tap to give up (e.g. the music
                // server can't be reached from this network).
                Button { Haptics.tap(); Task { @MainActor in player.cancelLoading() } } label: {
                    ZStack {
                        ProgressView().controlSize(.large).tint(.white)
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                    }
                    .frame(width: 64, height: 60)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Cancel loading")
            } else {
                Button {
                    Haptics.tap()
                    Task { @MainActor in player.togglePlayPause() }
                } label: {
                    transportIcon(isPlaying ? "pause.fill" : "play.fill", size: 50)
                }
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
            }
            Spacer(minLength: 0)
            Button {
                Haptics.tap()
                Task { @MainActor in player.next() }
            } label: {
                transportIcon("forward.fill", size: 30)
            }
            .disabled(!canGoNext)
            .opacity(canGoNext ? 1 : 0.35)
            .accessibilityLabel("Next Track")
            Spacer(minLength: 0)
            Button {
                Haptics.tap()
                Task { @MainActor in player.cycleRepeatMode() }
            } label: {
                modeIcon(repeatMode == .one ? "repeat.1" : "repeat", isOn: repeatMode != .off)
            }
            .accessibilityLabel("Repeat")
            .accessibilityAddTraits(repeatMode != .off ? .isSelected : [])
        }
        .buttonStyle(PressScaleStyle())
    }

    private func transportIcon(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 64, height: 60)
            .contentShape(Rectangle())
    }

    private func modeIcon(_ name: String, isOn: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white.opacity(isOn ? 1 : 0.5))
            .frame(width: 36, height: 36)
            .background { if isOn { Circle().fill(Color.white.opacity(0.2)) } }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    /// Lyrics, where sound is sent (AirPlay), and the queue.
    private var actionRow: some View {
        HStack(spacing: 4) {
            Button {
                Haptics.tap()
                if isWide { panel = panel == .lyrics ? nil : .lyrics } else { showingLyrics = true }
            } label: {
                PlayerActionLabel(title: "Lyrics", systemImage: "quote.bubble", isOn: isWide && panel == .lyrics)
            }
            VStack(spacing: 3) {
                AudioRoutePickerButton(tint: UIColor.white.withAlphaComponent(0.7))
                    .frame(width: 44, height: 26)
                Text("Output")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            Button {
                Haptics.tap()
                if isWide { panel = panel == .queue ? nil : .queue } else { showingQueue = true }
            } label: {
                PlayerActionLabel(title: "Queue", systemImage: "list.bullet", isOn: isWide && panel == .queue)
            }
        }
        .buttonStyle(PressScaleStyle())
    }

    /// Whether the DAC runs at the track's own sample rate (no resampling by the system).
    @ViewBuilder
    private var rateMatchBadge: some View {
        if let reduction = player.rateReduction {
            Label("Reduced \(AudioFormatReader.formatSampleRate(reduction.from)) → \(AudioFormatReader.formatSampleRate(reduction.to)) · not bit-perfect",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
        } else if let output = player.outputSampleRate, let file = player.currentTrack?.sampleRate {
            if !player.isOutputRateMismatched {
                Label("Matches track · \(AudioFormatReader.formatSampleRate(output))", systemImage: "checkmark.seal.fill")
                    .font(.caption2)
                    .foregroundStyle(.green)
            } else if player.outputRoute?.canBeBitPerfect ?? true {
                Label("Output \(AudioFormatReader.formatSampleRate(output)) ≠ track \(AudioFormatReader.formatSampleRate(file))",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: - Up Next (right)

    /// Upcoming queue entries paired with their absolute index in the queue.
    private var upcoming: [(offset: Int, element: Track)] {
        let all = Array(player.queue.enumerated())
        guard let current = player.currentIndex else { return all.map { ($0.offset, $0.element) } }
        return all.filter { $0.offset > current }.map { ($0.offset, $0.element) }
    }

    private var queueColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Up Next")
                    .font(.headline)
                Spacer()
                Menu {
                    if let onShowQueue {
                        Button {
                            showingQueue = false
                            dismiss()
                            onShowQueue()
                        } label: {
                            Label("Show Full Queue", systemImage: "list.bullet")
                        }
                    }
                    Button(role: .destructive) {
                        let indices = upcoming.map { $0.offset }
                        Task { @MainActor in player.removeFromQueue(at: IndexSet(indices)) }
                    } label: {
                        Label("Clear Up Next", systemImage: "trash")
                    }
                    .disabled(upcoming.isEmpty)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            if upcoming.isEmpty {
                VStack {
                    Spacer()
                    Text("No upcoming tracks")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(upcoming, id: \.offset) { item in
                        HStack(spacing: 6) {
                            Button {
                                Task { @MainActor in player.play(at: item.offset) }
                            } label: {
                                queueRow(item.element)
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity, alignment: .leading)

                            upcomingRowMenu(item)

                            MoveUpDownButtons(
                                canMoveUp: item.offset > (upcoming.first?.offset ?? 0),
                                canMoveDown: item.offset < player.queue.count - 1,
                                moveUp: { Task { @MainActor in player.moveQueue(fromOffsets: IndexSet(integer: item.offset), toOffset: item.offset - 1) } },
                                moveDown: { Task { @MainActor in player.moveQueue(fromOffsets: IndexSet(integer: item.offset), toOffset: item.offset + 2) } }
                            )
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.secondary)
                                .frame(width: 30, height: 44)
                                .contentShape(Rectangle())
                                .reorderGrip(index: item.offset, dragging: $draggingUpcoming, title: item.element.title)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                        // Touch and hold, then drag to reorder; `item.offset` is the queue index.
                        .reorderDropTarget(index: item.offset, dragging: $draggingUpcoming) { from, to in
                            Task { @MainActor in player.moveQueue(fromOffsets: IndexSet(integer: from), toOffset: to) }
                        }
                    }
                    .onMove { source, destination in
                        moveUpcoming(from: source, to: destination)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func queueRow(_ track: Track) -> some View {
        HStack(spacing: 10) {
            queueArtwork(track)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).lineLimit(1)
                if let line = track.artistLine ?? track.album {
                    Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    /// Per-track actions for an upcoming queue entry (kept outside the play-tap
    /// area so it always opens).
    private func upcomingRowMenu(_ item: (offset: Int, element: Track)) -> some View {
        let track = item.element
        return Menu {
            Button {
                Task { @MainActor in player.play(at: item.offset) }
            } label: {
                Label("Play Now", systemImage: "play.fill")
            }
            Button { if showingQueue { queueTrackToAdd = track } else { trackToAdd = track } } label: {
                Label("Add to Playlist", systemImage: "text.badge.plus")
            }
            Button(role: playlists.isFavorite(track) ? .destructive : nil) {
                playlists.toggleFavorite(track)
            } label: {
                Label(playlists.isFavorite(track) ? "Remove from Favorites" : "Add to Favorites",
                      systemImage: playlists.isFavorite(track) ? "star.slash" : "star")
            }
            Divider()
            Button(role: .destructive) {
                Task { @MainActor in player.removeFromQueue(at: IndexSet(integer: item.offset)) }
            } label: {
                Label("Remove from Queue", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func queueArtwork(_ track: Track) -> some View {
        Group {
            if let img = artwork.image(for: track) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.secondary.opacity(0.12))
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    /// Maps a move within the upcoming sublist back to absolute queue indices.
    private func moveUpcoming(from source: IndexSet, to destination: Int) {
        let base = (player.currentIndex ?? -1) + 1
        let absoluteSource = IndexSet(source.map { $0 + base })
        let absoluteDestination = destination + base
        Task { @MainActor in
            player.moveQueue(fromOffsets: absoluteSource, toOffset: absoluteDestination)
        }
    }

    // MARK: - State

    private func refreshFromPlayer() {
        isLoading = player.isLoading
        artist = player.currentTrack?.artistLine
        album = player.currentTrack?.album
        year = player.currentTrack?.year
        genre = player.currentTrack?.genre
        sampleRate = player.currentTrack?.sampleRate
        isPlaying = player.isPlaying
        currentTime = player.currentTime
        duration = player.duration
        canGoPrevious = player.canGoPrevious
        canGoNext = player.canGoNext
        isShuffled = player.isShuffled
        repeatMode = player.repeatMode
    }

    private func timeString(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "0:00" }
        let total = Int(time)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Lyrics that follow playback: the line being sung is highlighted and kept in view,
/// and tapping a line plays from there.
private struct SyncedLyricsView: View {
    let lines: [LyricsLookup.Line]
    let time: TimeInterval
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        let current = LyricsLookup.lineIndex(in: lines, at: time)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(verbatim: line.text.isEmpty ? "♪" : line.text)
                            .font(.title2.bold())
                            .foregroundStyle(.white.opacity(index == current ? 1 : 0.35))
                            .scaleEffect(index == current ? 1 : 0.97, anchor: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { onSeek(line.time) }
                            .id(index)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 32)
                .animation(.easeOut(duration: 0.25), value: current)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current) { _, new in
                guard let new else { return }
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(new, anchor: .center) }
            }
            .onAppear {
                if let current { proxy.scrollTo(current, anchor: .center) }
            }
        }
    }
}
