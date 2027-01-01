import Photos
import SwiftUI

/// The home tab: how far you are, and your photos by period as cards to sort. Also
/// the sheet for switching to another batch while sorting.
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
    @ScaledMetric(relativeTo: .largeTitle) private var percentSize: CGFloat = 44

    private static let gap: CGFloat = 8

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
                    VStack(alignment: .leading, spacing: 24) {
                        progressCard
                        recentCards
                        library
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
        let upNext = model.upNext
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(percentText(for: everything))
                        .font(.system(size: percentSize, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("\(everything.sorted.formatted()) of \(everything.total.formatted()) sorted")
                        .font(.footnote)
                        .foregroundColor(Theme.secondaryText)
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if !upNext.isEmpty {
                    Button {
                        open(everything)
                    } label: {
                        PhotoFan(photos: upNext)
                    }
                    .buttonStyle(CardButtonStyle())
                    // The button below does the same.
                    .accessibilityHidden(true)
                }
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

    /// Periods without photos are left out.
    @ViewBuilder
    private var recentCards: some View {
        let groups = model.groups.recent.filter { $0.total > 0 }
        let covers = distinctCovers(of: groups)
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Recent")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Self.gap) {
                    ForEach(groups) { group in
                        GroupCard(group: group, title: group.title, photos: [covers[group.id]], height: 148) {
                            open(group)
                        }
                    }
                }
            }
        }
    }

    /// This week and this month often have the same best photo.
    private func distinctCovers(of groups: [PhotoGroup]) -> [String: PHAsset] {
        var covers: [String: PHAsset] = [:]
        for group in groups {
            covers[group.id] = group.covers.first { !covers.values.contains($0) } ?? group.cover
        }
        return covers
    }

    /// Months are shown one year at a time.
    private var library: some View {
        let years = model.groups.years
        let index = years.firstIndex { $0.id == yearID } ?? 0
        let months = years.isEmpty ? [] : model.groups.months(in: years[index])
        return VStack(spacing: Self.gap) {
            Picker("Group by", selection: $span.animation(.easeOut(duration: 0.2))) {
                ForEach(Span.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)

            switch span {
            case .months:
                if !years.isEmpty { yearBar(years, at: index) }
                monthCards(months)
                    // Shorter years leave room below, so the page doesn't jump.
                    .frame(minHeight: tallestYear, alignment: .top)
                    .id(months.first?.id)
                    .transition(.opacity)
            case .years:
                yearCards(years)
                    .padding(.top, Self.gap)
                    .transition(.opacity)
            }
        }
    }

    private func monthCards(_ months: [PhotoGroup]) -> some View {
        let column = GridItem(.flexible(), spacing: Self.gap)
        return LazyVGrid(columns: [column, column], spacing: Self.gap) {
            ForEach(months) { month in
                GroupCard(
                    group: month, title: month.monthName, photos: [month.cover],
                    height: GroupCard.height
                ) {
                    open(month)
                }
            }
        }
    }

    /// Each year shows a photo from up to four of its months.
    private func yearCards(_ years: [PhotoGroup]) -> some View {
        LazyVStack(spacing: Self.gap) {
            ForEach(years) { year in
                let covers: [PHAsset?] = model.groups.months(in: year)
                    .compactMap(\.cover).prefix(4).map { Optional($0) }
                GroupCard(
                    group: year, title: year.title,
                    photos: covers.isEmpty ? [nil] : covers,
                    height: GroupCard.height
                ) {
                    open(year)
                }
            }
        }
    }

    private var tallestYear: CGFloat {
        let groups = model.groups
        let rows = groups.years.map { (groups.months(in: $0).count + 1) / 2 }.max() ?? 0
        return CGFloat(rows) * (GroupCard.height + Self.gap)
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

    private func percentText(for group: PhotoGroup) -> String {
        // Rounded down, so 100% only shows when nothing is left.
        let percent = Int(group.fraction * 100)
        return percent == 0 && group.sorted > 0 ? "<1%" : "\(percent)%"
    }
}

private extension PhotoGroup {
    /// Without the year, for where that is already shown.
    var monthName: String {
        guard case .interval(let interval) = period else { return title }
        return interval.start.formatted(.dateTime.month(.wide))
    }
}

/// A period with a photo from it, how much is in it and how far you are.
private struct GroupCard: View {
    static let height: CGFloat = 132

    let group: PhotoGroup
    let title: String
    /// Side by side. Nil shows an icon.
    let photos: [PHAsset?]
    let height: CGFloat
    let action: () -> Void

    private var isDone: Bool { group.unsorted == 0 }

    private var size: String {
        group.total == 1 ? "1 item" : "\(group.total.formatted()) items"
    }

    private var status: String {
        isDone ? "All sorted" : "\(group.unsorted.formatted()) left"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                ForEach(photos.indices, id: \.self) { CoverPhoto(asset: photos[$0]) }
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.1), location: 0.3),
                        .init(color: .black.opacity(0.8), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                    // Below each other on a narrow card or with large numbers.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            Text(size)
                            Spacer(minLength: 0)
                            Text(status)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(size)
                            Text(status)
                        }
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .opacity(0.85)
                    ProgressBar(
                        fraction: group.fraction, height: 4, track: .white.opacity(0.35))
                        .padding(.top, 4)
                }
                .foregroundColor(.white)
                .lineLimit(1)
                .padding(10)
            }
            .overlay(alignment: .topTrailing) {
                if isDone { Tick().padding(8) }
            }
            .frame(height: height)
            .card()
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(
            "\(group.title), \(group.sorted.formatted()) of \(group.total.formatted()) sorted")
        .accessibilityAction { action() }
    }
}

/// The next photos to sort, like cards in a hand.
private struct PhotoFan: View {
    /// Up to three. The first one is in front.
    let photos: [PHAsset]

    var body: some View {
        ZStack {
            ForEach(photos.indices.reversed(), id: \.self) { index in
                let side: CGFloat = index == 0 ? 0 : index == 1 ? 1 : -1
                CoverPhoto(asset: photos[index])
                    .frame(width: 72, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.white.opacity(0.9), lineWidth: 2))
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    .rotationEffect(.degrees(side * 11))
                    .offset(x: side * 30, y: abs(side) * 5)
            }
        }
        .frame(width: 156, height: 112)
    }
}

/// A photo cropped to whatever space it gets.
private struct CoverPhoto: View {
    let asset: PHAsset?
    @StateObject private var loader = PhotoLoader()

    var body: some View {
        Theme.pressed
            .overlay {
                if let image = loader.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if asset == nil {
                    Image(systemName: "photo")
                        .foregroundColor(Theme.secondaryText)
                }
            }
            .clipped()
            .onAppear { load() }
            .onChange(of: asset?.localIdentifier) { _ in load() }
            .onDisappear { loader.clear() }
    }

    private func load() {
        if let asset {
            loader.load(asset, pixels: 500, contentMode: .aspectFill)
        } else {
            loader.clear()
        }
    }
}
