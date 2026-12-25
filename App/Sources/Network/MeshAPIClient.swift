import Foundation

final class MeshAPIClient: Sendable {
    static let shared = MeshAPIClient()

    private let baseURL = "https://school.mos.ru/api/family/web/v1"
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: cfg)
    }

    func fetchFullSnapshot(around date: Date = Date()) async throws -> DiarySnapshot {
        guard let token = KeychainManager.shared.loadString(for: .meshToken), !token.isEmpty else {
            throw MySchoolAPIError.missingCookies
        }

        // 1. Профиль
        let profileData = try await getRaw(path: "/profile", token: token)
        let profileObj = (try? JSONSerialization.jsonObject(with: profileData) as? [String: Any]) ?? [:]
        let children = (profileObj["children"] as? [[String: Any]]) ?? []
        let profileDict = (profileObj["profile"] as? [String: Any]) ?? [:]
        let child = children.first ?? profileDict

        let studentId = Self.str(child["id"]) ?? Self.str(profileDict["id"]) ?? "0"
        let profileId = Self.str(profileDict["id"]) ?? studentId
        try? KeychainManager.shared.saveString(profileId, for: .meshProfileId)

        let student = StudentProfileDTO(
            trusted: FlexibleBool(true),
            disabled: FlexibleBool(false),
            studentLastName: Self.str(child["last_name"]),
            studentFirstName: Self.str(child["first_name"]),
            studentMiddleName: Self.str(child["middle_name"]),
            studentGender: nil,
            studentId: studentId,
            permissionMark: FlexibleBool(true),
            studentOid: nil,
            studentBirthDate: Self.str(child["birth_date"]),
            studentRegion: FlexibleString("77"),
            studentRegionActive: FlexibleBool(true),
            mdmId: nil
        )

        let className = Self.str(child["class_name"]) ?? ""
        let schoolName = (child["school"] as? [String: Any]).flatMap { Self.str($0["short_name"]) } ?? "МЭШ"
        let numPart = className.prefix(while: { $0.isNumber })
        let letterPart = String(className.dropFirst(numPart.count))

        let studentClass = StudentClassDTO(
            id: Self.str(child["class_unit_id"]),
            studentId: studentId,
            shortName: schoolName,
            schoolId: (child["school"] as? [String: Any]).flatMap { Self.str($0["id"]).map(FlexibleString.init) },
            classId: Self.str(child["class_unit_id"]),
            classNum: FlexibleString(String(numPart)),
            classLetter: letterPart,
            diaryId: nil,
            academYear: FlexibleString(Self.currentAcademicYear(for: date)),
            attendance: nil,
            periods: nil
        )

        // 2. Диапазоны дат
        let cal = MySchoolDateHelper.calendar
        let fromSchedule = cal.date(byAdding: .day, value: -14, to: date) ?? date
        let toSchedule = cal.date(byAdding: .day, value: 14, to: date) ?? date
        let fromMarks = cal.date(byAdding: .day, value: -90, to: date) ?? date

        async let lessonsTask = fetchLessons(studentId: studentId, from: fromSchedule, to: toSchedule, token: token, profileId: profileId)
        async let homeworksTask = fetchHomeworks(studentId: studentId, from: fromSchedule, to: toSchedule, token: token, profileId: profileId)
        async let marksTask = fetchMarks(studentId: studentId, from: fromMarks, to: toSchedule, token: token, profileId: profileId)

        let lessons = (try? await lessonsTask) ?? []
        let (homeworks, statuses) = (try? await homeworksTask) ?? ([], [])
        let marks = (try? await marksTask) ?? []

        return DiarySnapshot(
            fetchedAt: Date(),
            student: student,
            currentYear: Self.currentAcademicYear(for: date),
            classes: [studentClass],
            lessons: lessons,
            homeworks: homeworks,
            marks: marks,
            periodMarks: [],
            subjectStats: [],
            homeworkStatuses: statuses
        )
    }

    // MARK: - Schedule / Homeworks / Marks

    private func fetchLessons(studentId: String, from: Date, to: Date, token: String, profileId: String) async throws -> [LessonDTO] {
        let data = try await getRaw(
            path: "/schedule",
            query: [
                URLQueryItem(name: "student_id", value: studentId),
                URLQueryItem(name: "date", value: Self.ymd(Date()))
            ],
            token: token,
            profileId: profileId
        )
        // Загружаем по дням в диапазоне +-7 дней вокруг выбранной даты для стабильности
        let cal = MySchoolDateHelper.calendar
        var all: [LessonDTO] = []
        let start = cal.date(byAdding: .day, value: -7, to: Date()) ?? from
        for offset in 0...14 {
            guard let day = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            let dayData = (offset == 7) ? data : (try? await getRaw(
                path: "/schedule",
                query: [
                    URLQueryItem(name: "student_id", value: studentId),
                    URLQueryItem(name: "date", value: Self.ymd(day))
                ],
                token: token,
                profileId: profileId
            ))
            guard let dayData,
                  let root = try? JSONSerialization.jsonObject(with: dayData) as? [String: Any],
                  let activities = root["activities"] as? [[String: Any]] else { continue }

            for act in activities {
                guard (act["type"] as? String) == "LESSON",
                      let lesson = act["lesson"] as? [String: Any] else { continue }

                let subjectName = Self.str(lesson["subject_name"]) ?? "Урок"
                let teacher = Self.str(lesson["teacher"]) ?? ""
                let tParts = teacher.split(separator: " ").map(String.init)
                let startIso = Self.str(act["begin_utc"]) ?? Self.str(act["begin_time"]).map { "\(Self.ymd(day))T\($0):00" }
                let endIso = Self.str(act["end_utc"]) ?? Self.str(act["end_time"]).map { "\(Self.ymd(day))T\($0):00" }

                let dto = LessonDTO(
                    id: Self.str(lesson["schedule_item_id"]),
                    lessonId: Self.str(lesson["schedule_item_id"]),
                    subjectId: Self.str(lesson["subject_id"]).map(FlexibleString.init),
                    subjectName: subjectName,
                    room: Self.str(act["room_number"]) ?? Self.str(lesson["room_number"]),
                    theme: Self.str(lesson["lesson_theme"]),
                    link: nil,
                    teacherId: nil,
                    firstname: tParts.count > 1 ? tParts[1] : nil,
                    lastname: tParts.first,
                    patronymic: tParts.count > 2 ? tParts[2] : nil,
                    minutes: nil,
                    active: FlexibleBool((lesson["replaced"] as? Bool) != true),
                    startDatetime: startIso,
                    endDatetime: endIso,
                    lessonDescription: nil,
                    isDistant: FlexibleBool((lesson["is_virtual"] as? Bool) == true),
                    periodId: nil,
                    lessonType: nil,
                    skippingId: (lesson["is_missed_lesson"] as? Bool) == true ? FlexibleString("1") : nil,
                    skipDate: nil,
                    typeCode: nil,
                    typeValue: nil,
                    typeDescription: nil,
                    skippingDescription: nil
                )
                all.append(dto)
            }
        }
        return all
    }

    private func fetchHomeworks(studentId: String, from: Date, to: Date, token: String, profileId: String) async throws -> ([HomeworkDTO], [HomeworkStatusDTO]) {
        let data = try await getRaw(
            path: "/homeworks",
            query: [
                URLQueryItem(name: "student_id", value: studentId),
                URLQueryItem(name: "from", value: Self.ymd(from)),
                URLQueryItem(name: "to", value: Self.ymd(to))
            ],
            token: token,
            profileId: profileId
        )
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["payload"] as? [[String: Any]] else {
            return ([], [])
        }

        var hws: [HomeworkDTO] = []
        var statuses: [HomeworkStatusDTO] = []

        for item in payload {
            let id = Self.str(item["homework_entry_student_id"]) ?? Self.str(item["homework_entry_id"]) ?? UUID().uuidString
            let done = (item["is_done"] as? Bool) == true
            let dateStr = Self.str(item["date"])

            hws.append(HomeworkDTO(
                id: id,
                homeworksId: id,
                description: Self.str(item["homework"]) ?? Self.str(item["description"]),
                materials: nil,
                createDatetime: nil,
                sendDatetime: nil,
                issueDate: Self.str(item["date_assigned_on"]),
                planReadyDate: dateStr,
                issueLessonId: nil,
                readyLessonId: Self.str(item["lesson_id"]),
                teacherId: nil,
                subjectName: Self.str(item["subject_name"]),
                subjectId: Self.str(item["subject_id"]).map(FlexibleString.init)
            ))

            statuses.append(HomeworkStatusDTO(
                intervalId: nil,
                homeworkId: id,
                completed: FlexibleBool(done),
                completeDatetime: nil
            ))
        }
        return (hws, statuses)
    }

    private func fetchMarks(studentId: String, from: Date, to: Date, token: String, profileId: String) async throws -> [MarkDTO] {
        let data = try await getRaw(
            path: "/marks",
            query: [
                URLQueryItem(name: "student_id", value: studentId),
                URLQueryItem(name: "from", value: Self.ymd(from)),
                URLQueryItem(name: "to", value: Self.ymd(to))
            ],
            token: token,
            profileId: profileId
        )
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["payload"] as? [[String: Any]] else {
            return []
        }

        return payload.map { item in
            let id = Self.str(item["id"]) ?? UUID().uuidString
            return MarkDTO(
                id: id,
                marksId: FlexibleString(id),
                periodId: nil,
                subjectName: Self.str(item["subject_name"]),
                subjectId: Self.str(item["subject_id"]).map(FlexibleString.init),
                teacherId: nil,
                lessonId: Self.str(item["lesson_id"]),
                markValue1: Self.str(item["value"]).map(FlexibleString.init),
                markValue2: nil,
                markDate: Self.str(item["date"]),
                weight: Self.str(item["weight"]).map(FlexibleString.init),
                comment: Self.str(item["comment"]),
                workTypeCode: nil,
                workTypeValue: nil,
                workTypeDescription: Self.str(item["control_form_name"]),
                workName: Self.str(item["topic_name"]),
                workKind: nil,
                scaleCode: nil,
                scaleValue: nil,
                scaleDescription: nil,
                createDatetime: nil,
                sendDatetime: nil,
                startDatetime: nil,
                correctionMaybe: nil,
                correctionDate: nil
            )
        }
    }

    // MARK: - HTTP

    private func getRaw(path: String, query: [URLQueryItem] = [], token: String, profileId: String? = nil) async throws -> Data {
        guard var comps = URLComponents(string: baseURL + path) else { throw MySchoolAPIError.invalidURL }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw MySchoolAPIError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(token, forHTTPHeaderField: "Auth-Token")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("web", forHTTPHeaderField: "X-Mes-Subsystem")
        if let profileId, !profileId.isEmpty {
            req.setValue(profileId, forHTTPHeaderField: "Profile-Id")
        }

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw MySchoolAPIError.networkError("Пустой ответ МЭШ")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw MySchoolAPIError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            throw MySchoolAPIError.serverError(statusCode: http.statusCode)
        }
        return data
    }

    private static func str(_ val: Any?) -> String? {
        if let s = val as? String { return s }
        if let n = val as? NSNumber { return n.stringValue }
        return nil
    }

    private static func ymd(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    private static func currentAcademicYear(for date: Date) -> String {
        let c = MySchoolDateHelper.calendar.dateComponents([.year, .month], from: date)
        let y = c.year ?? 2026
        return (c.month ?? 9) >= 9 ? "\(y)" : "\(y - 1)"
    }
}