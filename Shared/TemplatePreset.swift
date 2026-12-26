import Foundation

enum TemplatePreset: String, CaseIterable, Identifiable {
    case plainText, markdown, dailyNote, json, yaml, shell, python, html

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plainText: L10n.tr("纯文本")
        case .markdown: "Markdown"
        case .dailyNote: L10n.tr("每日笔记")
        case .json: "JSON"
        case .yaml: "YAML"
        case .shell: "Shell"
        case .python: "Python"
        case .html: "HTML"
        }
    }

    var fileExtension: String {
        switch self {
        case .plainText: "txt"
        case .markdown, .dailyNote: "md"
        case .json: "json"
        case .yaml: "yaml"
        case .shell: "sh"
        case .python: "py"
        case .html: "html"
        }
    }

    var content: String {
        switch self {
        case .plainText: ""
        case .markdown: "# Title\n\n"
        case .dailyNote: "# {{date}} · {{folder}}\n\n## {{time}}\n\n- \n"
        case .json: "{\n  \"name\": \"\"\n}\n"
        case .yaml: "name: \"\"\n"
        case .shell: "#!/bin/zsh\nset -euo pipefail\n\n"
        case .python: "#!/usr/bin/env python3\n\n\ndef main():\n    pass\n\n\nif __name__ == \"__main__\":\n    main()\n"
        case .html: "<!doctype html>\n<html lang=\"en\">\n<head>\n  <meta charset=\"utf-8\">\n  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n  <title>Document</title>\n</head>\n<body>\n\n</body>\n</html>\n"
        }
    }

    func makeAction(groups: [ActionGroup] = []) -> ConfiguredAction {
        let name = switch self {
        case .plainText: "新建文本文件"
        case .dailyNote: "新建每日笔记"
        default: "新建 \(title) 文件"
        }
        return ConfiguredAction(
            kind: .template,
            title: name,
            groupID: groups.first(where: { $0.id == "files" })?.id,
            conditions: ActionConditions(allowsFiles: false, allowsFolders: true, allowsContainer: true),
            templateExtension: fileExtension,
            templateContent: content,
            templateNamePattern: self == .dailyNote ? RenderedTemplate.defaultPattern : nil
        )
    }
}

/// The editor and the executor render both fields from one instant.
struct RenderedTemplate {
    static let defaultPattern = "{{date}} - {{folder}}"
    let fileName: String
    let content: String

    init(
        action: ConfiguredAction, folderName: String, date: Date = Date(),
        timeZone: TimeZone = .current, language: AppLanguage = .current
    ) {
        let stem: String
        let body = action.templateContent ?? ""
        if let pattern = action.templateNamePattern {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            let day = formatter.string(from: date)
            formatter.dateFormat = "HH-mm-ss"
            let time = formatter.string(from: date)
            func expand(_ text: String) -> String {
                // Folder names are user data and may contain literal placeholders.
                text.replacingOccurrences(of: "{{date}}", with: day)
                    .replacingOccurrences(of: "{{time}}", with: time)
                    .replacingOccurrences(of: "{{folder}}", with: folderName)
            }
            stem = expand(pattern)
            content = expand(body)
        } else {
            stem = action.templateFileBaseName(language: language)
            content = body
        }
        let base = Self.sanitizedFileComponent(stem, fallback: L10n.text("未命名文稿", language: language))
        let ext = Self.sanitizedFileComponent(action.normalizedTemplateExtension, fallback: "txt")
        fileName = "\(base).\(ext)"
    }

    private static func sanitizedFileComponent(_ value: String, fallback: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        let parts = value.unicodeScalars.split(whereSeparator: { forbidden.contains($0) })
        let sanitized = parts.map(String.init).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return sanitized.isEmpty ? fallback : sanitized
    }
}
