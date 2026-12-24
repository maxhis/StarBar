import Foundation

struct PlayStore: Sendable {
    let command: any Command
    let account: String
    let bucket: String

    private func options(_ package: String) -> [String] {
        ["--account", account, "--package", package]
    }

    func ratings(_ package: String, at now: Date) async throws -> [Rating] {
        struct Report: Decodable {
            struct Row: Decodable { let date, packageName, totalAverageRating: String }
            let rows: [Row]
        }
        let end = Day.calendar.startOfDay(for: now)
        let report: Report = try await command.json(.play, ["reports", "ratings"] + options(package) + [
            "--bucket", bucket, "--dimension", "overview",
            "--since", Day.month(Day.offset(end, by: -60)), "--until", Day.month(end)
        ])
        return try report.rows.compactMap { row in
            guard row.packageName == package else { throw Problem.format }
            guard let score = Double(row.totalAverageRating), (1...5).contains(score) else { return nil }
            return Rating(day: try Day.parse(row.date), score: score)
        }
    }

    func review(_ id: String, package: String) async throws -> Review {
        let args = ["reviews", "view", id] + options(package) + ["--timeout", "6s"]
        let row: Record
        do {
            row = try await command.json(.play, args)
        } catch let error as Problem where error == .timeout || error == .network {
            // Only retry this read. The outcome of an interrupted post may be unknown.
            try Task.checkCancellation()
            row = try await command.json(.play, args)
        }
        guard row.reviewId == id, let review = try row.decoded() else { throw Problem.format }
        return review
    }

    func reviews(_ package: String) async throws -> [Review] {
        struct List: Decodable { let reviews: [Record] }
        let list: List = try await command.json(.play, ["reviews", "list"] + options(package))
        return try list.reviews.compactMap { try $0.decoded() }
    }

    private struct Record: Decodable {
        struct Comment: Decodable {
            struct Stamp: Decodable { let seconds: String; let nanos: Int? }
            struct User: Decodable {
                let text, appVersionName: String?
                let starRating: Int
                let lastModified: Stamp
            }
            struct Developer: Decodable { let text: String }
            let userComment: User?
            let developerComment: Developer?
        }
        let reviewId: String
        let comments: [Comment]

        func decoded() throws -> Review? {
            guard comments.allSatisfy({ ($0.userComment != nil) != ($0.developerComment != nil) }) else {
                throw Problem.format
            }
            guard let user = comments.compactMap(\.userComment).last,
                  let seconds = Double(user.lastModified.seconds), seconds.isFinite,
                  !reviewId.isEmpty, (1...5).contains(user.starRating) else { throw Problem.format }
            guard let text = user.text?.trimmed, !text.isEmpty else { return nil }
            let time = seconds + Double(user.lastModified.nanos ?? 0) * 1e-9
            let reply = comments.compactMap(\.developerComment).last
            return Review(id: reviewId, stars: user.starRating, body: text,
                          date: Date(timeIntervalSince1970: time), version: user.appVersionName,
                          reply: reply.map { .published($0.text) } ?? .none)
        }
    }

    func history(_ package: String, from: Date, until: Date) async throws -> [Review] {
        struct History: Decodable {
            struct Row: Decodable {
                let packageName, starRating, reviewSubmitDateAndTime: String
                let reviewLastUpdateDateAndTime, appVersionName, developerReplyText: String?
                let reviewLink, reviewTitle, reviewText: String?
            }
            let reviews: [Row]
        }
        let history: History = try await command.json(.play, ["reviews", "history"] + options(package) + [
            "--bucket", bucket, "--since", Day.month(from), "--until", Day.month(until)
        ])
        return try history.reviews.compactMap { row in
            let title = row.reviewTitle?.trimmed ?? ""
            let body = row.reviewText?.trimmed ?? ""
            guard !body.isEmpty || !title.isEmpty else { return nil }
            guard row.packageName == package, let stars = Int(row.starRating), (1...5).contains(stars),
                  let url = URLComponents(string: row.reviewLink ?? ""),
                  let id = url.queryItems?.first(where: { $0.name == "reviewId" })?.value,
                  !id.isEmpty else { throw Problem.format }
            let update = row.reviewLastUpdateDateAndTime ?? ""
            let date = try Date.timestamp(update.isEmpty ? row.reviewSubmitDateAndTime : update)
            let reply = row.developerReplyText?.trimmed ?? ""
            return Review(id: id, stars: stars, title: title, body: body, date: date,
                          version: row.appVersionName, reply: reply.isEmpty ? .none : .published(reply))
        }
    }
}
