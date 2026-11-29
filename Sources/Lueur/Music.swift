import SwiftUI
import AppKit

/// Follows what Spotify or Apple Music is playing, from the notifications both apps broadcast.
/// Reading needs no permission; the play/pause/next buttons ask macOS once to let Lueur control the player.
@Observable final class Music {
    struct Track: Equatable {
        var title: String
        var artist: String
        var duration: Double // seconds, 0 when unknown
        var app: String // "Spotify" or "Music": the AppleScript name
    }

    private(set) var track: Track?
    private(set) var playing = false { didSet { if playing != oldValue { onPlayingChange?(playing) } } }
    /// Shows the song in the footer and on the rail (Réglages).
    var visible: Bool = UserDefaults.standard.object(forKey: "music.visible") as? Bool ?? true {
        didSet { UserDefaults.standard.set(visible, forKey: "music.visible") }
    }
    @ObservationIgnored var onPlayingChange: ((Bool) -> Void)?
    @ObservationIgnored private var anchor: Double = 0
    @ObservationIgnored private var anchorDate = Date()
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []

    init() {
        let dnc = DistributedNotificationCenter.default()
        for (name, app) in [("com.spotify.client.PlaybackStateChanged", "Spotify"), ("com.apple.Music.playerInfo", "Music")] {
            tokens.append(dnc.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] note in
                let fields = Fields(note.userInfo ?? [:])
                MainActor.assumeIsolated { self?.update(fields, app: app) }
            })
        }
    }

    /// The few values we read from a player notification (Spotify and Music use the same keys, mostly).
    nonisolated struct Fields: Sendable {
        var state, title, artist: String?
        var durationMs, position: Double?
        init(_ info: [AnyHashable: Any]) {
            state = info["Player State"] as? String
            title = info["Name"] as? String
            artist = info["Artist"] as? String
            durationMs = (info["Duration"] as? NSNumber ?? info["Total Time"] as? NSNumber)?.doubleValue
            position = (info["Playback Position"] as? NSNumber)?.doubleValue
        }
    }

    /// Estimated position in seconds (Apple Music only reports it on changes, so we keep a clock).
    func position(at date: Date = .now) -> Double {
        let p = playing ? anchor + date.timeIntervalSince(anchorDate) : anchor
        guard let d = track?.duration, d > 0 else { return p }
        return min(max(p, 0), d)
    }

    func progress(at date: Date = .now) -> Double? {
        guard let d = track?.duration, d > 0 else { return nil }
        return position(at: date) / d
    }

    private func update(_ f: Fields, app: String) {
        if f.state == "Stopped" { track = nil; playing = false; return }
        let title = f.title ?? track?.title ?? ""
        guard !title.isEmpty else { return }
        let new = Track(title: title, artist: f.artist ?? "", duration: (f.durationMs ?? 0) / 1000, app: app)
        let changed = new.title != track?.title || new.artist != track?.artist
        if let p = f.position { anchor = p } else { anchor = changed ? 0 : position() }
        anchorDate = .now
        track = new
        playing = f.state == "Playing"
    }

    /// `playpause`, `next track`, `previous track`.
    func send(_ command: String) {
        guard let app = track?.app else { return }
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"\(app)\" to \(command)")?.executeAndReturnError(&error)
        if let error { NSLog("Lueur: \(app) n'a pas répondu: \(error)") }
        if command == "playpause" { anchor = position(); anchorDate = .now; playing.toggle() }
    }
}

/// The song on the rail: a small ring travels the rail as the track plays; the played part glows a little.
struct MusicRail: View {
    let music: Music
    let hidden: Bool

    var body: some View {
        GeometryReader { geo in
            if music.track != nil, music.visible, !hidden {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    let p = music.progress(at: ctx.date) ?? 0
                    let x = geo.size.width * p
                    let rail = railY(geo.size.height)
                    ZStack(alignment: .topLeading) {
                        Rectangle()
                            .fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.16)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(x, 0), height: 1)
                            .position(x: x / 2, y: rail)
                        Circle()
                            .strokeBorder(Color.white.opacity(music.playing ? 0.5 : 0.25), lineWidth: 1)
                            .frame(width: 7, height: 7)
                            .position(x: x, y: rail)
                    }
                    .animation(.linear(duration: 0.5), value: p)
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Bottom-right: the title types itself when the song changes; hovering reveals the controls.
struct NowPlaying: View {
    let music: Music
    @State private var shown = 0
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let t = music.track, music.visible {
            let full = t.artist.isEmpty ? t.title : "\(t.title) — \(t.artist)"
            let line = full.count > 46 ? String(full.prefix(45)) + "…" : full
            HStack(spacing: 10) {
                if hover {
                    HStack(spacing: 2) {
                        control("backward.fill", "Morceau précédent") { music.send("previous track") }
                        control(music.playing ? "pause.fill" : "play.fill", music.playing ? "Pause" : "Lecture") { music.send("playpause") }
                        control("forward.fill", "Morceau suivant") { music.send("next track") }
                    }
                    .transition(.opacity.combined(with: .offset(x: 6)))
                }
                Image(systemName: "music.note").font(.system(size: 9))
                Text(String(line.prefix(shown)))
                    .lineLimit(1)
                    .accessibilityLabel("En lecture : \(full)")
            }
            .opacity(music.playing ? 1 : 0.55)
            .padding(.vertical, 6).padding(.leading, 8)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.16), value: hover)
            .task(id: full) {
                if reduceMotion { shown = line.count; return }
                shown = 0
                for i in 1...max(line.count, 1) {
                    try? await Task.sleep(for: .milliseconds(32))
                    if Task.isCancelled { return }
                    shown = i
                }
            }
        }
    }

    private func control(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9)).frame(width: 20, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}
