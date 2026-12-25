import Foundation

enum MySchoolAPIError: LocalizedError {
    case invalidURL
    case missingCookies
    case unauthorized
    case studentNotFound
    case serverError(statusCode: Int)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Некорректный адрес запроса"
        case .missingCookies:
            return "Сессия не найдена. Войди через Госуслуги."
        case .unauthorized:
            return "Сессия Госуслуг истекла. Нужен повторный вход."
        case .studentNotFound:
            return "Профиль ученика не найден в «Моей школе»."
        case .serverError(let code):
            return "Ошибка сервера Госуслуг (HTTP \(code))"
        case .decodingError(let details):
            return "Не удалось разобрать ответ сервера: \(details)"
        case .networkError(let details):
            return "Ошибка сети: \(details)"
        }
    }
}

struct DiarySnapshot: Codable, Sendable {
    let fetchedAt: Date
    let student: StudentProfileDTO
    let currentYear: String
    let classes: [StudentClassDTO]
    let lessons: [LessonDTO]
    let homeworks: [HomeworkDTO]
    let marks: [MarkDTO]
    let periodMarks: [PeriodMarksWrapperDTO]
    let subjectStats: [SubjectStatsWrapperDTO]
    let homeworkStatuses: [HomeworkStatusDTO]
}

private final class SafeRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // Не отдаём куки никуда, кроме разрешённых HTTPS-доменов Госуслуг (и сразу стопаем редирект на ESIA)
        guard let nextURL = request.url,
              GosuslugiCookieHelper.isAllowedGosuslugiURL(nextURL),
              !GosuslugiCookieHelper.isEsiaURL(nextURL) else {
            completionHandler(nil)
            return
        }

        var safeRequest = request
        safeRequest.setValue(nil, forHTTPHeaderField: "Cookie")
        let cookies = KeychainManager.shared.loadCookies()
        let header = MySchoolAPIClient.buildCookieHeader(for: nextURL, from: cookies)
        if !header.isEmpty {
            safeRequest.setValue(header, forHTTPHeaderField: "Cookie")
        }
        completionHandler(safeRequest)
    }
}

final class MySchoolAPIClient: Sendable {
    static let shared = MySchoolAPIClient()

    private let baseURLString = "https://www.gosuslugi.ru"
    private let session: URLSession
    private let redirectDelegate: SafeRedirectDelegate
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 60
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let delegate = SafeRedirectDelegate()
        self.redirectDelegate = delegate
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    // MARK: - Core Endpoints

    func fetchCurrentYear() async throws -> String {
        let dto: CurrentYearDTO = try await request(
            path: "/api/myschool/v1/current_year",
            method: "GET"
        )
        return dto.currentYear.value
    }

    func fetchStudents() async throws -> [StudentProfileDTO] {
        try await request(
            path: "/api/myschool/v2/auth/student",
            method: "GET",
            queryItems: [URLQueryItem(name: "role", value: "student")]
        )
    }

    func fetchDatamart<T: Decodable & Sendable>(
        items: [DatamartRequestItem],
        as type: T.Type
    ) async throws -> [DatamartResponseItem<T>] {
        guard !items.isEmpty else { return [] }
        let body = try JSONEncoder().encode(items)
        return try await request(
            path: "/api/myschool/v1/datamart",
            method: "POST",
            body: body
        )
    }

    func fetchClasses(studentId: String, year: String) async throws -> [StudentClassDTO] {
        let req = [DatamartRequestItem(intervalId: year, objType: .studentClasses, studentId: studentId)]
        let blocks = try await fetchDatamart(items: req, as: StudentClassDTO.self)
        return blocks.flatMap { $0.data ?? [] }
    }

    func fetchLessons(studentId: String, intervalIds: [String]) async throws -> [LessonDTO] {
        var all: [LessonDTO] = []
        for chunk in chunked(intervalIds, size: 12) {
            let req = chunk.map {
                DatamartRequestItem(intervalId: $0, objType: .studentLessons, studentId: studentId)
            }
            let blocks = try await fetchDatamart(items: req, as: LessonDTO.self)
            all.append(contentsOf: blocks.flatMap { $0.data ?? [] })
        }
        return deduplicate(all, by: \.stableId)
    }

    func fetchHomeworks(studentId: String, intervalIds: [String]) async throws -> [HomeworkDTO] {
        let req = intervalIds.map {
            DatamartRequestItem(intervalId: $0, objType: .studentHomeworksMaterials, studentId: studentId)
        }
        let blocks = try await fetchDatamart(items: req, as: HomeworkDTO.self)
        return deduplicate(blocks.flatMap { $0.data ?? [] }, by: \.stableId)
    }

    func fetchMarks(studentId: String, intervalIds: [String]) async throws -> [MarkDTO] {
        var all: [MarkDTO] = []
        for chunk in chunked(intervalIds, size: 12) {
            let req = chunk.map {
                DatamartRequestItem(intervalId: $0, objType: .studentMarks, studentId: studentId)
            }
            let blocks = try await fetchDatamart(items: req, as: MarkDTO.self)
            all.append(contentsOf: blocks.flatMap { $0.data ?? [] })
        }
        return deduplicate(all, by: \.stableId)
    }

    func fetchPeriodMarks(studentId: String, year: String) async throws -> [PeriodMarksWrapperDTO] {
        let req = [DatamartRequestItem(intervalId: year, objType: .studentPeriodMarks, studentId: studentId)]
        let blocks = try await fetchDatamart(items: req, as: PeriodMarksWrapperDTO.self)
        return blocks.flatMap { $0.data ?? [] }
    }

    func fetchSubjectStats(studentId: String, intervalIds: [String]) async throws -> [SubjectStatsWrapperDTO] {
        let req = intervalIds.map {
            DatamartRequestItem(intervalId: $0, objType: .studentStatSubject, studentId: studentId)
        }
        let blocks = try await fetchDatamart(items: req, as: SubjectStatsWrapperDTO.self)
        return blocks.flatMap { $0.data ?? [] }
    }

    func fetchHomeworkStatuses(studentId: String, intervalId: String) async throws -> [HomeworkStatusDTO] {
        let safeId = studentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentId
        let dto: CustomServicesResponseDTO = try await request(
            path: "/api/myschool/v2/customservices/\(safeId)",
            method: "GET",
            queryItems: [
                URLQueryItem(name: "intervalId", value: intervalId),
                URLQueryItem(name: "object", value: "homework")
            ]
        )
        return dto.homeworks ?? []
    }

    func pingSession() async -> Bool {
        do {
            let students = try await fetchStudents()
            return !students.isEmpty
        } catch {
            return false
        }
    }

    func fetchFullSnapshot(around date: Date = Date()) async throws -> DiarySnapshot {
        async let yearTask = fetchCurrentYear()
        async let studentsTask = fetchStudents()

        let year = try await yearTask
        let students = try await studentsTask

        guard let student = students.first(where: { $0.disabled?.value != true }) ?? students.first else {
            throw MySchoolAPIError.studentNotFound
        }

        let studentId = student.studentId
        try? KeychainManager.shared.saveString(studentId, for: .studentId)

        let weeksFromSept = weeksSinceSchoolYearStart(from: date)
        let lessonIntervals = MySchoolDateHelper.weekIntervalIds(around: date, weeksBack: 4, weeksForward: 2)
        let markIntervals = MySchoolDateHelper.weekIntervalIds(around: date, weeksBack: weeksFromSept, weeksForward: 1)
        let homeworkIntervals = MySchoolDateHelper.weekIntervalIds(around: date, weeksBack: 2, weeksForward: 2)
        let statIntervals = MySchoolDateHelper.weekIntervalIds(around: date, weeksBack: 1, weeksForward: 0)

        async let classesTask = fetchClasses(studentId: studentId, year: year)
        async let lessonsTask = fetchLessons(studentId: studentId, intervalIds: lessonIntervals)
        async let homeworksTask = fetchHomeworks(studentId: studentId, intervalIds: homeworkIntervals)
        async let marksTask = fetchMarks(studentId: studentId, intervalIds: markIntervals)
        async let periodMarksTask = fetchPeriodMarks(studentId: studentId, year: year)
        async let statsTask = fetchSubjectStats(studentId: studentId, intervalIds: statIntervals)

        let classes = try await classesTask
        let lessons = try await lessonsTask
        let homeworks = try await homeworksTask
        let marks = try await marksTask
        let periodMarks = (try? await periodMarksTask) ?? []
        let stats = (try? await statsTask) ?? []

        var statuses: [HomeworkStatusDTO] = []
        for intervalId in homeworkIntervals {
            if let chunk = try? await fetchHomeworkStatuses(studentId: studentId, intervalId: intervalId) {
                statuses.append(contentsOf: chunk)
            }
        }

        return DiarySnapshot(
            fetchedAt: Date(),
            student: student,
            currentYear: year,
            classes: classes,
            lessons: lessons,
            homeworks: homeworks,
            marks: marks,
            periodMarks: periodMarks,
            subjectStats: stats,
            homeworkStatuses: statuses
        )
    }

    // MARK: - Low-Level Request Pipeline

    private func request<T: Decodable>(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> T {
        let cookies = KeychainManager.shared.loadCookies()
        guard !cookies.isEmpty else {
            throw MySchoolAPIError.missingCookies
        }

        guard var components = URLComponents(string: baseURLString + path) else {
            throw MySchoolAPIError.invalidURL
        }

        var items = queryItems
        let timestampMs = String(Int64(Date().timeIntervalSince1970 * 1000))
        items.append(URLQueryItem(name: "_", value: timestampMs))
        components.queryItems = items

        guard let url = components.url else {
            throw MySchoolAPIError.invalidURL
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method
        urlRequest.httpBody = body
        urlRequest.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        urlRequest.setValue("ru-RU,ru;q=0.9", forHTTPHeaderField: "Accept-Language")
        urlRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        urlRequest.setValue("https://www.gosuslugi.ru/school", forHTTPHeaderField: "Referer")
        urlRequest.setValue("https://www.gosuslugi.ru", forHTTPHeaderField: "Origin")
        urlRequest.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")

        if body != nil {
            urlRequest.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        }

        let cookieHeader = Self.buildCookieHeader(for: url, from: cookies)
        if !cookieHeader.isEmpty {
            urlRequest.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw MySchoolAPIError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw MySchoolAPIError.networkError("Пустой HTTP-ответ")
        }

        mergeResponseCookies(from: httpResponse, url: httpResponse.url ?? url)

        if (300...399).contains(httpResponse.statusCode) ||
           httpResponse.statusCode == 401 ||
           httpResponse.statusCode == 403 {
            throw MySchoolAPIError.unauthorized
        }

        if GosuslugiCookieHelper.isEsiaURL(httpResponse.url) {
            throw MySchoolAPIError.unauthorized
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw MySchoolAPIError.serverError(statusCode: httpResponse.statusCode)
        }

        if let mime = httpResponse.mimeType?.lowercased(), mime.contains("html") {
            throw MySchoolAPIError.unauthorized
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw MySchoolAPIError.decodingError(error.localizedDescription)
        }
    }

    static func buildCookieHeader(for url: URL, from cookies: [HTTPCookie]) -> String {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), !host.isEmpty else {
            return ""
        }

        let reqPath = url.path.isEmpty ? "/" : url.path
        let now = Date()

        let matching = cookies.filter { cookie in
            if let exp = cookie.expiresDate, exp < now {
                return false
            }

            let domain = cookie.domain.lowercased()
            let domainMatches: Bool
            if domain.hasPrefix(".") {
                let stripped = String(domain.dropFirst())
                domainMatches = host == stripped || host.hasSuffix(domain)
            } else {
                domainMatches = host == domain || host.hasSuffix(".\(domain)")
            }
            guard domainMatches else { return false }

            let cookiePath = cookie.path.isEmpty ? "/" : cookie.path
            if cookiePath == "/" { return true }
            let normalizedPrefix = cookiePath.hasSuffix("/") ? cookiePath : cookiePath + "/"
            return reqPath == cookiePath || reqPath.hasPrefix(normalizedPrefix)
        }

        return matching
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }

    private func mergeResponseCookies(from response: HTTPURLResponse, url: URL) {
        var headers: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                headers[ks] = vs
            }
        }

        let incoming = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        guard !incoming.isEmpty else { return }
        KeychainManager.shared.mergeCookies(incoming)
    }

    private func weeksSinceSchoolYearStart(from date: Date) -> Int {
        let cal = MySchoolDateHelper.calendar
        let comps = cal.dateComponents([.year, .month], from: date)
        let year = comps.year ?? 2026
        let month = comps.month ?? 9
        let startYear = month >= 9 ? year : (year - 1)

        var startComps = DateComponents()
        startComps.year = startYear
        startComps.month = 9
        startComps.day = 1

        guard let sept1 = cal.date(from: startComps),
              let days = cal.dateComponents([.day], from: sept1, to: date).day else {
            return 18
        }
        return min(42, max(10, (days / 7) + 2))
    }

    private func chunked<T>(_ array: [T], size: Int) -> [[T]] {
        guard size > 0, !array.isEmpty else { return [] }
        return stride(from: 0, to: array.count, by: size).map {
            Array(array[$0..<min($0 + size, array.count)])
        }
    }

    private func deduplicate<Element, Key: Hashable>(
        _ items: [Element],
        by keyPath: KeyPath<Element, Key>
    ) -> [Element] {
        var seen = Set<Key>()
        return items.filter { seen.insert($0[keyPath: keyPath]).inserted }
    }
}