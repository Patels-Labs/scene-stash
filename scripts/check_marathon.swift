// Marathon scheduling: breaks, lights up, running over.
do {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ h: Double) -> Date { base.addingTimeInterval(h * 3600) }
    func film(_ n: String, _ m: Int) -> Piece { Piece(id: n.hashValue, isEpisode: false, name: n, detail: nil, poster: nil, backdrop: nil, minutes: m) }
    let hp = [film("1", 152), film("2", 161), film("3", 142), film("4", 157), film("5", 138), film("6", 153), film("7", 146), film("8", 130)]
    let sat = MarathonDay(start: at(10), end: at(23.5)), sun = MarathonDay(start: at(35), end: at(46))

    let over = MarathonPlan.plan(hp, days: [sat, sun], breakMinutes: 20, runOver: true)
    assert(over.days[0].count == 5, "five films on Saturday when the last may run over")
    assert(over.days[0].last!.overruns && over.days[0].last!.end == at(23.5 + 20.0 / 60), "Order of the Phoenix ends 23:50")
    assert(over.days[0][1].start == at(12 + 52.0 / 60), "second film starts after a 20 minute break")
    assert(over.days[1].count == 3 && over.left.isEmpty, "the rest on Sunday")

    let strict = MarathonPlan.plan(hp, days: [sat, sun], breakMinutes: 20, runOver: false)
    assert(strict.days[0].count == 4 && !strict.days[0].contains { $0.overruns }, "no overrun: the fifth moves to Sunday")
    assert(strict.days[1].count == 4 && strict.left.isEmpty)

    let tooLong = MarathonPlan.plan([film("x", 300)], days: [MarathonDay(start: at(20), end: at(22))], breakMinutes: 0, runOver: true)
    assert(tooLong.days[0].isEmpty && tooLong.left.count == 1, "a 5h film can't squeeze into a 2h evening, even running over")
    // Line-ups: a break after one piece only, and an open day where everything fits.
    var dune = film("dune", 167); dune.breakAfter = 30
    let mixed = MarathonPlan.plan([dune, film("ep", 50), film("ep2", 50)], days: [.open(at(14))], breakMinutes: 5, runOver: false)
    assert(mixed.left.isEmpty && mixed.days[0].count == 3, "an open day fits everything")
    assert(mixed.days[0][1].start == at(14 + 197.0 / 60), "30 minute break after Dune, not the usual 5")
    assert(mixed.days[0][2].start == at(14 + 252.0 / 60), "the usual 5 minutes after the episode")
    assert(!mixed.days[0].contains { $0.overruns })

    // Open days stop counting at 4am after their day; stop-by days at their stop-by.
    var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
    let open = MarathonDay.open(at(14))
    assert(open.isOpen && open.expires(utc) == utc.startOfDay(for: at(14)).addingTimeInterval(28 * 3600))
    assert(sat.expires(utc) == sat.end && !sat.isOpen)

    // Saved before breaks per piece existed: still decodes, with no break of its own.
    let old = #"[{"id":1,"isEpisode":false,"name":"Old","minutes":90}]"#.data(using: .utf8)!
    let decoded = try! JSONDecoder().decode([Piece].self, from: old)
    assert(decoded.count == 1 && decoded[0].breakAfter == nil)
    print("marathon checks passed")
}
