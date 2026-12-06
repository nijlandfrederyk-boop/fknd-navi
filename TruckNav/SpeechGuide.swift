import AudioToolbox
import AVFoundation

@MainActor
final class SpeechGuide {
    private let synthesizer = AVSpeechSynthesizer()
    private var prepared = false
    var volume: Float = 1

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        prepare()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: "nl-NL")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        utterance.volume = min(1, max(0, volume))
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }
}

enum SpeedChime {
    static func play() {
        AudioServicesPlaySystemSound(1104)
    }
}
