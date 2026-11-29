import AVFoundation
import Synchronization

/// Raw values are stored in UserDefaults: append, never reorder.
enum NoiseKind: Int, CaseIterable, Identifiable {
    case brun, pluie, houle, blanc
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .brun: "brun"
        case .pluie: "pluie"
        case .houle: "houle"
        case .blanc: "blanc doux"
        }
    }
    var detail: String {
        switch self {
        case .brun: "grave et continu"
        case .pluie: "une averse calme, des gouttes au hasard"
        case .houle: "des vagues lentes, toutes les dix secondes"
        case .blanc: "bruit blanc adouci, un souffle"
        }
    }
}

/// Calm background noise, synthesised live (nothing to download, never loops).
@Observable final class Noise {
    private(set) var on = false
    var kind: NoiseKind = NoiseKind(rawValue: UserDefaults.standard.object(forKey: "noise.kind") as? Int ?? 1) ?? .pluie {
        didSet {
            dsp?.kind.store(kind.rawValue, ordering: .relaxed)
            UserDefaults.standard.set(kind.rawValue, forKey: "noise.kind")
        }
    }
    var volume: Float = UserDefaults.standard.object(forKey: "noise.volume") as? Float ?? 0.5 {
        didSet {
            UserDefaults.standard.set(volume, forKey: "noise.volume")
            if on { ramp(to: target, over: 0.25) }
        }
    }
    /// Keep the background under the music: when Spotify or Music plays, the noise drops to `duckLevel` of its volume.
    var duckWithMusic: Bool = UserDefaults.standard.object(forKey: "noise.duck") as? Bool ?? true {
        didSet { UserDefaults.standard.set(duckWithMusic, forKey: "noise.duck"); if on { ramp(to: target, over: 0.6) } }
    }
    var duckLevel: Float = UserDefaults.standard.object(forKey: "noise.duckLevel") as? Float ?? 0.35 {
        didSet { UserDefaults.standard.set(duckLevel, forKey: "noise.duckLevel"); if on { ramp(to: target, over: 0.25) } }
    }
    /// Set by the app when music starts or stops.
    var musicPlaying = false {
        didSet { if on, oldValue != musicPlaying { ramp(to: target, over: 1.4) } }
    }
    /// The volume the noise should sit at right now.
    var target: Float { volume * (duckWithMusic && musicPlaying ? duckLevel : 1) }

    func set(on wanted: Bool) { if wanted != on { toggle() } }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var source: AVAudioSourceNode?
    @ObservationIgnored private var dsp: NoiseDSP?
    @ObservationIgnored private var fade: Task<Void, Never>?

    func toggle() { on ? stop() : start() }

    func nudge(_ delta: Float) {
        volume = max(0.05, min(1, volume + delta))
        if !on { start() }
    }

    func start() {
        if engine == nil { build() }
        guard let engine else { return }
        if !engine.isRunning {
            engine.mainMixerNode.outputVolume = 0
            do { try engine.start() } catch { NSLog("Lueur: audio indisponible: \(error)"); return }
        }
        on = true
        ramp(to: target, over: 1.6)
    }

    func stop() {
        on = false
        ramp(to: 0, over: 0.9) { [weak self] in self?.engine?.pause() }
    }

    private func build() {
        let e = AVAudioEngine()
        let rate = e.outputNode.outputFormat(forBus: 0).sampleRate
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48_000, channels: 2) else { return }
        let d = NoiseDSP(sampleRate: format.sampleRate)
        d.kind.store(kind.rawValue, ordering: .relaxed)
        let node = NoiseDSP.node(d, format: format)
        e.attach(node)
        e.connect(node, to: e.mainMixerNode, format: format)
        engine = e
        source = node
        dsp = d
    }

    private func ramp(to target: Float, over seconds: Double, then done: (() -> Void)? = nil) {
        fade?.cancel()
        fade = Task { [weak self] in
            guard let mixer = self?.engine?.mainMixerNode else { return }
            let from = mixer.outputVolume
            let steps = max(1, Int(seconds * 40))
            for i in 1...steps {
                try? await Task.sleep(for: .milliseconds(25))
                if Task.isCancelled { return }
                let t = Float(i) / Float(steps)
                mixer.outputVolume = from + (target - from) * t * t * (3 - 2 * t)
            }
            done?()
        }
    }
}

/// Runs on the audio thread: no allocation, no locks. `kind` is the only shared value.
nonisolated final class NoiseDSP: @unchecked Sendable {
    let kind = Atomic<Int>(2)
    private var left = Channel(seed: 0x9E37_79B9)
    private var right = Channel(seed: 0x85EB_CA6B)
    private var phase: Double = 0
    private let step: Double

    init(sampleRate: Double) { step = 1 / (sampleRate * 10.5) } // one swell every ~10 s

    static func node(_ dsp: NoiseDSP, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frames, abl in
            dsp.render(Int(frames), abl)
            return noErr
        }
    }

    func render(_ frames: Int, _ abl: UnsafeMutablePointer<AudioBufferList>) {
        let k = kind.load(ordering: .relaxed)
        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        guard let l = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
        let r = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
        for i in 0..<frames {
            phase += step
            if phase >= 1 { phase -= 1 }
            let c = 0.5 - 0.5 * cos(2 * Double.pi * phase)
            let swell = Float(c * c * (3 - 2 * c))
            l[i] = left.next(k, swell: swell)
            r?[i] = right.next(k, swell: swell)
        }
    }
}

nonisolated struct Channel {
    var seed: UInt32
    var brown: Float = 0, b0: Float = 0, b1: Float = 0, b2: Float = 0, soft: Float = 0
    var air: Float = 0, hiss: Float = 0, drop: Float = 0, dropTone: Float = 0, last: Float = 0

    private mutating func random() -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) * (1 / Float(UInt32.max))
    }

    /// `swell` is a slow 0…1 wave (one cycle every ~10 s), used by houle and as gusts in pluie.
    mutating func next(_ kind: Int, swell: Float) -> Float {
        let w = random() * 2 - 1
        brown = (brown + 0.02 * w) / 1.02
        // Paul Kellet's economy pink filter
        b0 = 0.99765 * b0 + w * 0.0990460
        b1 = 0.96300 * b1 + w * 0.2965164
        b2 = 0.57000 * b2 + w * 1.0526913
        let pink = (b0 + b1 + b2 + w * 0.1848) * 0.11
        let out: Float
        switch kind {
        case 0: // brun
            out = brown * 3.2
        case 1: // pluie: a soft pink bed, a faint high hiss, and drops scattered at random
            soft += 0.3 * (pink - soft)
            hiss += 0.1 * (w - hiss)
            let gust = 0.8 + 0.2 * swell
            // ~45 drops a second per ear, each a short bright tick fading in a few milliseconds
            if random() < 0.00095 * gust { drop = 0.12 + 0.4 * random(); dropTone = 0.25 + 0.5 * random() }
            drop *= 0.9955
            last += dropTone * (w - last)
            out = soft * 1.25 * gust + (w - hiss) * 0.035 + last * drop * 0.9
        case 3: // blanc doux: white noise through two gentle low-passes
            air += 0.22 * (w - air)
            soft += 0.22 * (air - soft)
            out = soft * 0.65
        default: // houle
            soft += 0.18 * (pink - soft)
            out = brown * 2.5 * (0.35 + 0.65 * swell) + soft * 0.8 * swell * swell
        }
        return max(-1, min(1, out))
    }
}
