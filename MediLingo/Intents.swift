import AppIntents

// A background recording intent, NOT an "Open App" shortcut.
// AudioRecordingIntent permits systems to manage the recording indicator;
// LiveActivityIntent also identifies the background Live Activity start.
struct ToggleListeningIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Начать или остановить перевод"
    static let description = IntentDescription("Включает и выключает офлайн-перевод без открытия приложения.")
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ListeningEngine.shared.toggle()
        return .result()
    }
}

struct StartListeningIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Начать перевод"
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ListeningEngine.shared.start()
        return .result()
    }
}

struct StopListeningIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Остановить перевод"
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult {
        await ListeningEngine.shared.stop()
        return .result()
    }
}

struct MediLingoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ToggleListeningIntent(),
                    phrases: ["Переключить перевод в \(.applicationName)"],
                    shortTitle: "Вкл/выкл перевод", systemImageName: "mic.fill")
        AppShortcut(intent: StartListeningIntent(),
                    phrases: ["Начать перевод в \(.applicationName)"],
                    shortTitle: "Начать перевод", systemImageName: "waveform")
        AppShortcut(intent: StopListeningIntent(),
                    phrases: ["Остановить перевод в \(.applicationName)"],
                    shortTitle: "Остановить", systemImageName: "stop.fill")
    }
}
