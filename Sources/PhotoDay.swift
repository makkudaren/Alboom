import Photos

/// The result of a fetch, with some items left out if needed. Only keeps positions,
/// so a large library isn't copied.
final class PhotoList {
    /// Whether timelines show what's in the Delete album. Kept on the device.
    static let showsDeletedKey = "showsDeleted"

    private let result: PHFetchResult<PHAsset>
    /// The positions to show, in order. Nil shows everything.
    private let shown: [Int]?

    init(_ result: PHFetchResult<PHAsset> = PHFetchResult(), hiding hiddenIDs: Set<String> = []) {
        self.result = result
        guard !hiddenIDs.isEmpty else {
            shown = nil
            return
        }
        var positions: [Int] = []
        result.enumerateObjects { photo, index, _ in
            if !hiddenIDs.contains(photo.localIdentifier) { positions.append(index) }
        }
        shown = positions
    }

    var count: Int { shown?.count ?? result.count }

    func object(at index: Int) -> PHAsset {
        result.object(at: shown?[index] ?? index)
    }

    func index(of photo: PHAsset) -> Int? {
        let position = result.index(of: photo)
        guard position != NSNotFound else { return nil }
        guard let shown else { return position }
        return shown.firstIndex(of: position)
    }
}

/// Photos sorted by date, newest first, and split into days.
struct PhotoTimeline {
    let photos: PhotoList
    let days: [PhotoDay]

    /// Takes a moment for a large library, so call it in the background.
    init(_ photos: PhotoList = PhotoList()) {
        self.photos = photos
        days = PhotoDay.split(photos)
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

    /// Splits photos into days. They have to be sorted by date, newest first.
    static func split(_ photos: PhotoList) -> [PhotoDay] {
        let calendar = Calendar.current
        var starts: [(index: Int, date: Date?)] = []
        var day: DateInterval?
        for index in 0..<photos.count {
            let date = photos.object(at: index).creationDate
            let isSameDay = date.map { day?.contains($0) == true } ?? (day == nil)
            if index > 0 && isSameDay { continue }
            day = date.flatMap { calendar.dateInterval(of: .day, for: $0) }
            starts.append((index, date))
        }

        var month: DateInterval?
        var days: [PhotoDay] = []
        for (offset, start) in starts.enumerated() {
            let end = offset + 1 < starts.count ? starts[offset + 1].index : photos.count
            guard let date = start.date else {
                days.append(PhotoDay(
                    id: .distantPast, title: "No date", monthTitle: nil, range: start.index..<end))
                continue
            }
            var monthTitle: String?
            if month?.contains(date) != true {
                month = calendar.dateInterval(of: .month, for: date)
                monthTitle = date.formatted(.dateTime.month(.wide).year())
            }
            days.append(PhotoDay(
                id: calendar.startOfDay(for: date),
                title: dayTitle(for: date, in: calendar),
                monthTitle: monthTitle,
                range: start.index..<end))
        }
        return days
    }

    private static func dayTitle(for date: Date, in calendar: Calendar) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }
}
