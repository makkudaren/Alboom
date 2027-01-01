import Photos

/// Photos sorted by date, newest first, and split into days.
struct PhotoTimeline {
    let photos: PHFetchResult<PHAsset>
    let days: [PhotoDay]

    /// Takes a moment for a large library, so call it in the background.
    init(_ photos: PHFetchResult<PHAsset> = PHFetchResult()) {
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
    static func split(_ photos: PHFetchResult<PHAsset>) -> [PhotoDay] {
        let calendar = Calendar.current
        var starts: [(index: Int, date: Date?)] = []
        var day: DateInterval?
        photos.enumerateObjects { photo, index, _ in
            let date = photo.creationDate
            let isSameDay = date.map { day?.contains($0) == true } ?? (day == nil)
            if index > 0 && isSameDay { return }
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
