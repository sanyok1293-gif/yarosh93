import SwiftUI
import Translation
import UIKit

private let appMint = Color(red: 0.39, green: 0.91, blue: 0.75)
private let appSurface = Color(red: 0.10, green: 0.14, blue: 0.18)
private let appBackdrop = Color(red: 0.04, green: 0.07, blue: 0.10)

struct HomeView: View {
    @ObservedObject var engine: ListeningEngine
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSetup = false
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            listeningTab
            .tabItem { Label("Перевод", systemImage: "waveform") }
            .tag(0)

            NavigationStack { HistoryView(engine: engine) }
                .tabItem { Label("История", systemImage: "clock") }
                .tag(1)
        }
        .tint(appMint)
        .sheet(isPresented: $showSetup, onDismiss: {
            Task { await engine.refreshReadiness() }
        }) { NavigationStack { SetupView(engine: engine) } }
        .task {
            await engine.refreshReadiness()
            if !engine.ready && !engine.listening { showSetup = true }
        }
        .onChange(of: engine.direction) { _, _ in
            Task { await engine.refreshReadiness() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { engine.loadHistory(); await engine.refreshReadiness() } }
        }
    }


    private var listeningTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    directionControl
                    setupCallout
                    messageCallout
                    conversation
                }
                .padding(20)
            }
            .background(appBackdrop)
            .safeAreaInset(edge: .bottom) {
                startStop
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial)
            }
            .navigationTitle("MediLingo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSetup = true } label: {
                        Image(systemName: "gearshape").font(.title2)
                    }
                    .accessibilityLabel("Настройки")
                }
            }
        }
    }

    @ViewBuilder private var setupCallout: some View {
        if !engine.ready && !engine.listening {
            Button {
                showSetup = true
            } label: {
                Label("Настроить офлайн-перевод", systemImage: "arrow.down.circle")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(appMint.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
            }
            .foregroundStyle(appMint)
        }
    }

    @ViewBuilder private var messageCallout: some View {
        if let message = engine.message {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                Text(message)
            }
            .font(.subheadline)
            .foregroundStyle(Color.orange)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(appSurface, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Circle().fill(engine.listening ? .red : (engine.ready ? appMint : .gray))
                .frame(width: 11, height: 11)
            Text(engine.listening ? "Слушаю непрерывно" : (engine.ready ? "Офлайн готов" : "Требуется настройка"))
                .font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "lock.shield")
            Text("На устройстве").font(.caption)
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private var directionControl: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Слушаю").font(.caption).foregroundStyle(.secondary)
                Text(engine.direction.sourceName).font(.title3.bold())
            }
            Spacer()
            Button {
                engine.direction = engine.direction == .german ? .russian : .german
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.title2.weight(.semibold))
                    .frame(width: 50, height: 50)
                    .background(appMint.opacity(0.15), in: Circle())
            }
            .disabled(engine.listening || engine.transitioning)
            .accessibilityLabel("Поменять языки местами")
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("Перевожу").font(.caption).foregroundStyle(.secondary)
                Text(engine.direction.targetName).font(.title3.bold())
            }
        }
        .padding(18)
        .background(appSurface, in: RoundedRectangle(cornerRadius: 20))
    }

    private var conversation: some View {
        let items = engine.phrases.filter { $0.conversationID == engine.conversationID }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Текущий разговор").font(.headline).foregroundStyle(.secondary)
            if let latest = items.last {
                PhraseCard(phrase: latest, large: true)
                ForEach(Array(items.dropLast().reversed())) { phrase in
                    PhraseCard(phrase: phrase, large: false)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "waveform")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(appMint)
                    Text(engine.listening ? "Жду речь…" : "Готов к разговору")
                        .font(.largeTitle.bold())
                    Text(engine.listening ? "Говорите как обычно. Паузы не выключат микрофон." :
                        "Нажми «Начать перевод». Здесь появится текст на выбранном языке.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 230, alignment: .leading)
                .padding(24)
                .background(appSurface, in: RoundedRectangle(cornerRadius: 22))
            }
        }
    }

    private var startStop: some View {
        Button {
            Task {
                do { try await engine.toggle() }
                catch { engine.message = error.localizedDescription }
            }
        } label: {
            HStack(spacing: 12) {
                if engine.transitioning { ProgressView().tint(.black) }
                else { Image(systemName: engine.listening ? "stop.fill" : "mic.fill") }
                Text(engine.listening ? "Остановить" : "Начать перевод").font(.title2.bold())
            }
            .frame(maxWidth: .infinity, minHeight: 66)
            .foregroundStyle(engine.listening ? .white : .black)
            .background(engine.listening ? Color.red : appMint, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .disabled(engine.transitioning)
        .accessibilityHint("Начинает или останавливает прослушивание")
    }
}

struct PhraseCard: View {
    let phrase: Phrase
    var large: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(phrase.direction.title).font(.caption.weight(.semibold)).foregroundStyle(appMint)
                Spacer()
                Text(phrase.date, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            Text(phrase.original)
                .font(.body)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Divider()
            Text(phrase.translated.isEmpty ? (phrase.translationError ? "Перевод недоступен" : "Перевожу…") : phrase.translated)
                .font(large ? .title2.weight(.semibold) : .title3)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .accessibilityLabel("Перевод: \(phrase.translated)")
            if !phrase.translated.isEmpty && phrase.translatedSource != phrase.original {
                Text("Уточняется…").font(.caption).foregroundStyle(.secondary)
            }
            if phrase.translationError {
                Label("Оригинал сохранён", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(appSurface, in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct ConversationSummary: Identifiable {
    let id: UUID
    let first: Phrase
    let last: Phrase
    let count: Int

    var preview: String {
        last.translated.isEmpty ? last.original : last.translated
    }
}

struct HistoryView: View {
    @ObservedObject var engine: ListeningEngine
    @State private var deleting = false

    private var summaries: [ConversationSummary] {
        let grouped = Dictionary(grouping: engine.phrases, by: \.conversationID)
        var result: [ConversationSummary] = []
        for (id, items) in grouped {
            let ordered = items.sorted { $0.date < $1.date }
            if let first = ordered.first, let last = ordered.last {
                result.append(ConversationSummary(id: id, first: first, last: last, count: items.count))
            }
        }
        return result.sorted { $0.first.date > $1.first.date }
    }

    var body: some View {
        Group {
            if summaries.isEmpty {
                ContentUnavailableView("Пока нет разговоров", systemImage: "text.bubble",
                                       description: Text("Переведённые фразы будут сохраняться здесь."))
            } else {
                historyList
            }
        }
        .navigationTitle("История")
        .toolbar {
            if !summaries.isEmpty {
                Button(role: .destructive) { deleting = true } label: {
                    Image(systemName: "trash")
                }
                .disabled(engine.listening || engine.transitioning)
                .accessibilityLabel("Удалить всю историю")
            }
        }
        .confirmationDialog("Удалить всю историю?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { engine.deleteAll() }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var historyList: some View {
        List(summaries) { summary in
            NavigationLink {
                ConversationDetailView(engine: engine, summary: summary)
            } label: {
                ConversationRow(summary: summary)
            }
            .swipeActions {
                Button(role: .destructive) {
                    engine.deleteConversation(summary.id)
                } label: { Label("Удалить", systemImage: "trash") }
                .disabled(engine.listening || engine.transitioning)
            }
        }
    }
}

private struct ConversationRow: View {
    let summary: ConversationSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(summary.first.date.formatted(date: .abbreviated, time: .shortened))
                .font(.headline)
            Text(summary.preview)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text("\(summary.count) фраз · \(summary.first.direction.title)")
                .font(.caption)
                .foregroundStyle(appMint)
        }
        .padding(.vertical, 7)
    }
}

private struct ConversationDetailView: View {
    @ObservedObject var engine: ListeningEngine
    let summary: ConversationSummary

    private var items: [Phrase] {
        engine.phrases.filter { $0.conversationID == summary.id }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(items) { phrase in
                    PhraseCard(phrase: phrase, large: false)
                }
            }
            .padding(16)
        }
        .background(appBackdrop)
        .navigationTitle(summary.first.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ShareLink(item: exportText) {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("Поделиться текстом")
        }
    }

    private var exportText: String {
        items.map { phrase in
            let translation: String
            if phrase.translated.isEmpty {
                translation = "[перевод недоступен]"
            } else if phrase.translatedSource == phrase.original {
                translation = phrase.translated
            } else {
                translation = "\(phrase.translated) [предварительный перевод]"
            }
            return "\(phrase.date.formatted(date: .omitted, time: .shortened)) · \(phrase.direction.title)\n\(phrase.original)\n\(translation)"
        }.joined(separator: "\n\n")
    }
}

struct SetupView: View {
    @ObservedObject var engine: ListeningEngine
    @Environment(\.dismiss) private var dismiss
    @State private var configuration: TranslationSession.Configuration?
    @State private var configuringDirection = Direction.german
    @State private var modelStatus = "Проверь языки"
    @State private var loading = false
    @State private var permissionsLoading = false

    var body: some View {
        Form {
            Section("1. Разрешения") {
                Button {
                    permissionsLoading = true
                    Task {
                        await engine.requestPermissions()
                        permissionsLoading = false
                    }
                } label: {
                    Label("Разрешить микрофон и распознавание", systemImage: "mic")
                }
                .disabled(permissionsLoading || engine.listening)
                Toggle("Собеседники согласны на распознавание и сохранение текста", isOn: $engine.consent)
                    .disabled(engine.listening)
            }
            Section("2. Офлайн-языки") {
                ForEach(Direction.allCases) { direction in
                    Button {
                        configuringDirection = direction
                        configuration = .init(source: direction.source, target: direction.target)
                        configuration?.invalidate()
                        loading = true
                        modelStatus = "Загрузка или проверка \(direction.title)…"
                    } label: {
                        Label("Подготовить \(direction.title)", systemImage: "arrow.down.circle")
                    }
                    .disabled(loading || engine.listening)
                }
                if loading { ProgressView() }
                Text(modelStatus).font(.footnote)
                Text("Первичная загрузка требует интернета. После неё приложению не нужен сервер для перевода.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("3. Кнопка действия") {
                Text("Команды → MediLingo → Начать или остановить перевод. Добавь только это действие. Затем Настройки → Кнопка действия → Команда.")
                    .font(.callout)
                Text("Не добавляй «Открыть приложение»: эта команда требует разблокировки.")
                    .font(.footnote).foregroundStyle(.secondary)
                Toggle("Показывать перевод на экране блокировки", isOn: $engine.lockText)
                    .disabled(engine.listening)
                Text("По умолчанию виден только статус микрофона; медицинский текст скрыт.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Конфиденциальность") {
                Text("Звук не сохраняется. Оригинальный текст и перевод хранятся на iPhone. Уведомляй собеседника до начала. Не полагайся только на машинный перевод при важных медицинских решениях.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Настройка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        .translationTask(configuration) { session in
            do {
                try await session.prepareTranslation()
                let result = try await session.translate(configuringDirection.sample)
                modelStatus = "Готово: \(result.targetText)"
            } catch {
                modelStatus = "Не удалось загрузить: \(error.localizedDescription)"
            }
            loading = false
            await engine.refreshReadiness()
        }
    }
}
