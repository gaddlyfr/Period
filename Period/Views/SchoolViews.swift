import SwiftUI

/// Zakładka „Terminarz”: sprawdziany, kartkówki i zadania od dziś, pogrupowane po dniach.
struct AgendaView: View {
    @Environment(AppModel.self) private var model

    /// „dziś”, „jutro”, „za 3 dni”, „pon., 15 gru”.
    static func relativeDay(_ dayKey: String, now: Date) -> String {
        let calendar = SchoolCalendar.calendar
        guard let day = SchoolCalendar.date(fromDayKey: dayKey) else { return dayKey }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: day).day ?? 0
        switch days {
        case 0: return String(localized: "dziś")
        case 1: return String(localized: "jutro")
        case 2...6: return String(localized: "za \(days) dni")
        default: return day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    var body: some View {
        let upcoming = model.schoolData.upcoming(from: model.now)
        let days = Array(Set(upcoming.map(\.dayKey))).sorted()
        if upcoming.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(model.schoolData.eventsAvailable ? "Brak wpisów w terminarzu." : "Nie udało się pobrać terminarza.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .card()
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    if !model.schoolData.eventsAvailable {
                        Text("Nie udało się odświeżyć terminarza. Pokazuję zapisane wpisy.")
                            .font(.caption).foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ForEach(days, id: \.self) { day in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(SchoolCalendar.date(fromDayKey: day)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? day)
                                    .font(.caption.weight(.semibold))
                                    .textCase(.uppercase)
                                    .foregroundStyle(Theme.Colors.accentLight)
                                Spacer()
                                Text(Self.relativeDay(day, now: model.now))
                                    .font(.caption)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                            }
                            ForEach(upcoming.filter { $0.dayKey == day }) { event in
                                HStack(alignment: .top, spacing: Theme.Spacing.s) {
                                    Image(systemName: event.kind.symbol)
                                        .foregroundStyle(event.kind.isAssessment ? Theme.Colors.error : Theme.Colors.accentLight)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.title)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(Theme.Colors.textPrimary)
                                        if !event.content.isEmpty {
                                            Text(event.content)
                                                .font(.caption)
                                                .foregroundStyle(Theme.Colors.textSecondary)
                                                .lineLimit(3)
                                        }
                                    }
                                    Spacer()
                                    if let no = event.lessonNo {
                                        Text("\(no). lekcja").font(.caption).foregroundStyle(Theme.Colors.textSecondary)
                                    }
                                }
                            }
                        }
                        .card()
                    }
                }
            }
            .frame(maxHeight: PopoverView.planListMaxHeight + 60)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Zakładka „Poczta”: wiadomości i ogłoszenia szkoły.
struct InboxView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.schoolData
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack {
                    Text("Wiadomości").font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(Theme.Colors.accentLight)
                    if let unread = data.unreadMessages, unread > 0 {
                        Text("\(unread) nieprzeczytane").font(.caption).foregroundStyle(Theme.Colors.error)
                    }
                    Spacer()
                    Button("Otwórz skrzynkę") { model.openInbox() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.accentLight)
                }
                if !data.messagesAvailable && !data.messages.isEmpty {
                    if let issue = data.inboxIssue { Text(issue.message).font(.caption) }
                    Text("Nie udało się odświeżyć poczty. Pokazuję zapisane wiadomości.")
                        .font(.caption).foregroundStyle(Theme.Colors.textSecondary)
                }
                if !data.messagesAvailable && data.messages.isEmpty {
                    Text(data.inboxIssue?.message ?? String(localized: "Nie udało się pobrać wiadomości. Otwórz skrzynkę w przeglądarce."))
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .card()
                } else if data.messages.isEmpty {
                    Text("Brak wiadomości.").foregroundStyle(Theme.Colors.textSecondary).card()
                } else {
                    VStack(spacing: 0) {
                        ForEach(data.messages.prefix(10)) { message in
                            MessageRow(message: message)
                            if message.id != data.messages.prefix(10).last?.id {
                                Divider().overlay(Theme.Colors.border)
                            }
                        }
                    }
                    .padding(.vertical, Theme.Spacing.xs)
                    .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.Colors.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.Colors.border))
                }

                if !data.notices.isEmpty || data.noticesAvailable == false {
                    Text("Ogłoszenia").font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(Theme.Colors.accentLight)
                    if data.noticesAvailable == false {
                        Text(data.notices.isEmpty ? "Nie udało się pobrać ogłoszeń." : "Nie udało się odświeżyć ogłoszeń. Pokazuję zapisane wpisy.")
                            .font(.caption).foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ForEach(data.notices.prefix(5)) { notice in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                if !notice.wasRead { Circle().fill(Theme.Colors.accent).frame(width: 6, height: 6) }
                                Text(notice.subject).font(.callout.weight(.semibold)).foregroundStyle(Theme.Colors.textPrimary)
                                Spacer()
                                if let date = notice.date {
                                    Text(date.formatted(.dateTime.day().month(.abbreviated)))
                                        .font(.caption)
                                        .foregroundStyle(Theme.Colors.textSecondary)
                                }
                            }
                            Text(notice.content)
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .lineLimit(4)
                        }
                        .card()
                    }
                }
            }
        }
        .frame(maxHeight: PopoverView.planListMaxHeight + 60)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct MessageRow: View {
    let message: LibrusMessage

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            Circle()
                .fill(message.isRead ? Color.clear : Theme.Colors.accent)
                .frame(width: 7, height: 7)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(message.sender)
                        .font(.callout.weight(message.isRead ? .regular : .semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                    if message.hasAttachment {
                        Image(systemName: "paperclip").font(.caption).foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Spacer()
                    if let date = message.date {
                        Text(date.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                Text(message.topic)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                if !message.preview.isEmpty {
                    Text(message.preview)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
    }
}

/// Okienko dodawania notatki do lekcji.
struct NoteEditor: View {
    let lesson: Lesson
    let onSave: (String, Bool) -> Void
    @State private var text = ""
    @State private var oneTime = true

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Notatka: \(lesson.subject)").font(.headline)
            TextField("np. przynieść cyrkiel", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { save() }
            Picker("Kiedy", selection: $oneTime) {
                Text("Tylko na tę lekcję").tag(true)
                Text("Przy każdej lekcji").tag(false)
            }
            .pickerStyle(.radioGroup)
            Text("Przypomnienie przyjdzie 10 minut przed lekcją.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Zapisz", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(width: 300)
    }

    private func save() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        onSave(text, oneTime)
    }
}
