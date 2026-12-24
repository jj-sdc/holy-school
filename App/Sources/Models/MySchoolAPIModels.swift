import Foundation

// MARK: - Resilient JSON Wrappers

/// Безопасно декодирует String, Int, Double или Bool в строку (защита от плавающих типов API Госуслуг)
struct FlexibleString: Codable, Hashable, Sendable {
    let value: String

    init(_ value: String) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            self.value = str
        } else if let intVal = try? container.decode(Int.self) {
            self.value = String(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            self.value = String(doubleVal)
        } else if let boolVal = try? container.decode(Bool.self) {
            self.value = boolVal ? "true" : "false"
        } else {
            self.value = ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }

    var intValue: Int? {
        Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var doubleValue: Double? {
        let normalized = value
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(normalized)
    }
}

/// Безопасно декодирует Bool / 0 / 1 / "true" / "false"
struct FlexibleBool: Codable, Hashable, Sendable {
    let value: Bool

    init(_ value: Bool) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let boolVal = try? container.decode(Bool.self) {
            self.value = boolVal
        } else if let intVal = try? container.decode(Int.self) {
            self.value = intVal != 0
        } else if let str = try? container.decode(String.self) {
            let lowered = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            self.value = (lowered == "true" || lowered == "1" || lowered == "yes")
        } else {
            self.value = false
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

// MARK: - Auth & Year

struct StudentProfileDTO: Codable, Hashable, Sendable {
    let trusted: FlexibleBool?
    let disabled: FlexibleBool?
    let studentLastName: String?
    let studentFirstName: String?
    let studentMiddleName: String?
    let studentGender: String?
    let studentId: String
    let permissionMark: FlexibleBool?
    let studentOid: FlexibleString?
    let studentBirthDate: String?
    let studentRegion: FlexibleString?
    let studentRegionActive: FlexibleBool?
    let mdmId: String?

    enum CodingKeys: String, CodingKey {
        case trusted
        case disabled
        case studentLastName = "student_last_name"
        case studentFirstName = "student_first_name"
        case studentMiddleName = "student_middle_name"
        case studentGender = "student_gender"
        case studentId = "student_id"
        case permissionMark = "permission_mark"
        case studentOid = "student_oid"
        case studentBirthDate = "student_birth_date"
        case studentRegion = "student_region"
        case studentRegionActive = "student_region_active"
        case mdmId = "mdm_id"
    }

    var fullName: String {
        [studentLastName, studentFirstName, studentMiddleName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

struct CurrentYearDTO: Codable, Hashable, Sendable {
    let currentYear: FlexibleString

    enum CodingKeys: String, CodingKey {
        case currentYear = "current_year"
    }
}

// MARK: - Datamart Request & Response Envelope

enum DatamartObjectType: String, Codable, CaseIterable, Sendable {
    case studentClasses = "student_classes"
    case studentLessons = "student_lessons"
    case studentHomeworksMaterials = "student_homeworks_materials"
    case studentMarks = "student_marks"
    case studentPeriodMarks = "student_pmarks"
    case studentYearMarks = "student_ymarks"
    case studentStatSubject = "student_statsubject"
    case studentEvents = "student_events"
}

struct DatamartRequestItem: Encodable, Sendable {
    let intervalId: String
    let objType: String
    let studentId: String

    init(intervalId: String, objType: DatamartObjectType, studentId: String) {
        self.intervalId = intervalId
        self.objType = objType.rawValue
        self.studentId = studentId
    }

    enum CodingKeys: String, CodingKey {
        case intervalId = "interval_id"
        case objType = "obj_type"
        case studentId = "student_id"
    }
}

struct DatamartResponseItem<T: Decodable & Sendable>: Decodable, Sendable {
    let hash: String?
    let studentId: String?
    let intervalId: FlexibleString?
    let objType: String
    let dataStatus: String?
    let data: [T]?

    enum CodingKeys: String, CodingKey {
        case hash
        case studentId = "student_id"
        case intervalId = "interval_id"
        case objType = "obj_type"
        case dataStatus = "data_status"
        case data
    }
}

// MARK: - student_classes

struct StudentClassDTO: Codable, Hashable, Sendable {
    let id: String?
    let studentId: String?
    let shortName: String?
    let schoolId: FlexibleString?
    let classId: String?
    let classNum: FlexibleString?
    let classLetter: String?
    let diaryId: FlexibleString?
    let academYear: FlexibleString?
    let attendance: String?
    let periods: [StudyPeriodDTO]?

    enum CodingKeys: String, CodingKey {
        case id
        case studentId = "student_id"
        case shortName = "short_name"
        case schoolId = "school_id"
        case classId = "class_id"
        case classNum = "class_num"
        case classLetter = "class_letter"
        case diaryId = "diary_id"
        case academYear = "academ_year"
        case attendance
        case periods
    }

    var displayClassName: String {
        let num = classNum?.value ?? ""
        let letter = classLetter ?? ""
        return "\(num)\(letter)"
    }
}

struct StudyPeriodDTO: Codable, Hashable, Sendable {
    let periodId: String?
    let periodNum: FlexibleString?
    let periodStartDate: String?
    let periodEndDate: String?
    let periodTypeCode: String?
    let periodTypeValue: FlexibleString?
    let periodTypeDescription: String?
    let periodIsStudy: FlexibleBool?
    let classStartDate: String?
    let classEndDate: String?

    enum CodingKeys: String, CodingKey {
        case periodId = "period_id"
        case periodNum = "period_num"
        case periodStartDate = "period_start_date"
        case periodEndDate = "period_end_date"
        case periodTypeCode = "period_type_code"
        case periodTypeValue = "period_type_value"
        case periodTypeDescription = "period_type_descrioption" // опечатка на стороне API
        case periodIsStudy = "period_is_study"
        case classStartDate = "class_start_date"
        case classEndDate = "class_end_date"
    }
}

// MARK: - student_lessons

struct LessonDTO: Codable, Hashable, Sendable {
    let id: String?
    let lessonId: String?
    let subjectId: FlexibleString?
    let subjectName: String?
    let room: String?
    let theme: String?
    let link: String?
    let teacherId: FlexibleString?
    let firstname: String?
    let lastname: String?
    let patronymic: String?
    let minutes: FlexibleString?
    let active: FlexibleBool?
    let startDatetime: String?
    let endDatetime: String?
    let lessonDescription: String?
    let isDistant: FlexibleBool?
    let periodId: String?
    let lessonType: FlexibleString?
    let skippingId: FlexibleString?
    let skipDate: String?
    let typeCode: String?
    let typeValue: FlexibleString?
    let typeDescription: String?
    let skippingDescription: String?

    enum CodingKeys: String, CodingKey {
        case id
        case lessonId = "lesson_id"
        case subjectId = "subject_id"
        case subjectName = "subject_name"
        case room
        case theme
        case link
        case teacherId = "teacher_id"
        case firstname
        case lastname
        case patronymic
        case minutes
        case active
        case startDatetime = "start_datetime"
        case endDatetime = "end_datetime"
        case lessonDescription = "lesson_description"
        case isDistant = "is_distant"
        case periodId = "period_id"
        case lessonType = "lesson_type"
        case skippingId = "skipping_id"
        case skipDate = "skip_date"
        case typeCode = "type_code"
        case typeValue = "type_value"
        case typeDescription = "type_description"
        case skippingDescription = "skipping_description"
    }

    var stableId: String {
        lessonId ?? id ?? "\(subjectName ?? "lesson")_\(startDatetime ?? "")"
    }

    var isCancelled: Bool {
        active?.value == false
    }

    var isSkipped: Bool {
        if let skippingId, !skippingId.value.isEmpty { return true }
        if let skipDate, !skipDate.isEmpty { return true }
        return false
    }

    /// Формат «Имя Отчество Ф.»
    var formattedTeacherName: String? {
        var parts: [String] = []
        if let first = firstname?.trimmingCharacters(in: .whitespacesAndNewlines), !first.isEmpty {
            parts.append(first)
        }
        if let middle = patronymic?.trimmingCharacters(in: .whitespacesAndNewlines), !middle.isEmpty {
            parts.append(middle)
        }
        if let last = lastname?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty {
            if parts.isEmpty {
                parts.append(last)
            } else if let initial = last.first {
                parts.append("\(initial).")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

// MARK: - student_homeworks_materials

struct HomeworkMaterialDTO: Codable, Hashable, Sendable {
    let id: FlexibleString?
    let name: String?
    let size: FlexibleString?
    let link: String?
}

struct HomeworkDTO: Codable, Hashable, Sendable {
    let id: String?
    let homeworksId: String?
    let description: String?
    let materials: [HomeworkMaterialDTO]?
    let createDatetime: String?
    let sendDatetime: String?
    let issueDate: String?
    let planReadyDate: String?
    let issueLessonId: String?
    let readyLessonId: String?
    let teacherId: FlexibleString?
    let subjectName: String?
    let subjectId: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case id
        case homeworksId = "homeworks_id"
        case description
        case materials
        case createDatetime = "create_datetime"
        case sendDatetime = "send_datetime"
        case issueDate = "issue_date"
        case planReadyDate = "plan_ready_date"
        case issueLessonId = "issue_lesson_id"
        case readyLessonId = "ready_lesson_id"
        case teacherId = "teacher_id"
        case subjectName = "subject_name"
        case subjectId = "subject_id"
    }

    var stableId: String {
        homeworksId ?? id ?? "\(subjectName ?? "hw")_\(planReadyDate ?? "")"
    }
}

// MARK: - student_marks

struct MarkDTO: Codable, Hashable, Sendable {
    let id: String?
    let marksId: FlexibleString?
    let periodId: String?
    let subjectName: String?
    let subjectId: FlexibleString?
    let teacherId: FlexibleString?
    let lessonId: String?
    let markValue1: FlexibleString?
    let markValue2: FlexibleString?
    let markDate: String?
    let weight: FlexibleString?
    let comment: String?
    let workTypeCode: String?
    let workTypeValue: FlexibleString?
    let workTypeDescription: String?
    let workName: String?
    let workKind: String?
    let scaleCode: String?
    let scaleValue: FlexibleString?
    let scaleDescription: String?
    let createDatetime: String?
    let sendDatetime: String?
    let startDatetime: String?
    let correctionMaybe: FlexibleBool?
    let correctionDate: String?

    enum CodingKeys: String, CodingKey {
        case id
        case marksId = "marks_id"
        case periodId = "period_id"
        case subjectName = "subject_name"
        case subjectId = "subject_id"
        case teacherId = "teacher_id"
        case lessonId = "lesson_id"
        case markValue1 = "mark_value1"
        case markValue2 = "mark_value2"
        case markDate = "mark_date"
        case weight
        case comment
        case workTypeCode = "work_type_code"
        case workTypeValue = "work_type_value"
        case workTypeDescription = "work_type_description"
        case workName = "work_name"
        case workKind = "work_kind"
        case scaleCode = "scale_code"
        case scaleValue = "scale_value"
        case scaleDescription = "scale_description"
        case createDatetime = "create_datetime"
        case sendDatetime = "send_datetime"
        case startDatetime = "start_datetime"
        case correctionMaybe = "correction_maybe"
        case correctionDate = "correction_date"
    }

    var stableId: String {
        marksId?.value ?? id ?? "\(subjectName ?? "mark")_\(markDate ?? "")_\(markValue1?.value ?? "")"
    }

    var numericWeight: Double {
        if let w = weight?.doubleValue, w > 0 {
            return w
        }
        return 1.0
    }

    var numericValue: Int? {
        markValue1?.intValue
    }
}

// MARK: - student_pmarks & student_statsubject

struct PeriodMarksWrapperDTO: Codable, Hashable, Sendable {
    let id: String?
    let classId: String?
    let periods: [PeriodMarkDTO]?

    enum CodingKeys: String, CodingKey {
        case id
        case classId = "class_id"
        case periods
    }
}

struct PeriodMarkDTO: Codable, Hashable, Sendable {
    let id: String?
    let periodId: String?
    let periodNum: FlexibleString?
    let periodStartDate: String?
    let periodEndDate: String?
    let periodTypeCode: String?
    let periodTypeValue: FlexibleString?
    let periodTypeDescription: String?
    let subjectId: FlexibleString?
    let subjectName: String?
    let fact: FlexibleString?
    let fivepointFact: FlexibleString?
    let recentPlan: FlexibleString?
    let fivepointRecentPlan: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case id
        case periodId = "period_id"
        case periodNum = "period_num"
        case periodStartDate = "period_start_date"
        case periodEndDate = "period_end_date"
        case periodTypeCode = "period_type_code"
        case periodTypeValue = "period_type_value"
        case periodTypeDescription = "period_type_descrioption"
        case subjectId = "subject_id"
        case subjectName = "subject_name"
        case fact
        case fivepointFact = "fivepoint_fact"
        case recentPlan = "recent_plan"
        case fivepointRecentPlan = "fivepoint_recent_plan"
    }
}

struct SubjectStatsWrapperDTO: Codable, Hashable, Sendable {
    let id: String?
    let classId: String?
    let periodId: String?
    let total: FlexibleString?
    let fivepointTotal: FlexibleString?
    let student: [SubjectStatDTO]?

    enum CodingKeys: String, CodingKey {
        case id
        case classId = "class_id"
        case periodId = "period_id"
        case total
        case fivepointTotal = "fivepoint_total"
        case student
    }
}

struct SubjectStatDTO: Codable, Hashable, Sendable {
    let studentId: String?
    let subjectId: FlexibleString?
    let subjectName: String?
    let total: FlexibleString?
    let fivepointTotal: FlexibleString?
    let test: FlexibleString?
    let fivepointTest: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case studentId = "student_id"
        case subjectId = "subject_id"
        case subjectName = "subject_name"
        case total
        case fivepointTotal = "fivepoint_total"
        case test
        case fivepointTest = "fivepoint_test"
    }
}

// MARK: - customservices (галочки ДЗ)

struct CustomServicesResponseDTO: Codable, Hashable, Sendable {
    let studentId: String?
    let homeworks: [HomeworkStatusDTO]?

    enum CodingKeys: String, CodingKey {
        case studentId = "student_id"
        case homeworks
    }
}

struct HomeworkStatusDTO: Codable, Hashable, Sendable {
    let intervalId: FlexibleString?
    let homeworkId: String?
    let completed: FlexibleBool?
    let completeDatetime: String?

    enum CodingKeys: String, CodingKey {
        case intervalId = "interval_id"
        case homeworkId = "homework_id"
        case completed
        case completeDatetime = "complete_datetime"
    }
}