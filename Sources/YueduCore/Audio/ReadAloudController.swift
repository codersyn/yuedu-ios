import Foundation
import AVFoundation
import LegadoImport
import LegadoReader
#if os(iOS)
import MediaPlayer
#endif

public enum ReadAloudEngineSelection: Equatable {
    case system
    case http(HttpTTSRecord)

    public var id: String {
        switch self {
        case .system: return ReadAloudController.systemEngineID
        case .http(let record): return record.id
        }
    }

    public var displayName: String {
        switch self {
        case .system: return "系统语音（离线）"
        case .http(let record): return record.name
        }
    }
}

@MainActor
public final class ReadAloudController: NSObject, ObservableObject {
    public static let systemEngineID = "system"
    private static let engineDefaultsKey = "readAloud.engineID"
    private static let speedDefaultsKey = "readAloud.speed"

    @Published public private(set) var isActive = false
    @Published public private(set) var isPlaying = false
    @Published public private(set) var isPaused = false
    @Published public private(set) var isLoadingAudio = false
    @Published public private(set) var currentParagraphIndex = 0
    @Published public private(set) var totalParagraphs = 0
    @Published public private(set) var errorMessage = ""
    @Published public var speed: Double {
        didSet {
            let clamped = min(2.5, max(0.5, speed))
            if clamped != speed {
                speed = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.speedDefaultsKey)
        }
    }
    @Published public private(set) var sleepTimerMinutes = 0
    @Published public private(set) var remainingSleepSeconds = 0
    @Published public var selectedEngineID: String {
        didSet {
            UserDefaults.standard.set(selectedEngineID, forKey: Self.engineDefaultsKey)
        }
    }

    public var onChapterFinished: (() -> Void)?

    private var bookTitle = ""
    private var chapterTitle = ""
    private var paragraphs: [String] = []
    private var availableEngines: [HttpTTSRecord] = []

    private var speechSynthesizer: AVSpeechSynthesizer?
    private var audioPlayer: AVAudioPlayer?
    private var previewPlayer: AVAudioPlayer?
    private var synthesisTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var sleepTimerTask: Task<Void, Never>?
    private var prefetchedAudio: [Int: HttpTTSAudio] = [:]
    private var playbackGeneration: UInt64 = 0
    private var remoteCommandsConfigured = false
    private let cookieStorage = URLSessionConfiguration.ephemeral.httpCookieStorage

    public override init() {
        let defaults = UserDefaults.standard
        let savedSpeed = defaults.double(forKey: Self.speedDefaultsKey)
        self.speed = savedSpeed >= 0.5 && savedSpeed <= 2.5 ? savedSpeed : 1.0
        self.selectedEngineID = defaults.string(forKey: Self.engineDefaultsKey) ?? Self.systemEngineID
        super.init()
    }

    public func resolvedSelection(using engines: [HttpTTSRecord]) -> ReadAloudEngineSelection {
        if selectedEngineID != Self.systemEngineID,
           let matched = engines.first(where: { $0.id == selectedEngineID }) {
            return .http(matched)
        }
        return .system
    }

    public func currentEngineName(using engines: [HttpTTSRecord]) -> String {
        resolvedSelection(using: engines).displayName
    }

    public func startChapter(
        bookTitle: String,
        chapterTitle: String,
        text: String,
        availableEngines: [HttpTTSRecord],
        startParagraph: Int = 0
    ) {
        self.availableEngines = availableEngines
        self.bookTitle = bookTitle
        self.chapterTitle = chapterTitle

        let split = HttpTTSEngine.splitParagraphs(text)
        guard !split.isEmpty else {
            stop()
            errorMessage = "当前章节没有可朗读的正文内容。"
            return
        }

        cancelActivePlaybackOnly()
        self.paragraphs = split
        self.totalParagraphs = split.count
        self.currentParagraphIndex = min(max(0, startParagraph), split.count - 1)
        self.isActive = true
        self.isPaused = false
        self.errorMessage = ""

        configureAudioSessionIfNeeded()
        configureRemoteCommandsIfNeeded()
        speakCurrentParagraph()
    }

    public func updateAvailableEngines(_ engines: [HttpTTSRecord]) {
        self.availableEngines = engines
    }

    public func togglePlayPause() {
        guard isActive else { return }
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    public func pause() {
        guard isActive, !isPaused else { return }
        playbackGeneration &+= 1
        synthesisTask?.cancel()
        synthesisTask = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        speechSynthesizer?.pauseSpeaking(at: .immediate)
        audioPlayer?.pause()
        isPlaying = false
        isPaused = true
        isLoadingAudio = false
        updateNowPlayingInfo()
    }

    public func resume() {
        guard isActive, isPaused else { return }
        isPaused = false
        errorMessage = ""
        configureAudioSessionIfNeeded()
        switch resolvedSelection(using: availableEngines) {
        case .system:
            if let synth = speechSynthesizer, synth.isPaused {
                isPlaying = true
                synth.continueSpeaking()
                updateNowPlayingInfo()
            } else {
                speakCurrentParagraph()
            }
        case .http:
            if let player = audioPlayer, player.duration > 0, player.currentTime > 0, player.currentTime < player.duration {
                isPlaying = true
                player.play()
                updateNowPlayingInfo()
            } else {
                speakCurrentParagraph()
            }
        }
    }

    public func stop() {
        playbackGeneration &+= 1
        cancelActivePlaybackOnly()
        paragraphs = []
        totalParagraphs = 0
        currentParagraphIndex = 0
        isActive = false
        isPlaying = false
        isPaused = false
        isLoadingAudio = false
        errorMessage = ""
        setSleepTimer(minutes: 0)
        deactivateAudioSessionIfNeeded()
    }

    public func nextParagraph() {
        guard isActive, !paragraphs.isEmpty else { return }
        if currentParagraphIndex + 1 < paragraphs.count {
            currentParagraphIndex += 1
            isPaused = false
            speakCurrentParagraph()
        } else {
            finishChapter()
        }
    }

    public func previousParagraph() {
        guard isActive, !paragraphs.isEmpty else { return }
        currentParagraphIndex = max(0, currentParagraphIndex - 1)
        isPaused = false
        speakCurrentParagraph()
    }

    public func selectEngine(_ id: String, availableEngines: [HttpTTSRecord]) {
        self.availableEngines = availableEngines
        self.selectedEngineID = id
        self.errorMessage = ""
        self.prefetchedAudio.removeAll()
        if isActive {
            isPaused = false
            speakCurrentParagraph()
        }
    }

    public func updateSpeed(_ newSpeed: Double, availableEngines: [HttpTTSRecord]) {
        self.availableEngines = availableEngines
        self.speed = newSpeed
        if isActive, !isPaused {
            speakCurrentParagraph()
        }
    }

    public func setSleepTimer(minutes: Int) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        if minutes <= 0 {
            sleepTimerMinutes = 0
            remainingSleepSeconds = 0
            return
        }
        sleepTimerMinutes = minutes
        remainingSleepSeconds = minutes * 60
        sleepTimerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.remainingSleepSeconds > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                self.remainingSleepSeconds -= 1
                if self.remainingSleepSeconds <= 0 {
                    self.stop()
                    return
                }
            }
        }
    }

    public func testEngine(_ engine: HttpTTSRecord) async -> Result<Int, Error> {
        previewPlayer?.stop()
        previewPlayer = nil
        do {
            let sampleText = "你好，这是在线朗读引擎试听测试。"
            let audio = try await HttpTTSEngine.synthesize(
                engine: engine,
                text: sampleText,
                speakSpeed: Int((speed * 10.0).rounded()),
                timeout: 12,
                cookieStorage: cookieStorage
            )
            configureAudioSessionIfNeeded()
            let player = try AVAudioPlayer(data: audio.data)
            player.prepareToPlay()
            previewPlayer = player
            player.play()
            return .success(audio.durationMs)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Internal Playback

    private func cancelActivePlaybackOnly() {
        synthesisTask?.cancel()
        synthesisTask = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchedAudio.removeAll()
        speechSynthesizer?.stopSpeaking(at: .immediate)
        audioPlayer?.stop()
        audioPlayer = nil
        previewPlayer?.stop()
        previewPlayer = nil
    }

    private func speakCurrentParagraph() {
        guard isActive, paragraphs.indices.contains(currentParagraphIndex) else { return }
        playbackGeneration &+= 1
        let generation = playbackGeneration

        synthesisTask?.cancel()
        synthesisTask = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        speechSynthesizer?.stopSpeaking(at: .immediate)
        audioPlayer?.stop()
        audioPlayer = nil

        let text = paragraphs[currentParagraphIndex]
        errorMessage = ""

        switch resolvedSelection(using: availableEngines) {
        case .system:
            isLoadingAudio = false
            isPlaying = true
            let synth = speechSynthesizer ?? {
                let s = AVSpeechSynthesizer()
                s.delegate = self
                speechSynthesizer = s
                return s
            }()
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            utterance.rate = mappedSystemSpeechRate(for: speed)
            updateNowPlayingInfo()
            synth.speak(utterance)

        case .http(let engine):
            let index = currentParagraphIndex
            if let cached = prefetchedAudio.removeValue(forKey: index) {
                playHttpAudio(cached, generation: generation, engine: engine, index: index)
                return
            }

            isLoadingAudio = true
            isPlaying = false
            updateNowPlayingInfo()
            let speakSpeed = Int((speed * 10.0).rounded())
            synthesisTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let audio = try await HttpTTSEngine.synthesize(
                        engine: engine,
                        text: text,
                        speakSpeed: speakSpeed,
                        timeout: 12,
                        cookieStorage: self.cookieStorage
                    )
                    guard !Task.isCancelled, self.playbackGeneration == generation, self.isActive else { return }
                    self.isLoadingAudio = false
                    self.playHttpAudio(audio, generation: generation, engine: engine, index: index)
                } catch {
                    guard !Task.isCancelled, self.playbackGeneration == generation, self.isActive else { return }
                    self.isLoadingAudio = false
                    self.isPlaying = false
                    self.isPaused = true
                    self.errorMessage = error.localizedDescription
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func playHttpAudio(_ audio: HttpTTSAudio, generation: UInt64, engine: HttpTTSRecord, index: Int) {
        guard playbackGeneration == generation, isActive else { return }
        do {
            let player = try AVAudioPlayer(data: audio.data)
            player.delegate = self
            player.prepareToPlay()
            guard player.play() else {
                isPlaying = false
                isPaused = true
                errorMessage = "音频播放启动失败，请重试或切换系统语音。"
                return
            }
            audioPlayer = player
            isPlaying = true
            isPaused = false
            updateNowPlayingInfo()
            schedulePrefetch(after: index, engine: engine, generation: generation)
        } catch {
            isPlaying = false
            isPaused = true
            errorMessage = "音频解码失败：\(error.localizedDescription)"
            updateNowPlayingInfo()
        }
    }

    private func schedulePrefetch(after index: Int, engine: HttpTTSRecord, generation: UInt64) {
        let nextIndex = index + 1
        guard paragraphs.indices.contains(nextIndex), prefetchedAudio[nextIndex] == nil else { return }
        let nextText = paragraphs[nextIndex]
        let speakSpeed = Int((speed * 10.0).rounded())
        prefetchTask?.cancel()
        prefetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            guard let audio = try? await HttpTTSEngine.synthesize(
                engine: engine,
                text: nextText,
                speakSpeed: speakSpeed,
                timeout: 12,
                cookieStorage: self.cookieStorage
            ) else { return }
            guard !Task.isCancelled, self.playbackGeneration == generation, self.isActive else { return }
            self.prefetchedAudio[nextIndex] = audio
        }
    }

    private func mappedSystemSpeechRate(for multiplier: Double) -> Float {
        let base = AVSpeechUtteranceDefaultSpeechRate
        let minRate = AVSpeechUtteranceMinimumSpeechRate
        let maxRate = AVSpeechUtteranceMaximumSpeechRate
        if multiplier <= 1.0 {
            let t = Float((multiplier - 0.5) / 0.5)
            let floorRate = max(minRate, base * 0.62)
            return floorRate + (base - floorRate) * max(0, min(1, t))
        }
        let t = Float((multiplier - 1.0) / 1.5)
        let ceilRate = min(maxRate, base + (maxRate - base) * 0.85)
        return base + (ceilRate - base) * max(0, min(1, t))
    }

    private func handleParagraphCompleted() {
        guard isActive, !isPaused else { return }
        if currentParagraphIndex + 1 < paragraphs.count {
            currentParagraphIndex += 1
            speakCurrentParagraph()
        } else {
            finishChapter()
        }
    }

    private func finishChapter() {
        isPlaying = false
        isLoadingAudio = false
        prefetchedAudio.removeAll()
        onChapterFinished?()
    }

    // MARK: - Audio Session & Now Playing (iOS)

    private func configureAudioSessionIfNeeded() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
        #endif
    }

    private func deactivateAudioSessionIfNeeded() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #endif
    }

    private func configureRemoteCommandsIfNeeded() {
        #if os(iOS)
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextParagraph() }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousParagraph() }
            return .success
        }
        #endif
    }

    private func updateNowPlayingInfo() {
        #if os(iOS)
        guard isActive else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapterTitle.isEmpty ? "正在朗读" : chapterTitle,
            MPMediaItemPropertyArtist: bookTitle.isEmpty ? "阅读自用版" : bookTitle,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if totalParagraphs > 0 {
            info[MPMediaItemPropertyAlbumTrackNumber] = currentParagraphIndex + 1
            info[MPMediaItemPropertyAlbumTrackCount] = totalParagraphs
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #endif
    }
}

extension ReadAloudController: AVSpeechSynthesizerDelegate {
    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.speechSynthesizer === synthesizer, self.isActive, !self.isPaused else { return }
            if case .system = self.resolvedSelection(using: self.availableEngines) {
                self.handleParagraphCompleted()
            }
        }
    }
}

extension ReadAloudController: AVAudioPlayerDelegate {
    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer === player else { return }
            guard flag else {
                self.isPlaying = false
                self.isPaused = true
                self.errorMessage = "音频播放中断。"
                return
            }
            self.handleParagraphCompleted()
        }
    }

    nonisolated public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer === player else { return }
            self.isPlaying = false
            self.isPaused = true
            self.errorMessage = "音频解码错误：" + (error?.localizedDescription ?? "未知格式")
        }
    }
}
