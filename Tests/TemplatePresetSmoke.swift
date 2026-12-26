import Foundation

@main
struct TemplatePresetSmoke {
    static func main() throws {
        try testDynamicTemplates()
        let expectedNames: [TemplatePreset: (String, String)] = [
            .plainText: ("新建文本文件", "New Text File"),
            .dailyNote: ("新建每日笔记", "New Daily Note"),
            .markdown: ("新建 Markdown 文件", "New Markdown File"),
            .json: ("新建 JSON 文件", "New JSON File"),
            .yaml: ("新建 YAML 文件", "New YAML File"),
            .shell: ("新建 Shell 文件", "New Shell File"),
            .python: ("新建 Python 文件", "New Python File"),
            .html: ("新建 HTML 文件", "New HTML File")
        ]
        let filesGroup = ActionGroup(id: "files", title: "我的文件")
        for preset in TemplatePreset.allCases {
            let action = preset.makeAction(groups: [filesGroup])
            let names = expectedNames[preset]!
            precondition(action.displayTitle(language: .simplifiedChinese) == names.0)
            precondition(action.displayTitle(language: .english) == names.1)
            precondition(action.groupID == filesGroup.id)
            precondition(preset.makeAction().groupID == nil)
            precondition(preset.makeAction(groups: [ActionGroup(id: "custom", title: "文件")]).groupID == nil)
            let configuration = AssistantConfiguration(actions: [action], groups: [filesGroup])
            let imported = try ConfigurationTransfer.decode(ConfigurationTransfer.encode(configuration))
            precondition(imported.actions.first?.groupID == filesGroup.id)
            var renamed = action
            renamed.title = "我的模板"
            precondition(renamed.displayTitle(language: .english) == "我的模板")
        }
        let expectedFileNames: [TemplatePreset: (String, String)] = [
            .plainText: ("文本文件", "Text File"),
            .dailyNote: ("每日笔记", "Daily Note"),
            .markdown: ("Markdown 文件", "Markdown File"),
            .json: ("JSON 文件", "JSON File"),
            .yaml: ("YAML 文件", "YAML File"),
            .shell: ("Shell 文件", "Shell File"),
            .python: ("Python 文件", "Python File"),
            .html: ("HTML 文件", "HTML File")
        ]
        for preset in TemplatePreset.allCases {
            let action = preset.makeAction()
            let names = expectedFileNames[preset]!
            precondition(action.templateFileBaseName(language: .simplifiedChinese) == names.0)
            precondition(action.templateFileBaseName(language: .english) == names.1, "英文界面不应生成中文文件名")
        }
        for (title, chinese, english) in [
            ("新建文稿", "文稿", "文稿"),
            ("New Notes", "Notes", "Notes"),
            ("我的模板", "我的模板", "我的模板"),
            ("新建文件", "文件", "File"),
            ("新建", "", ""),
            ("周报新建", "周报", "周报")
        ] {
            let action = ConfiguredAction(kind: .template, title: title, templateExtension: "txt")
            precondition(action.templateFileBaseName(language: .simplifiedChinese) == chinese, "中文文件名错误：\(title)")
            precondition(action.templateFileBaseName(language: .english) == english, "英文文件名错误：\(title)")
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AssistantTemplates-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for preset in TemplatePreset.allCases {
            let action = preset.makeAction()
            precondition(action.kind == .template && action.script == nil)
            precondition(!action.conditions.allowsFiles && action.conditions.allowsContainer)
            precondition(action.normalizedTemplateExtension == preset.fileExtension)
            let restored = try JSONDecoder().decode(ConfiguredAction.self, from: JSONEncoder().encode(action))
            precondition(restored == action)
            let folder = directory.appendingPathComponent(preset.rawValue, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try HostActionExecutor.execute(action: action, urls: [folder], revealCreatedFiles: false)
            try HostActionExecutor.execute(action: action, urls: [folder], revealCreatedFiles: false)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            precondition(files.count == 2)
            for file in files {
                precondition(file.pathExtension == preset.fileExtension)
                let data = try Data(contentsOf: file)
                if preset == .dailyNote {
                    let text = String(decoding: data, as: UTF8.self)
                    precondition(file.lastPathComponent.contains(" - dailyNote"))
                    precondition(text.contains(" · dailyNote") && !text.contains("{{"))
                } else {
                    precondition(data == Data(preset.content.utf8))
                }
                if preset == .json { _ = try JSONSerialization.jsonObject(with: data) }
            }
        }
        print("模板预设测试通过（中英文动作名、分组兼容、配置往返、实际创建、内容和重名保护）")
    }

    private static func testDynamicTemplates() throws {
        var action = TemplatePreset.dailyNote.makeAction()
        action.templateNamePattern = "{{date}} {{time}} {{folder}}"
        action.templateContent = "{{folder}} | {{date}} | {{time}} | {{unknown}}"
        let configuration = AssistantConfiguration(actions: [action], groups: [])
        let backup = try ConfigurationTransfer.decode(ConfigurationTransfer.encode(configuration))
        precondition(backup == configuration)
        let preview = RenderedTemplate(
            action: action, folderName: "设计:{{time}}", date: Date(timeIntervalSince1970: 57_723),
            timeZone: TimeZone(secondsFromGMT: 28_800)!
        )
        precondition(preview.fileName == "1970-01-02 00-02-03 设计-{{time}}.md")
        precondition(preview.content == "设计:{{time}} | 1970-01-02 | 00-02-03 | {{unknown}}")
        action.templateNamePattern = "../{{folder}}/outside"
        let sanitized = RenderedTemplate(action: action, folderName: "../folder")
        precondition(!sanitized.fileName.contains("/") && !sanitized.fileName.hasPrefix("."))
        let legacy = try JSONDecoder().decode(ConfiguredAction.self, from: Data(
            #"{"kind":"template","title":"{{date}}","templateContent":"{{date}} {{time}} {{folder}}"}"#.utf8
        ))
        let literal = RenderedTemplate(action: legacy, folderName: "test")
        precondition(literal.fileName == "{{date}}.txt" && literal.content == legacy.templateContent)
    }
}
