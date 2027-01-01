import SwiftUI

/// The home tab: progress and what to sort. Also the sheet for
/// switching to another batch while sorting.
struct OverviewView: View {
    private enum Span: String, CaseIterable {
        case months = "Months"
        case years = "Years"
    }

    @ObservedObject var model: SorterModel
    var onClose: (() -> Void)?
    @State private var span = Span.months
    /// The year whose months are shown. Nil means the newest one.
    @State private var yearID: String?

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: onClose == nil ? "Album Sorter" : "Choose what to sort",
                subtitle: onClose == nil ? "Your progress, and what to sort next" : "Pick a period",
                onClose: onClose)

            if model.groups.everything.total == 0 {
                MessageView(
                    icon: "photo",
                    title: "Nothing to sort yet",
                    message: "Photos and videos you take or save will show up here.",
                    actionTitle: "Check again"
                ) {
                    Task { await model.reload() }
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        progressCard
                        groupCard(title: "Recent", groups: model.groups.recent)
                        libraryCard
                    }
                    .padding(16)
                }
            }
        }
        .background(Theme.page.ignoresSafeArea())
    }

    private func open(_ group: PhotoGroup) {
        model.open(group)
        onClose?()
    }

    private var progressCard: some View {
        let everything = model.groups.everything
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(everything.sorted.formatted()) of \(everything.total.formatted()) sorted")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text(percentText(for: everything))
                    .font(.caption)
                    .foregroundColor(Theme.secondaryText)
            }
            ProgressBar(fraction: everything.fraction)

            if everything.unsorted > 0 {
                Button {
                    open(everything)
                } label: {
                    Text("Sort \(everything.unsorted.formatted()) unsorted")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Label("Everything is sorted", systemImage: "checkmark")
                    .font(.footnote)
                    .foregroundColor(Theme.secondaryText)
            }
        }
        .padding(16)
        .card()
    }

    /// Months are shown one year at a time.
    private var libraryCard: some View {
        let years = model.groups.years
        let index = years.firstIndex { $0.id == yearID } ?? 0
        let shownMonths = years.isEmpty ? [] : model.groups.months(in: years[index])
        return VStack(spacing: 0) {
            Picker("Group by", selection: $span.animation(.easeOut(duration: 0.2))) {
                ForEach(Span.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(12)

            Theme.hairline.frame(height: 1)
            if span == .months && !years.isEmpty {
                yearBar(years, at: index)
                Theme.hairline.frame(height: 1)
            }
            rows(for: span == .months ? shownMonths : years)
                .id(span == .months ? shownMonths.first?.id : span.rawValue)
                .transition(.opacity)
        }
        .card()
        // Shorter years leave room below, so the page doesn't jump.
        .frame(minHeight: tallestCard, alignment: .top)
    }

    private var tallestCard: CGFloat {
        let groups = model.groups
        let counts = groups.years.map { groups.months(in: $0).count } + [groups.years.count]
        return CGFloat(counts.max() ?? 0) * 52 + 112
    }

    private func yearBar(_ years: [PhotoGroup], at index: Int) -> some View {
        HStack {
            yearButton(years, at: index + 1) { title in
                Image(systemName: "chevron.left")
                Text(title)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(years[index].title)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
            yearButton(years, at: index - 1) { title in
                Text(title)
                Image(systemName: "chevron.right")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.footnote)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
    }

    /// Empty past the newest and oldest year.
    @ViewBuilder
    private func yearButton<Content: View>(
        _ years: [PhotoGroup], at index: Int, @ViewBuilder label: (String) -> Content
    ) -> some View {
        if years.indices.contains(index) {
            let year = years[index]
            Button {
                withAnimation(.easeOut(duration: 0.2)) { yearID = year.id }
            } label: {
                HStack(spacing: 6) { label(year.title) }
                    .foregroundColor(Theme.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show \(year.title)")
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private func groupCard(title: String, groups: [PhotoGroup]) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 12)
            Theme.hairline.frame(height: 1)
            rows(for: groups)
        }
        .card()
    }

    private func rows(for groups: [PhotoGroup]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(groups) { group in
                GroupRow(group: group) { open(group) }
            }
        }
        .padding(4)
    }

    private func percentText(for group: PhotoGroup) -> String {
        // Rounded down, so 100% only shows when nothing is left.
        let percent = Int(group.fraction * 100)
        if percent == 0 && group.sorted > 0 {
            return "Less than 1% of your library is sorted"
        }
        return "\(percent)% of your library is sorted"
    }
}

private struct GroupRow: View {
    let group: PhotoGroup
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text(group.title)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if group.total > 0 && group.unsorted == 0 {
                        Image(systemName: "checkmark")
                            .foregroundColor(Theme.secondaryText)
                    }
                    Text(status)
                        .foregroundColor(Theme.secondaryText)
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundColor(Theme.secondaryText)
                }
                .font(.footnote)
                ProgressBar(fraction: group.fraction, height: 3)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .disabled(group.total == 0)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(group.title), \(status)")
        .accessibilityAction { action() }
    }

    private var status: String {
        if group.total == 0 { return "Nothing here" }
        if group.unsorted == 0 { return "All \(group.total.formatted()) sorted" }
        return "\(group.sorted.formatted()) of \(group.total.formatted())"
    }
}
