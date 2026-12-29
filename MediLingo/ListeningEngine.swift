import ActivityKit
import AVFoundation
import Combine
import Foundation
import Speech
import Translation

// The audio tap runs off the main thread. The lock protects replacement of its request.
private final class SpeechInput: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    func replace(_ value: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); defer { lock.unlock() }
        request = value
    }
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        request?.append(buffer)
    }
}

@MainActor
final class ListeningEngine: ObservableObject {
    static let shared = ListeningEngine()
    @Published private(set) var listening = false
    @Published private(set) var transitioning = false
    @Published private(set) var phrases: [Phrase] = []
    @Published private(set) var conversationID: UUID?
    @Published var message: String?
    @Published private(set) var ready = false
    @Published var direction = Direction.german {
        didSet { UserDefaults.standard.set(direction.rawValue, forKey: "direction") }
    }
    @Published var lockText = false {
        didSet { UserDefaults.standard.set(lockText, forKey: "lockText") }
    }
    @Published var consent = false {
        didSet { UserDefaults.standard.set(consent, forKey: "consent") }
    }

    private let audio = AVAudioEngine()
    private let input = SpeechInput()
    private var tapInstalled = false
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var activeID: UUID?
    private var segmentStarted = Date()
    private var lastChange = Date()
    private var lastText = ""
    private var watchdog: Task<Void, Never>?
    private var activity: Activity<ListeningActivity>?
    private var activityWatch: Task<Void, Never>?
    private var translateWorker: Task<Void, Never>?
    private var queue: [UUID] = []
    private var translationSession: TranslationSession?
    private var interruptedObserver: NSObjectProtocol?
    private var historyLoaded = false
    private var lastActivityUpdate = Date.distantPast
    private var recognitionFailures = 0

    private init() {
        direction = Direction(rawValue: UserDefaults.standard.string(forKey: "direction") ?? "") ?? .german
        lockText = UserDefaults.standard.bool(forKey: "lockText")
        consent = UserDefaults.standard.bool(forKey: "consent")
        loadHistory()
        interruptedObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if type == AVAudioSession.InterruptionType.began.rawValue {
                Task { @MainActor in
                    guard let self, self.listening else { return }
                    await self.stop()
                    self.message = "Прослушивание прервано системным аудио. Запустите снова."
                }
            }
        }
    }

    func loadHistory() {
        guard !historyLoaded else { return }
        do {
            phrases = try LocalHistory.load()
            historyLoaded = true
        } catch { message = "История пока недоступна: \(error.localizedDescription)" }
    }

    func refreshReadiness() async {
        let status = await LanguageAvailability().status(from: direction.source, to: direction.target)
        ready = status == .installed && direction.recognizer?.supportsOnDeviceRecognition == true
            && SFSpeechRecognizer.authorizationStatus() == .authorized
            && AVAudioApplication.shared.recordPermission == .granted
            && ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func requestPermissions() async {
        _ = await AVAudioApplication.requestRecordPermission()
        _ = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        await refreshReadiness()
    }

    func toggle() async throws {
        if transitioning { throw TranslatorFailure.busy }
        if listening { await stop() }
        else { try await start() }
    }

    func start() async throws {
        if listening { return }
        guard !transitioning else { throw TranslatorFailure.busy }
        transitioning = true
        defer { transitioning = false }
        message = nil
        guard consent else { throw TranslatorFailure.consent }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVAudioApplication.shared.recordPermission == .granted else { throw TranslatorFailure.permissions }
        await refreshReadiness()
        guard await LanguageAvailability().status(from: direction.source, to: direction.target) == .installed
        else { throw TranslatorFailure.models }
        guard let recognizer = direction.recognizer, recognizer.supportsOnDeviceRecognition
        else { throw TranslatorFailure.offlineSpeech }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw TranslatorFailure.activities }
        loadHistory()
        guard historyLoaded else {
            throw NSError(domain: "MediLingo", code: 4, userInfo: [NSLocalizedDescriptionKey: "Разблокируйте устройство после перезагрузки, чтобы открыть историю."])
        }

        // End stale activities from an earlier process, not a current recording.
        for old in Activity<ListeningActivity>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
        self.recognizer = recognizer
        translationSession = TranslationSession(installedSource: direction.source, target: direction.target)
        conversationID = UUID()
        recognitionFailures = 0
        do {
            // iOS requires the recording Live Activity to remain active for AudioRecordingIntent.
            let newActivity = try Activity.request(
                attributes: ListeningActivity(started: Date(), direction: direction.title),
                content: ActivityContent(state: .init(label: "Слушаю", latest: "", running: true), staleDate: nil),
                pushType: nil
            )
            activity = newActivity
            let session = AVAudioSession.sharedInstance()
            // A Shortcuts invocation is a background launch. A nonmixable
            // session may not interrupt other audio while the app is backgrounded.
            do {
                try session.setCategory(.playAndRecord, mode: .measurement,
                                        options: [.mixWithOthers, .defaultToSpeaker])
                try session.setActive(true)
            } catch {
                let underlying = error as NSError
                let description = "Не удалось включить микрофон: \(underlying.localizedDescription) (\(underlying.domain), \(underlying.code))."
                throw NSError(domain: "MediLingo.AudioActivation", code: underlying.code,
                              userInfo: [NSLocalizedDescriptionKey: description,
                                         NSUnderlyingErrorKey: underlying])
            }
            let node = audio.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw TranslatorFailure.noInput }
            let sink = input
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in sink.append(buffer) }
            tapInstalled = true
            listening = true
            beginSegment()
            audio.prepare()
            try audio.start()
            monitor()
            activityWatch = Task { [weak self] in
                for await state in newActivity.activityStateUpdates {
                    guard let self, !Task.isCancelled else { break }
                    if state == .dismissed || state == .ended {
                        if self.listening { await self.stop() }
                        break
                    }
                }
            }
        } catch {
            await tearDown()
            message = error.localizedDescription
            throw error
        }
    }

    private func beginSegment() {
        guard listening, let recognizer else { return }
        let id = UUID()
        activeID = id
        segmentStarted = Date()
        lastChange = Date()
        lastText = ""
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        request = req
        recognition = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            let errorMessage = error?.localizedDescription
            let isNoSpeech = (error as NSError?)?.code == 1110
            Task { @MainActor in
                guard let self, self.listening, self.activeID == id else { return }
                if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.recognitionFailures = 0
                    self.receive(text, id: id)
                }
                if let errorMessage, text == nil && !isNoSpeech {
                    self.recognitionFailures += 1
                    if self.recognitionFailures >= 4 {
                        await self.stop()
                        self.message = "Распознавание остановлено: \(errorMessage)"
                        return
                    }
                }
                if final || errorMessage != nil {
                    self.finishSegment(restart: false)
                    if errorMessage != nil {
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                    guard self.listening, self.activeID == nil else { return }
                    self.beginSegment()
                }
            }
        }
        input.replace(req)
    }

    private func receive(_ text: String, id: UUID) {
        guard text != lastText, let conversationID else { return }
        lastText = text
        lastChange = Date()
        if let index = phrases.firstIndex(where: { $0.id == id }) {
            phrases[index].original = text
            phrases[index].translationError = false
        } else {
            phrases.append(Phrase(id: id, conversationID: conversationID, date: Date(),
                                  direction: direction, original: text, translated: ""))
        }
        persist()
        // Each update replaces this phrase in the queue, not its complete conversation.
        enqueueTranslation(id)
    }

    private func finishSegment(restart: Bool) {
        input.replace(nil)
        activeID = nil
        request?.endAudio()
        recognition?.cancel()
        recognition = nil
        request = nil
        if restart && listening { beginSegment() }
    }

    private func monitor() {
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.listening, !Task.isCancelled else { return }
                // Rotate short recognition requests without requiring a new microphone tap.
                // A long pause never ends the overall listening session.
                let now = Date()
                if self.activeID != nil &&
                    ((!self.lastText.isEmpty && now.timeIntervalSince(self.lastChange) > 2.2)
                      || now.timeIntervalSince(self.segmentStarted) > 35) {
                    self.finishSegment(restart: true)
                }
                if !self.audio.isRunning {
                    await self.stop()
                    self.message = "Микрофон остановлен системой. Запустите перевод снова."
                    return
                }
            }
        }
    }

    private func enqueueTranslation(_ id: UUID) {
        if !queue.contains(id) { queue.append(id) }
        guard translateWorker == nil else { return }
        translateWorker = Task { [weak self] in
            guard let self else { return }
            await self.drainTranslations()
        }
    }

    private func drainTranslations() async {
        while !queue.isEmpty && !Task.isCancelled {
            let id = queue.removeFirst()
            guard let item = phrases.first(where: { $0.id == id }) else { continue }
            let source = item.original
            do {
                let session = translationSession ?? TranslationSession(installedSource: item.direction.source,
                                                                       target: item.direction.target)
                let result = try await session.translate(source).targetText
                if let index = phrases.firstIndex(where: { $0.id == id }) {
                    phrases[index].translatedSource = source
                    phrases[index].translated = result
                    phrases[index].translationError = false
                    persist()
                    if listening && item.conversationID == conversationID && phrases.last?.id == id && Date().timeIntervalSince(lastActivityUpdate) >= 1.5 {
                        lastActivityUpdate = Date()
                        await activity?.update(ActivityContent(state: .init(label: "Слушаю",
                            latest: lockText ? String(result.prefix(360)) : "", running: true), staleDate: nil))
                    }
                }
            } catch {
                if let index = phrases.firstIndex(where: { $0.id == id }), phrases[index].original == source {
                    phrases[index].translationError = true
                    persist()
                    message = "Перевод недоступен: \(error.localizedDescription). Оригинальный текст сохранён."
                }
            }
        }
        translateWorker = nil
    }

    func stop() async {
        guard listening || activity != nil else { return }
        guard !transitioning else { return }
        transitioning = true
        defer { transitioning = false }
        await tearDown()
        // Allow already recognized text to finish translating; stop microphone at once.
        if let worker = translateWorker { await worker.value }
        translationSession = nil
    }

    private func tearDown() async {
        listening = false
        watchdog?.cancel(); watchdog = nil
        activityWatch?.cancel(); activityWatch = nil
        finishSegment(restart: false)
        audio.stop()
        if tapInstalled {
            audio.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        audio.reset()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let old = activity
        activity = nil
        await old?.end(ActivityContent(state: .init(label: "Остановлено", latest: "", running: false),
                                        staleDate: nil), dismissalPolicy: .immediate)
    }

    private func persist() {
        do { try LocalHistory.save(phrases) }
        catch { message = "Не удалось сохранить историю: \(error.localizedDescription)" }
    }

    func deleteConversation(_ id: UUID) {
        guard !listening && !transitioning else { return }
        phrases.removeAll { $0.conversationID == id }
        persist()
    }

    func deleteAll() {
        guard !listening && !transitioning else { return }
        phrases = []
        persist()
    }
}
