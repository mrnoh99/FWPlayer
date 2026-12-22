import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The app's settings, one screen per subject, so the sidebar is left for music.
struct SettingsView: View {
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var remoteServer: RemoteControlServer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { OutputSettings() } label: {
                        SettingsRow(title: "Playback & Output", systemImage: "waveform", color: .blue,
                                    value: player.bitPerfectMode ? Text("Bit-Perfect") : nil)
                    }
                    NavigationLink { RemoteSettings() } label: {
                        SettingsRow(title: "Remote", systemImage: "av.remote.fill", color: .green,
                                    value: remoteServer.isListening ? Text("Discoverable") : Text("Not advertising"))
                    }
                    NavigationLink { LyricsSettings() } label: {
                        SettingsRow(title: "Lyrics", systemImage: "quote.bubble.fill", color: .pink)
                    }
                    NavigationLink { DiagnosticsSettings() } label: {
                        SettingsRow(title: "Diagnostics", systemImage: "stethoscope", color: .gray)
                    }
                }
                if player.outputRoute != nil {
                    Section("Output") { OutputStatusView() }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// A settings subject: a white symbol on a coloured tile, its name and current state.
private struct SettingsRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color
    var value: Text?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title)
            Spacer(minLength: 0)
            if let value {
                value.font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

private struct OutputSettings: View {
    @EnvironmentObject private var player: AudioPlayer

    var body: some View {
        List {
            Section {
                Toggle(isOn: $player.bitPerfectMode) {
                    Label("Bit-Perfect Mode", systemImage: "waveform")
                }
            } footer: {
                Text("Locks FWPlayer's volume at 100% so samples reach your DAC unaltered; remote volume changes are ignored. Set the listening level on your DAC or amp, and keep the device volume at maximum.")
            }
            #if targetEnvironment(macCatalyst)
            Section {
                Toggle(isOn: $player.autoSampleRate) {
                    Label("Match DAC Sample Rate", systemImage: "dial.medium")
                }
            } footer: {
                Text("Switches the Mac's output device to each track's sample rate automatically (a rate the DAC doesn't support falls back to a multiple of it, e.g. 44.1 → 88.2 kHz).")
            }
            #endif
            Section {
                Toggle(isOn: $player.dsdOverDoP) {
                    Label("DSD over USB (DoP)", systemImage: "waveform.badge.magnifyingglass")
                }
            } footer: {
                Text("Sends DSD64/128 to a USB DAC as bit-exact DoP. Turn it off for a DAC that doesn't decode DoP (it would play as loud noise): DSD is then converted to PCM instead.")
            }
            Section {
                Toggle(isOn: $player.liveDSD) {
                    Label("Instant DSD", systemImage: "bolt.fill")
                }
            } footer: {
                Text("Plays DSD while it is being prepared instead of converting the whole file first — no wait and no temporary file. The old path is used if this can't start.")
            }
            Section {
                Toggle(isOn: $player.streamFLAC) {
                    Label("Stream FLAC / WAV / AIFF", systemImage: "arrow.down.circle.dashed")
                }
            } footer: {
                Text("Plays FLAC, WAV and AIFF with the built-in player: from a network share while they are read (no download first), and from this device or an external drive with automatic retry if the drive stalls. The normal download is used if this can't start.")
            }
            Section {
                Toggle(isOn: $player.skipUnplayable) {
                    Label("Skip Unplayable Tracks", systemImage: "forward.end.alt")
                }
            } footer: {
                Text("When a track can't be opened (its drive or server isn't there, the file moved), go on to the next one with a short note instead of stopping with an alert. If every track fails, playback stops and says why.")
            }
        }
        .navigationTitle("Playback & Output")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RemoteSettings: View {
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var remoteServer: RemoteControlServer

    var body: some View {
        List {
            Section {
                Label {
                    HStack {
                        Text(remoteServer.isListening ? "Discoverable" : "Not advertising")
                        Spacer()
                        Circle()
                            .fill(remoteServer.isListening ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                    }
                } icon: {
                    Image(systemName: remoteServer.isListening ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                }
                if let status = remoteServer.networkStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Section {
                Toggle(isOn: $remoteServer.requiresPIN) {
                    Label("Require PIN", systemImage: "lock")
                }
                if remoteServer.requiresPIN {
                    HStack {
                        Text("PIN")
                        Spacer()
                        Text(remoteServer.displayPIN)
                            .font(.title2.monospacedDigit().weight(.semibold))
                            .textSelection(.enabled)
                    }
                }
            } footer: {
                if remoteServer.requiresPIN {
                    Text("The PIN is fixed. Enter it once in FWPlayer Remote; it is remembered after that.")
                } else {
                    Text("Any device on this network can control playback and browse the library.")
                        .foregroundStyle(.orange)
                }
            }
            Section {
                Toggle(isOn: $player.backgroundRemoteEnabled) {
                    Label("Stay on in background", systemImage: "wifi")
                }
            } footer: {
                Text("Keeps FWPlayer reachable by the remote with the screen off, so playback can be controlled without waking this device. Uses more battery.")
            }
        }
        .navigationTitle("Remote")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LyricsSettings: View {
    @EnvironmentObject private var player: AudioPlayer

    var body: some View {
        List {
            Section {
                Toggle(isOn: $player.onlineLyrics) {
                    Label("Find Lyrics Online", systemImage: "quote.bubble")
                }
            } footer: {
                Text("For tracks without lyrics in the file, looks them up on LRCLIB (lrclib.net) by title, artist, album and length.")
            }
        }
        .navigationTitle("Lyrics")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DiagnosticsSettings: View {
    @State private var copied = false

    var body: some View {
        List {
            Section {
                Button {
                    #if canImport(UIKit)
                    UIPasteboard.general.string = DiagnosticsLog.shared.text()
                    #endif
                    copied = true
                    // The confirmation lasts a moment, then the button is ready to copy again
                    // (the log keeps growing while you listen).
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied (\(DiagnosticsLog.shared.count) events) — paste it into a message"
                                 : "Copy diagnostics log (\(DiagnosticsLog.shared.count) events)",
                          systemImage: copied ? "checkmark" : "doc.on.clipboard")
                }
                Button(role: .destructive) {
                    DiagnosticsLog.shared.clear()
                    copied = false
                } label: {
                    Label("Clear log", systemImage: "trash")
                }
            } footer: {
                Text("Records which way each track played, streams that couldn't open, retried reads and sample-rate changes, so a problem can be traced. Nothing leaves the device unless you paste it somewhere.")
            }
        }
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Where the sound goes and whether the hardware runs at the playing track's own rate, as list rows.
struct OutputStatusView: View {
    @EnvironmentObject private var player: AudioPlayer

    /// The notice for a track the output isn't running at the rate of. When the device's
    /// own maximum is known and below the track's rate, say so plainly instead of guessing.
    private static func rateMismatchText(output: String, file: Double, player: AudioPlayer) -> String {
        let fileText = AudioFormatReader.formatSampleRate(file)
        if let top = player.outputDeviceMaxRate, top + 1 < file {
            let name = player.outputDeviceSummary.map { String($0.split(separator: "(").first ?? "").trimmingCharacters(in: .whitespaces) }
            return "This track is \(fileText), but \(name.flatMap { $0.isEmpty ? nil : $0 } ?? "the output device") supports up to \(AudioFormatReader.formatSampleRate(top)). It is converted down to match (output \(output))."
        }
        return "Output \(output) ≠ track \(fileText) — the system is resampling."
            + (player.outputDeviceSummary.map { " Device: \($0)." } ?? "")
    }

    var body: some View {
        if let route = player.outputRoute {
            if route.canBeBitPerfect {
                Label("Output: \(route.name) (\(route.kindDescription))", systemImage: "cable.connector")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Label("Output: \(route.name) (\(route.kindDescription)) — runs at a fixed rate or through a codec, so it can't be bit-perfect. Connect a USB DAC.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        if let pcm = player.dsdPCMLabel {
            Label("Playing \(pcm) converted to PCM. DoP (bit-exact DSD) needs a USB DAC with the system volume at maximum.",
                  systemImage: "waveform")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        if let dop = player.dopLabel {
            Label("Playing \(dop) as DoP — volume is locked at 100%. Keep the system volume at maximum.",
                  systemImage: "waveform.circle")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        if player.bitPerfectMode || player.isDoPPlayback, let volume = player.systemVolume, volume < 0.999 {
            Label("System volume is \(Int((volume * 100).rounded()))%. A USB DAC without hardware volume is attenuated digitally, so the signal isn't bit-perfect — raise the volume to maximum.",
                  systemImage: "speaker.wave.1.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
        }
        if let reduction = player.rateReduction {
            Label("This \(AudioFormatReader.formatSampleRate(reduction.from)) track is reduced to \(AudioFormatReader.formatSampleRate(reduction.to)) because the output did not switch to its rate, so it is not bit-perfect. Pause and play it again, or check that no other app is holding the audio output.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.orange)
        } else if let output = player.outputSampleRate {
            let outputText = AudioFormatReader.formatSampleRate(output)
            if player.isOutputRateMismatched, let file = player.currentTrack?.sampleRate {
                // On a speaker/Bluetooth route the route warning above already
                // explains the fixed rate; only blame the DAC when it is one.
                if player.outputRoute?.canBeBitPerfect ?? true {
                    Label(Self.rateMismatchText(output: outputText, file: file, player: player),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            } else if player.currentTrack?.sampleRate != nil {
                Label("Output matches track (\(outputText))", systemImage: "checkmark.seal.fill")
                    .font(.caption2)
                    .foregroundStyle(.green)
            } else {
                Label("Output \(outputText)", systemImage: "speaker.wave.2")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
