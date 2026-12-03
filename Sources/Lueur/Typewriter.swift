import AVFoundation
import AppKit

/// The sound of a typewriter under your fingers, synthesised once at launch (nothing to download):
/// a type bar striking the platen for letters, a duller thud for the space bar, a lighter tap for
/// erasing, and for Return the little bell and the carriage sliding back.
@Observable final class Typewriter {
    var enabled: Bool = UserDefaults.standard.object(forKey: "typewriter.enabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "typewriter.enabled") }
    }
    var volume: Float = UserDefaults.standard.object(forKey: "typewriter.volume") as? Float ?? 0.4 {
        didSet { UserDefaults.standard.set(volume, forKey: "typewriter.volume"); engine?.mainMixerNode.outputVolume = volume }
    }

    enum Stroke { case key, space, erase, carriage }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var voices: [AVAudioPlayerNode] = []
    @ObservationIgnored private var next = 0
    @ObservationIgnored private var sounds: [Stroke: [AVAudioPCMBuffer]] = [:]
    @ObservationIgnored private var idle: Task<Void, Never>?

    /// Which sound a key press makes, or nil for shortcuts and keys that don't type.
    static func stroke(for event: NSEvent) -> Stroke? {
        let mods = event.modifierFlags.intersection([.command, .control])
        guard mods.isEmpty else { return nil }
        switch event.keyCode {
        case 36, 76: return event.isARepeat ? nil : .carriage
        case 49: return .space
        case 51, 117: return .erase
        case 123, 124, 125, 126: return nil  // arrows: the carriage doesn't strike
        default: return (event.characters?.isEmpty == false) ? .key : nil
        }
    }

    func play(_ stroke: Stroke) {
        guard enabled else { return }
        if engine == nil { build() }
        guard let engine, let variants = sounds[stroke], let buffer = variants.randomElement() else { return }
        if !engine.isRunning { try? engine.start() }
        let voice = voices[next]
        next = (next + 1) % voices.count
        voice.stop()
        // No two strikes alike: a little louder or softer, a little left or right.
        voice.volume = Float.random(in: 0.8...1)
        voice.pan = Float.random(in: -0.12...0.12)
        voice.scheduleBuffer(buffer)
        voice.play()
        // Let the audio device sleep when you stop typing.
        idle?.cancel()
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { self?.engine?.pause() }
        }
    }

    private func build() {
        let e = AVAudioEngine()
        let rate = e.outputNode.outputFormat(forBus: 0).sampleRate > 0 ? e.outputNode.outputFormat(forBus: 0).sampleRate : 48_000
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        for _ in 0..<10 {
            let v = AVAudioPlayerNode()
            e.attach(v)
            e.connect(v, to: e.mainMixerNode, format: format)
            voices.append(v)
        }
        e.mainMixerNode.outputVolume = volume
        let synth = Synth(rate: rate)
        sounds = [
            .key: (0..<8).map { synth.strike(format, seed: UInt64($0) + 1, body: 1) },
            .space: (0..<4).map { synth.strike(format, seed: UInt64($0) + 40, body: 1.8, click: 0.45, pitch: 0.7) },
            .erase: (0..<4).map { synth.strike(format, seed: UInt64($0) + 80, body: 0.5, click: 0.7, pitch: 1.25) },
            .carriage: (0..<2).map { synth.carriage(format, seed: UInt64($0) + 120) },
        ]
        engine = e
    }
}

/// Builds the sounds sample by sample. Every one is a sum of decaying parts, like the real mechanism:
/// the type face clicking on the paper, the metal bar ringing, the body of the machine thumping.
private struct Synth {
    let rate: Double

    private struct Rand {
        var s: UInt64
        mutating func next() -> Double {
            s ^= s << 13; s ^= s >> 7; s ^= s << 17
            return Double(s % 1_000_000) / 500_000 - 1
        }
    }

    private func buffer(_ format: AVAudioFormat, seconds: Double, _ sample: (Double, Int) -> Double) -> AVAudioPCMBuffer {
        let n = AVAudioFrameCount(seconds * rate)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
        b.frameLength = n
        let out = b.floatChannelData![0]
        var peak = 0.0
        for i in 0..<Int(n) {
            let v = sample(Double(i) / rate, i)
            out[i] = Float(v)
            peak = max(peak, abs(v))
        }
        // Same loudness for every variant, with room to spare.
        let g = peak > 0 ? 0.7 / peak : 1
        for i in 0..<Int(n) { out[i] *= Float(g) }
        return b
    }

    /// One key: a bright click, a short metallic ring, a low thump.
    func strike(_ format: AVAudioFormat, seed: UInt64, body: Double, click: Double = 1, pitch: Double = 1) -> AVAudioPCMBuffer {
        var r = Rand(s: 0x9E37_79B9_7F4A_7C15 &* seed)
        let ring = (1900 + 700 * abs(r.next())) * pitch
        let ring2 = ring * (2.3 + 0.2 * r.next())
        let thump = (130 + 40 * r.next()) * pitch
        let delay = 0.004 + 0.003 * abs(r.next())  // the bar lands a hair after the key goes down
        var hp = 0.0, last = 0.0
        return buffer(format, seconds: 0.16) { t, _ in
            let n = r.next()
            hp = 0.85 * (hp + n - last); last = n   // high-passed noise: the click of the face on paper
            let tick = 0.35 * n * exp(-t / 0.0015)  // the key itself going down
            guard t >= delay else { return tick }
            let u = t - delay
            let c = click * hp * exp(-u / 0.004)
            let metal = 0.22 * (sin(2 * .pi * ring * u) + 0.5 * sin(2 * .pi * ring2 * u)) * exp(-u / 0.018)
            let wood = body * 0.55 * sin(2 * .pi * thump * u) * exp(-u / 0.035)
            return tick + c + metal + wood
        }
    }

    /// Return: a soft bell, then the carriage ratcheting back and knocking against its stop.
    func carriage(_ format: AVAudioFormat, seed: UInt64) -> AVAudioPCMBuffer {
        var r = Rand(s: 0xD1B5_4A32_D192_ED03 &* seed)
        let slide = 0.34
        // Ratchet teeth: fast at first, slowing as the carriage arrives.
        var teeth: [Double] = []
        var t = 0.06
        while t < 0.06 + slide { teeth.append(t); t += 0.011 + 0.03 * pow((t - 0.06) / slide, 2) }
        let stop = 0.06 + slide
        return buffer(format, seconds: 1.4) { t, _ in
            let n = r.next()
            // The bell: two inharmonic partials, a long gentle decay, quiet.
            let bell = 0.18 * (sin(2 * .pi * 2350 * t) + 0.35 * sin(2 * .pi * 5870 * t)) * exp(-t / 0.45)
            var v = bell
            // The carriage gliding: a hiss that follows the slide.
            if t > 0.06 && t < stop { v += 0.05 * n * sin(.pi * (t - 0.06) / slide) }
            for tooth in teeth where t >= tooth && t < tooth + 0.01 {
                v += 0.3 * n * exp(-(t - tooth) / 0.0012)
            }
            if t >= stop {
                let u = t - stop
                v += 0.9 * sin(2 * .pi * 95 * u) * exp(-u / 0.05) + 0.5 * n * exp(-u / 0.004)
            }
            return v
        }
    }
}
