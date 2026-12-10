import SwiftUI

/// Zakładki okienka — każda ma rozsądną wysokość, więc okienko nie zasłania Docka.
enum PopoverTab: String, CaseIterable, Identifiable {
    case now, plan, agenda, inbox, countdown

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .now: "Teraz"
        case .plan: "Plan"
        case .agenda: "Terminarz"
        case .inbox: "Poczta"
        case .countdown: "Odliczanie"
        }
    }

    var symbol: String {
        switch self {
        case .now: "clock.fill"
        case .plan: "calendar"
        case .agenda: "list.bullet.clipboard"
        case .inbox: "envelope.fill"
        case .countdown: "hourglass"
        }
    }
}

struct PopoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @AppStorage("popoverTab") private var tab: PopoverTab = .now

    /// Najwyższa wysokość listy lekcji w zakładce Plan — dłuższy plan przewija się wewnątrz.
    static let planListMaxHeight: CGFloat = 330

    private var visibleTabs: [PopoverTab] {
        model.showCountdowns ? PopoverTab.allCases : [.now, .plan, .agenda, .inbox]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            header
            UpdateBanner(checker: model.updates)
            if model.mode == .needsLogin {
                LoginView()
            } else {
                TabBar(tabs: visibleTabs, selection: Binding(
                    get: { visibleTabs.contains(tab) ? tab : .now },
                    set: { tab = $0 }
                ), badge: model.schoolData.unreadMessages ?? model.schoolData.messages.filter { !$0.isRead }.count)
                Group {
                    switch visibleTabs.contains(tab) ? tab : .now {
                    case .now:
                        NowCard()
                        UpcomingToday { withAnimation(Theme.spring) { tab = .plan } }
                    case .plan:
                        DayPicker()
                        ScrollView {
                            LessonList(dayKey: model.selectedDayKey)
                        }
                        .frame(maxHeight: Self.planListMaxHeight)
                        .fixedSize(horizontal: false, vertical: true)
                    case .agenda:
                        AgendaView()
                    case .inbox:
                        InboxView()
                    case .countdown:
                        if model.countdowns.isEmpty && model.schoolData.upcomingAssessments(from: model.now).isEmpty {
                            Text("Brak odliczań.")
                                .foregroundStyle(Theme.Colors.textSecondary)
                        } else {
                            CountdownCard()
                        }
                    }
                }
                .transition(.opacity)
                if let error = model.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.lastDiagnostics != nil {
                    Button {
                        model.copyDiagnostics()
                    } label: {
                        Label("Kopiuj szczegóły (bez hasła)", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help(Text("Kopiuje trasę logowania: kody HTTP, adresy bez parametrów i nazwy ciasteczek. Bez hasła i bez wartości ciasteczek."))
                }
            }
            footer
        }
        .padding(Theme.Spacing.l)
        .frame(width: 430)
        .background(Theme.Colors.background)
        .tint(Theme.Colors.accent)
        .onAppear { model.selectedDayKey = model.defaultDayKey() }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "bell.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.accentGradient)
            Text("Period")
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.Colors.textPrimary)
            if model.mode == .demo {
                Text("DEMO")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.Colors.accent.opacity(0.25)))
                    .foregroundStyle(Theme.Colors.accentLight)
            }
            Spacer()
            Text(model.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.callout)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var footer: some View {
        HStack(spacing: Theme.Spacing.m) {
            if model.mode != .needsLogin {
                Button {
                    Task { await model.refresh() }
                } label: {
                    if model.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .help(Text("Odśwież"))
                .accessibilityLabel(Text("Odśwież"))
                .keyboardShortcut("r")
                if let updated = model.lastUpdated {
                    Text("Aktualizacja: \(updated.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            Spacer()
            Button {
                openSettings()
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Image(systemName: "gearshape")
            }
            .help(Text("Ustawienia"))
            .accessibilityLabel(Text("Ustawienia"))
            .keyboardShortcut(",")
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .help(Text("Zakończ"))
            .accessibilityLabel(Text("Zakończ"))
            .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Theme.Colors.textSecondary)
    }
}

/// Karta „teraz”: bieżąca lekcja z paskiem postępu albo następna lekcja.
struct NowCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let now = model.now
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            switch model.status {
            case let .lesson(lesson, endsAt):
                caption("Teraz · \(lesson.lessonNo). lekcja")
                Text(lesson.subject).font(.title2.weight(.bold)).foregroundStyle(Theme.Colors.textPrimary)
                details(lesson)
                LessonProgressBar(fraction: ScheduleEngine.progress(of: lesson, at: now))
                Text("Koniec za \(ScheduleEngine.minutesText(until: endsAt, from: now)) (\(ScheduleEngine.timeText(endsAt)))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textSecondary)
            case let .breakTime(next), let .beforeSchool(next):
                caption(isBreak ? "Przerwa · następna lekcja" : "Pierwsza lekcja")
                Text(next.subject).font(.title2.weight(.bold)).foregroundStyle(Theme.Colors.textPrimary)
                details(next)
                Text("Za \(ScheduleEngine.minutesText(until: next.start, from: now)) (\(ScheduleEngine.timeText(next.start)))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(Theme.Colors.accentLight)
            case let .dayOver(next):
                caption("Koniec lekcji na dziś 🎉")
                if let next {
                    Text("Następna: \(next.subject)")
                        .font(.headline)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text("\(next.start.formatted(.dateTime.weekday(.wide))), \(ScheduleEngine.timeText(next.start))")
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            case .noLessons:
                caption(model.isRefreshing ? "Pobieranie planu…" : "Brak planu")
                Text(model.isRefreshing ? "Chwilka…" : "Nie ma lekcji w tym i następnym tygodniu.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .card()
    }

    private var isBreak: Bool {
        if case .breakTime = model.status { return true }
        return false
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(Theme.Colors.accentLight)
    }

    private func details(_ lesson: Lesson) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            detailsRow(lesson)
            ForEach(model.events(for: lesson)) { event in
                Label(event.content.isEmpty ? event.title : "\(event.title): \(event.content)", systemImage: event.kind.symbol)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(event.kind.isAssessment ? Theme.Colors.error : Theme.Colors.accentLight)
            }
            ForEach(model.notes(for: lesson)) { note in
                Label(note.text, systemImage: "note.text")
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.warning)
            }
        }
    }

    private func detailsRow(_ lesson: Lesson) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            if let room = lesson.classroom {
                Label(room, systemImage: "door.left.hand.open")
            }
            if let teacher = lesson.teacher {
                Label(teacher, systemImage: "person")
            }
            if lesson.hasChange {
                StatusBadge(status: lesson.status)
            }
        }
        .font(.callout)
        .foregroundStyle(Theme.Colors.textSecondary)
        .lineLimit(1)
    }
}

/// Wybór dnia: dni z planem (bieżący i następny tydzień), kropka przy dniach ze zmianami.
struct DayPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(model.availableDays, id: \.self) { key in
                    let date = SchoolCalendar.date(fromDayKey: key) ?? Date()
                    let selected = key == model.selectedDayKey
                    let isToday = key == SchoolCalendar.dayKey(model.now)
                    Button {
                        withAnimation(Theme.spring) { model.selectedDayKey = key }
                    } label: {
                        VStack(spacing: 2) {
                            Text(date.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.caption.weight(.semibold))
                            Text(date.formatted(.dateTime.day()))
                                .font(.callout.weight(.bold).monospacedDigit())
                            Circle()
                                .fill(model.hasChanges(on: key) ? Theme.Colors.warning : .clear)
                                .frame(width: 5, height: 5)
                        }
                        .frame(width: 44, height: 52)
                        .foregroundStyle(selected ? .white : (isToday ? Theme.Colors.accentLight : Theme.Colors.textSecondary))
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(selected ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.Colors.surface))
                        )
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.Colors.border))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide))))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

struct LessonList: View {
    @Environment(AppModel.self) private var model
    let dayKey: String

    var body: some View {
        let lessons = model.lessons(on: dayKey)
        VStack(spacing: 0) {
            if lessons.isEmpty {
                Text("Brak lekcji tego dnia.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(Theme.Spacing.l)
            } else {
                ForEach(lessons) { lesson in
                    LessonRow(lesson: lesson, isCurrent: isCurrent(lesson), isPast: lesson.end <= model.now)
                    if lesson.id != lessons.last?.id {
                        Divider().overlay(Theme.Colors.border)
                    }
                }
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.Colors.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.Colors.border))
    }

    private func isCurrent(_ lesson: Lesson) -> Bool {
        if case let .lesson(current, _) = model.status { return current.id == lesson.id }
        return false
    }
}

struct LessonRow: View {
    @Environment(AppModel.self) private var model
    let lesson: Lesson
    let isCurrent: Bool
    let isPast: Bool
    @State private var editingNote = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Text("\(lesson.lessonNo)")
                .font(.callout.weight(.bold).monospacedDigit())
                .foregroundStyle(isCurrent ? .white : Theme.Colors.textSecondary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(isCurrent ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.Colors.elevated)))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.s) {
                    Text(lesson.subject)
                        .font(.body.weight(isCurrent ? .semibold : .regular))
                        .strikethrough(lesson.isCanceled, color: Theme.Colors.error)
                        .foregroundStyle(lesson.isCanceled ? Theme.Colors.textSecondary : Theme.Colors.textPrimary)
                        .lineLimit(1)
                    if lesson.hasChange {
                        StatusBadge(status: lesson.status)
                    }
                }
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(2)
                ForEach(model.events(for: lesson)) { event in
                    Label(event.content.isEmpty ? event.kind.title : "\(event.category?.capitalizedFirst ?? event.kind.title): \(event.content)",
                          systemImage: event.kind.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(event.kind.isAssessment ? Theme.Colors.error : Theme.Colors.accentLight)
                        .lineLimit(2)
                }
                ForEach(model.notes(for: lesson)) { note in
                    Label(note.text, systemImage: note.isOneTime ? "note.text" : "pin.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.warning)
                        .lineLimit(2)
                        .contextMenu {
                            Button("Usuń notatkę", role: .destructive) { model.removeNote(note) }
                        }
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            VStack(alignment: .trailing, spacing: 2) {
                Text(ScheduleEngine.timeText(lesson.start))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let room = lesson.classroom {
                    Text(String(localized: "s. \(room)"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(roomChanged ? Theme.Colors.warning : Theme.Colors.textSecondary)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .background(isCurrent ? Theme.Colors.accent.opacity(0.12) : .clear)
        .opacity(isPast && !isCurrent ? 0.5 : 1)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Dodaj notatkę…") { editingNote = true }
            ForEach(model.notes(for: lesson)) { note in
                Button("Usuń: \(note.text)", role: .destructive) { model.removeNote(note) }
            }
        }
        .popover(isPresented: $editingNote, arrowEdge: .leading) {
            NoteEditor(lesson: lesson) { text, oneTime in
                model.addNote(text, for: lesson, oneTime: oneTime)
                editingNote = false
            }
        }
    }

    private var roomChanged: Bool {
        if case .roomChange = lesson.status { return true }
        return false
    }

    private var detailText: String {
        var parts: [String] = []
        switch lesson.status {
        case let .substitution(originalSubject, originalTeacher):
            if let originalSubject { parts.append(String(localized: "zamiast: \(originalSubject)")) }
            if let originalTeacher, originalSubject == nil { parts.append(String(localized: "za: \(originalTeacher)")) }
        case let .roomChange(originalClassroom):
            if let originalClassroom { parts.append(String(localized: "było: s. \(originalClassroom)")) }
        default:
            break
        }
        if let teacher = lesson.teacher { parts.insert(teacher, at: 0) }
        if let group = lesson.group { parts.append(group) }
        if let note = lesson.note { parts.append(note) }
        let time = "\(ScheduleEngine.timeText(lesson.start))–\(ScheduleEngine.timeText(lesson.end))"
        return ([time] + parts).joined(separator: " · ")
    }
}

struct StatusBadge: View {
    let status: Lesson.Status

    var body: some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.2)))
            .foregroundStyle(color)
            .fixedSize()
    }

    private var title: LocalizedStringKey {
        switch status {
        case .normal: ""
        case .canceled: "Odwołana"
        case .substitution: "Zastępstwo"
        case .roomChange: "Zmiana sali"
        }
    }

    private var color: Color {
        switch status {
        case .normal: Theme.Colors.textSecondary
        case .canceled: Theme.Colors.error
        case .substitution: Theme.Colors.accentLight
        case .roomChange: Theme.Colors.warning
        }
    }
}

/// Pasek postępu lekcji w kolorach motywu.
struct LessonProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Colors.border)
                Capsule()
                    .fill(Theme.accentGradient)
                    .frame(width: max(6, proxy.size.width * min(max(fraction, 0), 1)))
                    .shadow(color: Theme.Colors.accent.opacity(0.6), radius: 4)
            }
        }
        .frame(height: 6)
        .animation(Theme.spring, value: fraction)
        .accessibilityElement()
        .accessibilityLabel(Text("Postęp lekcji"))
        .accessibilityValue(Text("\(Int(fraction * 100)) procent"))
    }
}

/// Odliczanie: koniec lekcji, weekend, święta, ferie, wakacje.
struct CountdownCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Odliczanie")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Theme.Colors.accentLight)
            ForEach(model.schoolData.upcomingAssessments(from: model.now)) { event in
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: event.kind.symbol)
                        .foregroundStyle(Theme.Colors.error)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    Text(event.title)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Text(AgendaView.relativeDay(event.dayKey, now: model.now))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
            ForEach(model.countdowns) { countdown in
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: countdown.symbol)
                        .foregroundStyle(Theme.accentGradient)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    Text(countdown.title)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Spacer()
                    Text(Countdowns.text(from: model.now, to: countdown.target))
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .contentTransition(.numericText())
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

/// Pasek zakładek w kolorach motywu.
struct TabBar: View {
    let tabs: [PopoverTab]
    @Binding var selection: PopoverTab
    var badge: Int?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let selected = tab == selection
                Button {
                    withAnimation(Theme.spring) { selection = tab }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.symbol)
                            .overlay(alignment: .topTrailing) {
                                if tab == .inbox, let unread = badge, unread > 0 {
                                    Text("\(unread)")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 3)
                                        .background(Capsule().fill(Theme.Colors.error))
                                        .foregroundStyle(.white)
                                        .offset(x: 10, y: -6)
                                }
                            }
                        Text(tab.title).font(.caption)
                    }
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .foregroundStyle(selected ? .white : Theme.Colors.textSecondary)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(selected ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.clear))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.Colors.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.Colors.border))
    }
}

/// Zakładka „Teraz”: kolejne lekcje dziś (maks. 4) i skrót do pełnego planu.
struct UpcomingToday: View {
    @Environment(AppModel.self) private var model
    let showPlan: () -> Void

    static let limit = 4

    var body: some View {
        let today = SchoolCalendar.dayKey(model.now)
        let upcoming = model.lessons(on: today).filter { $0.end > model.now }
        let next = upcoming.filter { lesson in
            if case let .lesson(current, _) = model.status { return lesson.id != current.id }
            return true
        }
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !next.isEmpty {
                Text("Dalej dzisiaj")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.Colors.accentLight)
                VStack(spacing: 0) {
                    ForEach(next.prefix(Self.limit)) { lesson in
                        LessonRow(lesson: lesson, isCurrent: false, isPast: false)
                        if lesson.id != next.prefix(Self.limit).last?.id {
                            Divider().overlay(Theme.Colors.border)
                        }
                    }
                }
                .padding(.vertical, Theme.Spacing.xs)
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.Colors.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.Colors.border))
            }
            Button(action: showPlan) {
                Label(next.count > Self.limit ? "Cały plan (+\(next.count - Self.limit))" : "Cały plan", systemImage: "calendar")
                    .font(.callout)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.Colors.accentLight)
        }
    }
}
