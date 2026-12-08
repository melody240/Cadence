import SwiftUI

// MARK: - Search Sheet (日程 & 提醒)

struct ScheduleSearchSheet: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    let onSelectEvent: (TimelineEvent) -> Void
    let onSelectReminder: (TimelineReminder) -> Void

    @State private var query = ""
    @State private var scope: SearchScope = .all
    @State private var results: [ScheduleSearchResult] = []
    @State private var isSearching = false
    @FocusState private var searchFocused: Bool

    private enum SearchScope: String, CaseIterable, Identifiable {
        case all, events, reminders
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "全部"
            case .events: "日程"
            case .reminders: "提醒"
            }
        }
    }

    private var filteredResults: [ScheduleSearchResult] {
        switch scope {
        case .all:
            return results
        case .events:
            return results.filter {
                if case .event = $0.payload { return true }
                return false
            }
        case .reminders:
            return results.filter {
                if case .reminder = $0.payload { return true }
                return false
            }
        }
    }

    private var recentSuggestedItems: [ScheduleSearchResult] {
        var out: [ScheduleSearchResult] = []
        for ev in scheduleStore.events.prefix(3) {
            out.append(ScheduleSearchResult(
                id: "recent.ev.\(ev.id)",
                title: ev.title,
                subtitle: ev.location.isEmpty ? ev.calendarTitle : ev.location,
                date: ev.startDate,
                payload: .event(ev)
            ))
        }
        for rem in scheduleStore.orderedActiveReminders.prefix(4) {
            out.append(ScheduleSearchResult(
                id: "recent.rem.\(rem.id)",
                title: rem.title,
                subtitle: rem.listTitle,
                date: rem.dueDate,
                payload: .reminder(rem)
            ))
        }
        return out
    }

    var body: some View {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)

        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    CadenceMorphIcon(searchFocused ? .searchActive : .search, size: 15.5, strokeWidth: 2.0, spring: .snappy)
                        .foregroundStyle(searchFocused ? CadenceStudioPalette.violetAdaptive : CadenceStudioPalette.secondaryInk)

                    TextField("搜索日程或提醒", text: $query)
                        .font(.body)
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .focused($searchFocused)
                        .submitLabel(.search)

                    if !query.isEmpty {
                        Button {
                            query = ""
                            results = []
                        } label: {
                            CadenceMorphIcon(.xmark, size: 12, strokeWidth: 2.2, spring: .snappy)
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            searchFocused ? CadenceStudioPalette.violetAdaptive.opacity(0.5) : CadenceStudioPalette.hairline,
                            lineWidth: searchFocused ? 1.1 : 0.75
                        )
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)

                if !trimmedQuery.isEmpty && !results.isEmpty {
                    HStack(spacing: 7) {
                        ForEach(SearchScope.allCases) { item in
                            let selected = scope == item
                            Button {
                                store.playHaptic(.selection)
                                CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                    scope = item
                                }
                            } label: {
                                Text(item.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(selected ? CadenceStudioPalette.ctaInk : CadenceStudioPalette.secondaryInk)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 29)
                                    .background(
                                        selected ? CadenceStudioPalette.ctaFill : CadenceStudioPalette.stageWell,
                                        in: Capsule()
                                    )
                                    .overlay {
                                        if !selected {
                                            Capsule().strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                                        }
                                    }
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.95))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        if isSearching {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .padding(.top, 32)
                                Spacer()
                            }
                        } else if trimmedQuery.isEmpty {
                            let recent = recentSuggestedItems
                            if !recent.isEmpty {
                                Text("最近")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    .padding(.horizontal, 4)

                                ForEach(recent) { item in
                                    resultCard(item)
                                }
                            }
                        } else if filteredResults.isEmpty {
                            HStack {
                                Spacer()
                                Text("没有找到相关内容")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                    .padding(.top, 40)
                                Spacer()
                            }
                        } else {
                            ForEach(filteredResults) { item in
                                resultCard(item)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") {
                        store.playHaptic(.soft)
                        dismiss()
                    }
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
                }
            }
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else {
                    results = []
                    isSearching = false
                    return
                }
                isSearching = true
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                let found = await scheduleStore.search(query: q)
                guard !Task.isCancelled else { return }
                results = found
                isSearching = false
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    searchFocused = true
                }
            }
        }
    }

    private func resultCard(_ item: ScheduleSearchResult) -> some View {
        let dark = colorScheme == .dark
        let (accent, symbol): (Color, String) = {
            switch item.payload {
            case let .event(ev):
                return (ScheduleHexColor.color(hex: ev.calendarColorHex, dark: dark), "calendar")
            case let .reminder(rem):
                return (ReminderTimeCopy.accentColor(for: rem), "checklist")
            }
        }()

        return Button {
            store.playHaptic(.selection)
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                switch item.payload {
                case let .event(ev):
                    onSelectEvent(ev)
                case let .reminder(rem):
                    onSelectReminder(rem)
                }
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(accent.opacity(dark ? 0.18 : 0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: symbol)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(CadenceStudioPalette.ink)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        if let date = item.date {
                            Text(StudioDateFormatters.monthDayTime.string(from: date))
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(accent)
                        }
                        if !item.subtitle.isEmpty {
                            Text(item.date == nil ? item.subtitle : "· \(item.subtitle)")
                                .font(.system(size: 12))
                                .foregroundStyle(CadenceStudioPalette.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                CadenceMorphIcon(.chevronRight, size: 11.5, strokeWidth: 2.0, spring: .snappy)
                    .foregroundStyle(CadenceStudioPalette.secondaryInk)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
            }
        }
        .buttonStyle(CadencePressStyle(scale: 0.98))
    }
}

// MARK: - Reminder List Visibility Filter Sheet

struct ScheduleFilterSheet: View {
    @Environment(Store.self) private var store
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if !scheduleStore.allReminderLists.isEmpty {
                        if scheduleStore.listFilter.activeCount > 0 {
                            HStack {
                                Spacer()
                                Button("显示全部") {
                                    store.playHaptic(.selection)
                                    CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                        scheduleStore.updateListFilter(ScheduleReminderListFilter())
                                    }
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CadenceStudioPalette.violetAdaptive)
                            }
                            .padding(.horizontal, 4)
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(scheduleStore.allReminderLists.enumerated()), id: \.element.id) { idx, list in
                                let isVisible = !scheduleStore.listFilter.hiddenReminderListIDs.contains(list.id)
                                let accent = ScheduleHexColor.color(hex: list.colorHex, fallbackIndex: idx, dark: colorScheme == .dark)

                                Button {
                                    store.playHaptic(.selection)
                                    var next = scheduleStore.listFilter
                                    if isVisible {
                                        next.hiddenReminderListIDs.insert(list.id)
                                    } else {
                                        next.hiddenReminderListIDs.remove(list.id)
                                    }
                                    scheduleStore.updateListFilter(next)
                                } label: {
                                    HStack(spacing: 12) {
                                        Circle()
                                            .fill(accent)
                                            .frame(width: 9, height: 9)

                                        Text(list.title)
                                            .font(.system(size: 15.5, weight: .medium))
                                            .foregroundStyle(isVisible ? CadenceStudioPalette.ink : CadenceStudioPalette.secondaryInk)

                                        Spacer()

                                        ZStack {
                                            Circle()
                                                .fill(isVisible ? CadenceStudioPalette.mintCalm : Color.clear)
                                                .frame(width: 22, height: 22)
                                                .overlay {
                                                    Circle()
                                                        .strokeBorder(
                                                            isVisible
                                                                ? CadenceStudioPalette.mintCalm
                                                                : CadenceStudioPalette.secondaryInk.opacity(0.5),
                                                            lineWidth: 1.5
                                                        )
                                                }
                                            if isVisible {
                                                CadenceMorphIcon(.check, size: 12, strokeWidth: 2.5, spring: .bouncy)
                                                    .foregroundStyle(Color.white)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13.5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if idx < scheduleStore.allReminderLists.count - 1 {
                                    Rectangle()
                                        .fill(CadenceStudioPalette.hairline)
                                        .frame(height: 0.65)
                                        .padding(.leading, 37)
                                }
                            }
                        }
                        .background(CadenceStudioPalette.stageWell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(CadenceStudioPalette.hairline, lineWidth: 0.75)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(CadenceStudioPalette.canvas.ignoresSafeArea())
            .navigationTitle("列表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        store.playHaptic(.soft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
