import Photos

/// A set of photos to sort: the whole library or one period of time.
struct PhotoGroup: Identifiable, Equatable {
    enum Period: Equatable {
        case everything
        case interval(DateInterval)
        /// The same day and month in earlier years.
        case onThisDay(month: Int, day: Int, beforeYear: Int)
    }

    static let everythingID = "everything"

    let id: String
    let title: String
    let period: Period
    var total = 0
    var sorted = 0
    /// Photos to show for it, the best first. Empty if it only has deleted things.
    private(set) var covers: [PHAsset] = []
    private var coverRanks: [Int] = []

    var cover: PHAsset? { covers.first }
    var unsorted: Int { total - sorted }
    var fraction: Double { total == 0 ? 0 : Double(sorted) / Double(total) }

    func contains(_ date: Date?) -> Bool {
        if case .everything = period { return true }
        guard let date else { return false }

        switch period {
        case .everything:
            return true
        case .interval(let interval):
            // DateInterval.contains includes the end, which belongs to the next period.
            return date >= interval.start && date < interval.end
        case .onThisDay(let month, let day, let beforeYear):
            let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
            return parts.month == month && parts.day == day && (parts.year ?? beforeYear) < beforeYear
        }
    }

    init(id: String, title: String, period: Period) {
        self.id = id
        self.title = title
        self.period = period
    }

    /// `rank` says how good a cover the photo is. Nil if it can't be one.
    mutating func count(_ photo: PHAsset, isSorted: Bool, rank: Int?) {
        total += 1
        if isSorted { sorted += 1 }
        guard let rank else { return }
        let place = coverRanks.firstIndex { $0 < rank } ?? coverRanks.count
        guard place < 3 else { return }
        covers.insert(photo, at: place)
        coverRanks.insert(rank, at: place)
        if covers.count > 3 {
            covers.removeLast()
            coverRanks.removeLast()
        }
    }
}

struct PhotoGroups {
    var everything = PhotoGroup(
        id: PhotoGroup.everythingID, title: "Unsorted", period: .everything)
    var recent: [PhotoGroup] = []
    var months: [PhotoGroup] = []
    var years: [PhotoGroup] = []
    /// The newest photos that weren't sorted when the library was loaded.
    private(set) var unsorted: [PHAsset] = []

    init() {}

    init(now: Date) {
        let calendar = Calendar.current
        if let week = calendar.dateInterval(of: .weekOfYear, for: now) {
            recent.append(PhotoGroup(id: "week", title: "This week", period: .interval(week)))
        }
        if let month = calendar.dateInterval(of: .month, for: now) {
            recent.append(PhotoGroup(id: "month", title: "This month", period: .interval(month)))
        }
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        if let year = today.year, let month = today.month, let day = today.day {
            recent.append(PhotoGroup(
                id: "onThisDay",
                title: "On this day",
                period: .onThisDay(month: month, day: day, beforeYear: year)))
        }
    }

    /// Counts a photo in every group it belongs to. Photos must arrive newest
    /// first, so each month and year is finished before the next one starts.
    mutating func add(_ photo: PHAsset, isSorted: Bool, isDeleted: Bool) {
        var rank: Int?
        if !isDeleted {
            // Favorites make the best covers, and screenshots the worst.
            rank = photo.isFavorite ? 2 : photo.mediaSubtypes.contains(.photoScreenshot) ? 0 : 1
        }
        if !isSorted && unsorted.count < 60 { unsorted.append(photo) }
        everything.count(photo, isSorted: isSorted, rank: rank)
        guard let date = photo.creationDate else { return }

        for index in recent.indices where recent[index].contains(date) {
            recent[index].count(photo, isSorted: isSorted, rank: rank)
        }

        if months.last?.contains(date) != true,
           let interval = Calendar.current.dateInterval(of: .month, for: date) {
            months.append(PhotoGroup(
                id: "month-\(interval.start.timeIntervalSince1970)",
                title: date.formatted(.dateTime.month(.wide).year()),
                period: .interval(interval)))
        }
        if !months.isEmpty { months[months.count - 1].count(photo, isSorted: isSorted, rank: rank) }

        if years.last?.contains(date) != true,
           let interval = Calendar.current.dateInterval(of: .year, for: date) {
            years.append(PhotoGroup(
                id: "year-\(interval.start.timeIntervalSince1970)",
                title: date.formatted(.dateTime.year()),
                period: .interval(interval)))
        }
        if !years.isEmpty { years[years.count - 1].count(photo, isSorted: isSorted, rank: rank) }
    }

    /// Updates the sorted counts after a photo is filed (+1) or unfiled (-1).
    mutating func changeSorted(date: Date?, by amount: Int) {
        everything.sorted += amount
        Self.changeSorted(in: &recent, date: date, by: amount)
        Self.changeSorted(in: &months, date: date, by: amount)
        Self.changeSorted(in: &years, date: date, by: amount)
    }

    private static func changeSorted(in groups: inout [PhotoGroup], date: Date?, by amount: Int) {
        for index in groups.indices where groups[index].contains(date) {
            groups[index].sorted += amount
        }
    }

    /// The months of one year that have photos, newest first.
    func months(in year: PhotoGroup) -> [PhotoGroup] {
        months.filter { month in
            guard case .interval(let interval) = month.period else { return false }
            return year.contains(interval.start)
        }
    }

    func group(withID id: String) -> PhotoGroup? {
        if id == everything.id { return everything }
        return recent.first { $0.id == id }
            ?? months.first { $0.id == id }
            ?? years.first { $0.id == id }
    }
}
