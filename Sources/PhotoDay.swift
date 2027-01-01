import Photos

/// The result of a fetch, with some items left out or in reverse if needed. Only keeps
/// positions, so a large library isn't copied.
final class PhotoList {
    /// Whether timelines show what's in the Delete album. Kept on the device.
    static let showsDeletedKey = "showsDeleted"

    private let result: PHFetchResult<PHAsset>
    /// The positions to show, in order. Nil shows everything.
    private let shown: [Int]?
    private let isReversed: Bool

    /// `shown` has to be in ascending order.
    init(
        _ result: PHFetchResult<PHAsset> = PHFetchResult(),
        showing shown: [Int]? = nil,
        reversed isReversed: Bool = false
    ) {
        self.result = result
        self.shown = shown
        self.isReversed = isReversed
    }

    var count: Int { shown?.count ?? result.count }

    func object(at index: Int) -> PHAsset {
        let place = placeInOrder(index)
        return result.object(at: shown?[place] ?? place)
    }

    /// The same calculation works both ways.
    private func placeInOrder(_ index: Int) -> Int {
        isReversed ? count - 1 - index : index
    }

    func index(of photo: PHAsset) -> Int? {
        let position = result.index(of: photo)
        guard position != NSNotFound else { return nil }
        guard let shown else { return placeInOrder(position) }
        var low = 0
        var high = shown.count
        while low < high {
            let middle = (low + high) / 2
            if shown[middle] < position { low = middle + 1 } else { high = middle }
        }
        return low < shown.count && shown[low] == position ? placeInOrder(low) : nil
    }
}

/// Photos sorted by date, newest first, and split into days. Or in another order, and
/// then they aren't split.
struct PhotoTimeline {
    let photos: PhotoList
    let days: [PhotoDay]
    let isByDate: Bool

    init() {
        self.init(PhotoList(), days: [])
    }

    init(inOrder photos: PhotoList) {
        self.photos = photos
        days = []
        isByDate = false
    }

    fileprivate init(_ photos: PhotoList, days: [PhotoDay]) {
        self.photos = photos
        self.days = days
        isByDate = true
    }
}

/// The days of a fetch, and where every item is in it. Making one goes through all
/// items, which takes a while for a large library. After that, leaving some out only
/// takes a moment.
final class PhotoIndex: @unchecked Sendable {
    private struct Day {
        let id: Date
        let title: String
        let month: String?
        /// Where the day's first photo is.
        let start: Int
    }

    private let result: PHFetchResult<PHAsset>
    private let positions: [String: Int]
    private let days: [Day]

    /// The items have to be sorted by date, newest first. Call it in the background.
    init(_ result: PHFetchResult<PHAsset>) {
        let calendar = Calendar.current
        var positions: [String: Int] = [:]
        positions.reserveCapacity(result.count)
        var days: [Day] = []
        var day: DateInterval?
        result.enumerateObjects { photo, index, _ in
            positions[photo.localIdentifier] = index
            let date = photo.creationDate
            let isSameDay = date.map { day?.contains($0) == true } ?? (day == nil)
            if index > 0 && isSameDay { return }
            day = date.flatMap { calendar.dateInterval(of: .day, for: $0) }
            guard let date else {
                days.append(Day(id: .distantPast, title: "No date", month: nil, start: index))
                return
            }
            days.append(Day(
                id: calendar.startOfDay(for: date),
                title: PhotoDay.title(for: date, in: calendar),
                month: date.formatted(.dateTime.month(.wide).year()),
                start: index))
        }
        self.result = result
        self.positions = positions
        self.days = days
    }

    /// Only works with positions, without looking at the photos again.
    func timeline(hiding hiddenIDs: Set<String> = []) -> PhotoTimeline {
        let hidden = hiddenIDs.compactMap { positions[$0] }.sorted()
        var shown: [Int]?
        if !hidden.isEmpty {
            var kept: [Int] = []
            kept.reserveCapacity(result.count)
            var next = 0
            for position in 0..<result.count {
                if next < hidden.count && hidden[next] == position {
                    next += 1
                } else {
                    kept.append(position)
                }
            }
            shown = kept
        }

        var shownDays: [PhotoDay] = []
        var hiddenBefore = 0
        var month: String?
        for (offset, day) in days.enumerated() {
            let start = day.start - hiddenBefore
            let end = offset + 1 < days.count ? days[offset + 1].start : result.count
            while hiddenBefore < hidden.count && hidden[hiddenBefore] < end { hiddenBefore += 1 }
            let range = start..<(end - hiddenBefore)
            if range.isEmpty { continue }
            shownDays.append(PhotoDay(
                id: day.id,
                title: day.title,
                monthTitle: day.month == month ? nil : day.month,
                range: range))
            month = day.month
        }
        return PhotoTimeline(PhotoList(result, showing: shown), days: shownDays)
    }
}

/// Keeps what a screen has gone through, so that it only does that again when the
/// library has changed.
final class PhotoIndexCache {
    private var entries: [String: (version: String, index: PhotoIndex)] = [:]

    /// `version` has to change when `fetch` would return something else.
    @MainActor
    func index(
        of name: String, version: String,
        fetch: @escaping @Sendable () -> PHFetchResult<PHAsset>
    ) async -> PhotoIndex {
        if let entry = entries[name], entry.version == version { return entry.index }
        let index = await Task.detached(priority: .userInitiated) { () -> PhotoIndex in
            PhotoIndex(fetch())
        }.value
        entries[name] = (version, index)
        return index
    }
}

/// One day in a timeline.
struct PhotoDay: Identifiable {
    let id: Date
    let title: String
    /// Set on the first day shown of each month.
    let monthTitle: String?
    /// Where the day's photos are in the list.
    let range: Range<Int>

    /// Short enough for the label beside the scroll handle.
    var shortTitle: String {
        id == .distantPast ? "No date" : id.formatted(date: .abbreviated, time: .omitted)
    }

    fileprivate static func title(for date: Date, in calendar: Calendar) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }
}
