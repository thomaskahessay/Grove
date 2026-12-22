import Foundation

/// Whether a lift is getting stronger, judged so one great day can't earn it and one bad day
/// can't lose it: two of the last three sessions must beat both of the earliest two.
enum StrengthTrend {
    case stronger(Gain)
    case weaker

    struct Gain {
        let from: LiftProgress.Session
        let to: LiftProgress.Session
        let weeks: Int

        /// "went from 135 lbs × 5 to 145 lbs × 5 in 6 weeks"
        func label(unit: String) -> String {
            "went from \(from.label(unit: unit)) to \(to.label(unit: unit)) in \(weeks) weeks"
        }
    }

    private static let earlyCount = 2
    private static let recentCount = 3
    private static let minimumWeeks = 3
    /// A lift not done for this long isn't "getting" stronger.
    private static let staleDays = 21

    /// `sessions` are the best sets of each workout, oldest first and all done the same way.
    /// Nil when there's too little history, or no clear change.
    init?(sessions: [LiftProgress.Session], now: Date = .now) {
        let calendar = Calendar.current
        func days(from start: Date, to end: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
        }
        guard sessions.count >= Self.earlyCount + Self.recentCount,
              let last = sessions.last, days(from: last.date, to: now) <= Self.staleDays else { return nil }

        let early = sessions.prefix(Self.earlyCount)
        let recent = sessions.suffix(Self.recentCount)
        let wins = recent.filter { session in early.allSatisfy { Self.isStronger(session, than: $0) } }
        if wins.count >= 2 {
            // From the better start, so a weak first day doesn't inflate the gain.
            guard let from = early.max(by: { $1.isBetter(than: $0) }),
                  let to = wins.last,
                  !Self.looksLikeUnitSwitch(from, to) else { return nil }
            let weeks = Int((Double(days(from: from.date, to: to.date)) / 7).rounded())
            guard weeks >= Self.minimumWeeks else { return nil }
            self = .stronger(Gain(from: from, to: to, weeks: weeks))
        } else if recent.filter({ session in early.allSatisfy { Self.isStronger($0, than: session) } }).count >= 2 {
            self = .weaker
        } else {
            return nil
        }
    }

    /// Never less weight, so the gain is plain to see. Swapping weight for reps doesn't count.
    private static func isStronger(_ new: LiftProgress.Session, than old: LiftProgress.Session) -> Bool {
        switch new.mode {
        case .none:
            // Epley's estimate, so adding weight only counts if it didn't cost too many reps.
            func estimate(_ session: LiftProgress.Session) -> Double { session.weight * (1 + Double(session.reps) / 30) }
            return new.weight >= old.weight && estimate(new) > estimate(old) * 1.02
        case .bodyweight:
            return Double(new.reps) > Double(old.reps) * 1.05
        case .weighted, .assisted:
            // Body weight isn't known, so weight and reps can't be traded off.
            return new.score >= old.score && new.reps >= old.reps && new.isBetter(than: old)
        }
    }

    /// Weights aren't converted when someone switches between kg and lbs, which looks like a
    /// lift changing by about 2.2 times. Better to miss a rare real gain that size.
    private static func looksLikeUnitSwitch(_ from: LiftProgress.Session, _ to: LiftProgress.Session) -> Bool {
        guard to.mode != .bodyweight, from.weight > 0, to.weight > 0 else { return false }
        return (1.9...2.6).contains(max(from.weight, to.weight) / min(from.weight, to.weight))
    }
}

/// The muscles getting stronger, each with the lifts that show it.
struct MuscleStrength {
    struct Proof {
        let exerciseName: String
        let gain: StrengthTrend.Gain
        let otherLifts: Int
    }

    private let proofs: [BodyRegion: Proof]

    /// Only a lift's main muscle gets credit, and more of its lifts must be improving than slipping.
    init(lifts: [LiftProgress], now: Date = .now) {
        var improving: [BodyRegion: [(lift: LiftProgress, gain: StrengthTrend.Gain)]] = [:]
        var slipping: [BodyRegion: Int] = [:]
        for lift in lifts {
            guard let region = lift.exercise.muscles.main else { continue }
            switch StrengthTrend(sessions: lift.trend, now: now) {
            case .stronger(let gain): improving[region, default: []].append((lift, gain))
            case .weaker: slipping[region, default: 0] += 1
            case nil: break
            }
        }
        proofs = improving.filter { $0.value.count > slipping[$0.key, default: 0] }.compactMapValues { lifts in
            // The lift trained most is the one people recognise.
            lifts.max { $0.lift.trend.count < $1.lift.trend.count }.map {
                Proof(exerciseName: $0.lift.exercise.name, gain: $0.gain, otherLifts: lifts.count - 1)
            }
        }
    }

    subscript(region: BodyRegion) -> Proof? { proofs[region] }

    /// "Getting stronger lately: chest, back and quads". Nil when there's nothing to celebrate.
    var summary: String? {
        let names = BodyRegion.allCases.filter { proofs[$0] != nil }.map { $0.rawValue.lowercased() }
        guard let last = names.last else { return nil }
        let list = names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
        return "Getting stronger lately: \(list)"
    }
}
