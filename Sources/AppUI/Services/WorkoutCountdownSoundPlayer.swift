import Foundation
#if os(iOS) && canImport(AVFoundation)
import AVFoundation
#endif

/// Synthesizes crisp, zero-asset workout countdown audio cues in memory.
/// Uses `.playback` + `.mixWithOthers` on iOS so cues remain audible during training
/// without interrupting background music.
@MainActor
public final class WorkoutCountdownSoundPlayer {
    public static let shared = WorkoutCountdownSoundPlayer()

    #if os(iOS) && canImport(AVFoundation)
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var tickBuffer: AVAudioPCMBuffer?
    private var finishBuffer: AVAudioPCMBuffer?
    private var audioSessionConfigured = false
    #endif

    private init() {}

    public func prepare() {
        #if os(iOS) && canImport(AVFoundation)
        configureAudioSessionIfNeeded()
        ensureEngineReady()
        #endif
    }

    /// Short, clear beep for the final 3-2-1 countdown ticks.
    public func playCountdownTick() {
        #if os(iOS) && canImport(AVFoundation)
        play(buffer: {
            if let existing = tickBuffer { return existing }
            guard let fmt = format else { return nil }
            let buf = Self.makeToneBuffer(
                format: fmt,
                segments: [
                    ToneSegment(frequency: 880.0, duration: 0.11, amplitude: 0.42, harmonicRatio: 0.18)
                ]
            )
            tickBuffer = buf
            return buf
        }())
        #endif
    }

    /// Distinct rising two-tone finish chime when the set countdown reaches 0.
    public func playFinishedCue() {
        #if os(iOS) && canImport(AVFoundation)
        play(buffer: {
            if let existing = finishBuffer { return existing }
            guard let fmt = format else { return nil }
            let buf = Self.makeToneBuffer(
                format: fmt,
                segments: [
                    ToneSegment(frequency: 1046.5, duration: 0.12, amplitude: 0.44, harmonicRatio: 0.22),
                    ToneSegment(frequency: 0.0, duration: 0.03, amplitude: 0.0, harmonicRatio: 0.0),
                    ToneSegment(frequency: 1567.98, duration: 0.34, amplitude: 0.48, harmonicRatio: 0.25, exponentialDecay: true)
                ]
            )
            finishBuffer = buf
            return buf
        }())
        #endif
    }

    #if os(iOS) && canImport(AVFoundation)
    private struct ToneSegment {
        let frequency: Double
        let duration: Double
        let amplitude: Float
        let harmonicRatio: Float
        var exponentialDecay: Bool = false
    }

    private func configureAudioSessionIfNeeded() {
        guard !audioSessionConfigured else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            audioSessionConfigured = true
        } catch {
            // Best-effort audio setup; haptics still fire even if audio session fails.
        }
    }

    private func ensureEngineReady() {
        if engine == nil {
            let newEngine = AVAudioEngine()
            let node = AVAudioPlayerNode()
            let sampleRate = 44_100.0
            guard let pcmFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
                return
            }
            newEngine.attach(node)
            newEngine.connect(node, to: newEngine.mainMixerNode, format: pcmFormat)
            engine = newEngine
            playerNode = node
            format = pcmFormat
        }
        if let engine, !engine.isRunning {
            try? engine.start()
        }
    }

    private func play(buffer: AVAudioPCMBuffer?) {
        configureAudioSessionIfNeeded()
        ensureEngineReady()
        guard let playerNode, let buffer else { return }
        if playerNode.isPlaying {
            playerNode.stop()
        }
        playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        playerNode.play()
    }

    private static func makeToneBuffer(format: AVAudioFormat, segments: [ToneSegment]) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let totalFrames = segments.reduce(0) { $0 + Int((sampleRate * $1.duration).rounded()) }
        guard totalFrames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames)),
              let channelData = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(totalFrames)

        var cursor = 0
        let twoPi = 2.0 * Double.pi
        for seg in segments {
            let count = Int((sampleRate * seg.duration).rounded())
            guard count > 0 else { continue }
            let fadeFrames = max(1, min(count / 8, Int(sampleRate * 0.008)))
            for i in 0..<count {
                if seg.frequency <= 0 || seg.amplitude <= 0 {
                    channelData[cursor + i] = 0
                    continue
                }
                let t = Double(i) / sampleRate
                let fundamental = sin(twoPi * seg.frequency * t)
                let harmonic = sin(twoPi * seg.frequency * 2.0 * t) * Double(seg.harmonicRatio)
                let raw = (fundamental + harmonic) / (1.0 + Double(seg.harmonicRatio))

                var env: Double = 1.0
                if i < fadeFrames {
                    env = 0.5 - 0.5 * cos(Double.pi * Double(i) / Double(fadeFrames))
                } else if seg.exponentialDecay {
                    let progress = Double(i - fadeFrames) / Double(max(1, count - fadeFrames))
                    env = exp(-3.5 * progress)
                } else if i >= count - fadeFrames {
                    let remain = count - 1 - i
                    env = 0.5 - 0.5 * cos(Double.pi * Double(remain) / Double(fadeFrames))
                }
                channelData[cursor + i] = Float(raw * env) * seg.amplitude
            }
            cursor += count
        }
        return buffer
    }
    #endif
}
