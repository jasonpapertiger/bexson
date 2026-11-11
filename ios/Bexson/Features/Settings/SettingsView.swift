import SwiftUI

/// Appearance, this month's AI spend, sign out.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @AppStorage(AppearanceSetting.storageKey) private var appearance: AppearanceSetting = .system

    @State private var usage: BexsonAPI.Usage?
    @State private var usageFailed = false
    @State private var confirmsSignOut = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: { router.back() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Settings")
                        .bxType(.greeting)
                        .foregroundStyle(Color.bxInk)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 14)

                    SectionHeader(title: "Appearance").padding(.top, 28)
                    SegmentedPills(
                        options: AppearanceSetting.allCases.map { ($0, $0.title) },
                        selection: $appearance
                    )
                    .padding(.top, 12)
                    .accessibilityLabel("Appearance")
                    Text("Saved on this phone only.")
                        .bxType(.meta).foregroundStyle(Color.bxMuted)
                        .padding(.top, 8)

                    SectionHeader(title: "AI spend", detail: usage?.month.map(Self.monthName) ?? "This month")
                        .padding(.top, 30)
                    usageBlock.padding(.top, 12)

                    SectionHeader(title: "Calendars",
                                  detail: CalendarStore.shared.source == .sample ? "Sample data" : "On this iPhone")
                        .padding(.top, 30)
                    CalendarsSettings().padding(.top, 6)

                    SectionHeader(title: "Account").padding(.top, 30)
                    if let me = model.me {
                        HStack(spacing: 12) {
                            PersonAvatar(person: me, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(me.displayName).font(.geist(17, relativeTo: .body)).foregroundStyle(Color.bxInk)
                                if let email = me.email {
                                    Text(email).bxType(.meta).foregroundStyle(Color.bxMuted)
                                }
                            }
                        }
                        .padding(.top, 12)
                        .accessibilityElement(children: .combine)
                    }
                    Button { confirmsSignOut = true } label: {
                        Text("Sign out")
                            .font(.geist(16, .medium, relativeTo: .body))
                            .foregroundStyle(Color.bxDueOverdue)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Color.bxDueOverdueBg, in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 16)

                    Text("Bexson \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .bxType(.meta).foregroundStyle(Color.bxMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                }
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, 140)
            }
            .scrollIndicators(.hidden)
        }
        .overlay(alignment: .bottom) { BottomFade().ignoresSafeArea(edges: .bottom) }
        .task { await loadUsage() }
        .confirmationDialog("Sign out of Bexson?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await model.signOut() } }
        }
    }

    @ViewBuilder
    private var usageBlock: some View {
        if let usage {
            let ratio = usage.limitUsd > 0 ? min(usage.totalUsd / usage.limitUsd, 1) : 0
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(usage.totalUsd, format: .currency(code: "USD"))
                        .font(.geist(24, .medium, relativeTo: .title2))
                        .foregroundStyle(Color.bxInk)
                    Text("of \(usage.limitUsd.formatted(.currency(code: "USD").precision(.fractionLength(0))))")
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxMuted)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.bxDeep)
                        Capsule().fill(usage.level == "ok" ? Color.bxInk72 : Color.bxAccent)
                            .frame(width: max(6, geo.size.width * ratio))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
                Text(levelText(usage))
                    .font(.geist(14, relativeTo: .footnote))
                    .foregroundStyle(usage.level == "ok" ? Color.bxMuted : Color.bxAccentText)
            }
            .accessibilityElement(children: .combine)
        } else if usageFailed {
            Text("Spend isn't available right now.")
                .font(.geist(15, relativeTo: .subheadline)).foregroundStyle(Color.bxMuted)
        } else {
            ProgressView().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func levelText(_ usage: BexsonAPI.Usage) -> String {
        switch usage.level {
        case "over": "Over this month's limit. Chat uses the quickest model until the 1st."
        case "warning": "Close to this month's limit."
        default: "Well under this month's limit."
        }
    }

    private func loadUsage() async {
        do {
            usage = try await model.usageThisMonth()
        } catch {
            usageFailed = true
        }
    }

    /// "2026-11" → "November"
    static func monthName(_ month: String) -> String {
        guard let date = DayString.date(from: month + "-01") else { return month }
        return date.formatted(.dateTime.month(.wide))
    }
}

#Preview("Settings · Light") {
    PreviewHost { SettingsView() }
}

#Preview("Settings · Dark") {
    PreviewHost(scheme: .dark) { SettingsView() }
}

/// Connected calendars, each with a show/hide switch (same setting as the Upcoming filters).
private struct CalendarsSettings: View {
    var body: some View {
        let store = CalendarStore.shared
        VStack(alignment: .leading, spacing: 0) {
            ForEach(store.calendars) { cal in
                Toggle(isOn: Binding {
                    !store.hiddenCalendarIDs.contains(cal.id)
                } set: { _ in store.toggleVisibility(cal.id) }) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 4).fill(cal.swatch).frame(width: 14, height: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cal.name).font(.geist(16, relativeTo: .body)).foregroundStyle(Color.bxInk)
                            Text(cal.sourceLine + (cal.isReadOnly ? " · Read-only" : ""))
                                .bxType(.meta).foregroundStyle(Color.bxMuted).lineLimit(1)
                        }
                    }
                }
                .tint(.bxAccent)
                .frame(minHeight: 52)
            }
            if store.access == .denied {
                CalendarAccessCard().padding(.top, 8)
            }
            Text(store.source == .sample
                 ? "Sample events so you can try adding and editing."
                 : "These are the calendars on this iPhone. To add Google or work calendars, go to iOS Settings → Calendar → Accounts.")
                .bxType(.meta).foregroundStyle(Color.bxMuted)
                .padding(.top, 8)
        }
    }
}
