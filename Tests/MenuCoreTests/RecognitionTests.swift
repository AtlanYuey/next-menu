import Foundation
import Testing
@testable import MenuCore

let context = RecognitionContext(today: day("2026-12-11"), suggestedWeek: day("2026-12-14"), timeZone: "Europe/Madrid", imageCount: 1)

let modelAnswer = """
{"found_menu": true, "week_start": "2026-12-14", "days": [
  {"weekday": "monday", "date": "2026-12-14", "meals": [
    {"meal": "lunch", "served": true, "note": null, "courses": [
      {"course": "starter", "label": "Primero", "dishes": [{"es": "Lentejas estofadas", "zh": "炖小扁豆"}]},
      {"course": "main", "label": "Segundo", "dishes": [{"es": "Bacalao a la vizcaína", "zh": "比斯开式鳕鱼"}, {"es": "Lasaña de carne", "zh": "肉酱千层面"}]},
      {"course": "dessert", "label": "Postre", "dishes": [{"es": "Yogur o fruta", "zh": "酸奶/水果"}]}
    ]},
    {"meal": "dinner", "served": false, "note": "Cerrado", "courses": []}
  ]},
  {"weekday": "martes", "date": null, "meals": [
    {"meal": "comida", "served": true, "note": "", "courses": [
      {"course": "segundo", "label": "", "dishes": ["Arroz a la cubana"]}
    ]}
  ]}
], "warnings": []}
"""

@Suite struct OutputTests {
    @Test func buildsAWeek() throws {
        let week = try MenuOutput.decode(from: modelAnswer).weekMenu(context: context, calendar: madrid, source: "test")
        #expect(week.weekStart == day("2026-12-14"))
        #expect(week.days.map(\.date) == [day("2026-12-14"), day("2026-12-15")])
        let monday = try #require(week.day(day("2026-12-14")))
        #expect(monday.servedMeals.map(\.kind) == [.lunch])
        let lunch = try #require(monday.meal(.lunch))
        #expect(lunch.compactLines == ["炖小扁豆", "比斯开式鳕鱼", "肉酱千层面"])
        #expect(lunch.compactGroups == [["炖小扁豆"], ["比斯开式鳕鱼", "肉酱千层面"]])
        #expect(lunch.courses(.dessert).first?.dishes.map(\.chinese) == ["酸奶", "水果"])
        #expect(lunch.courses(.dessert).first?.dishes.map(\.original) == ["Yogur", "fruta"])
        let tuesday = try #require(week.day(day("2026-12-15"))?.meal(.lunch))
        #expect(tuesday.courses.first?.kind == .main)
        #expect(tuesday.courses.first?.dishes.first?.display == "Arroz a la cubana")
    }

    @Test func acceptsFencesAndPreamble() throws {
        let fenced = "```json\n" + modelAnswer + "\n```"
        #expect(try MenuOutput.decode(from: fenced).days.count == 2)
        let chatty = "Here is the menu:\n" + modelAnswer + "\nLet me know if you need anything else."
        #expect(try MenuOutput.decode(from: chatty).days.count == 2)
    }

    @Test func repairsTruncatedAnswers() throws {
        let cut = String(modelAnswer.prefix(upTo: modelAnswer.range(of: "{\"weekday\": \"martes\"")!.lowerBound))
        let output = try MenuOutput.decode(from: cut)
        #expect(output.days.count == 1)
        let midString = String(modelAnswer.prefix(upTo: modelAnswer.range(of: "Lasaña")!.upperBound))
        #expect(throws: Never.self) { try MenuOutput.decode(from: midString) }
    }

    @Test func rejectsNonMenus() {
        #expect(throws: AIError.invalidResponse) { try MenuOutput.decode(from: "I can't read this image.") }
        let empty = #"{"found_menu": false, "week_start": null, "days": [], "warnings": ["blurry"]}"#
        #expect(throws: AIError.noMenuFound) { try MenuOutput.decode(from: empty).weekMenu(context: context, calendar: madrid, source: "") }
    }

    @Test func fallsBackToSuggestedWeek() throws {
        let noDates = #"{"days": [{"day": "Jueves", "meals": [{"type": "cena", "courses": [{"kind": "primero", "items": [{"original": "Sopa", "chinese": "汤"}]}]}]}]}"#
        let week = try MenuOutput.decode(from: noDates).weekMenu(context: context, calendar: madrid, source: "")
        #expect(week.weekStart == day("2026-12-14"))
        #expect(week.days.first?.date == day("2026-12-17"))
        #expect(week.days.first?.meal(.dinner)?.courses.first?.dishes.first?.chinese == "汤")
    }

    @Test func farAwayDatesAreIgnored() throws {
        let wrongYear = #"{"week_start": "2019-12-16", "days": [{"weekday": "monday", "date": "2019-12-16", "meals": [{"meal": "lunch", "courses": [{"course": "main", "dishes": [{"es": "Paella", "zh": "海鲜饭"}]}]}]}]}"#
        let week = try MenuOutput.decode(from: wrongYear).weekMenu(context: context, calendar: madrid, source: "")
        #expect(week.weekStart == day("2026-12-14"))
        #expect(week.days.first?.date == day("2026-12-14"))
    }

    @Test func suggestedWeekFollowsToday() {
        let wednesday = RecognitionContext(now: at("2026-12-09", 10), calendar: madrid, imageCount: 1)
        #expect(wednesday.suggestedWeek == day("2026-12-07"))
        let friday = RecognitionContext(now: at("2026-12-11", 19), calendar: madrid, imageCount: 1)
        #expect(friday.suggestedWeek == day("2026-12-14"))
    }

    @Test func schemaIsValidJSON() throws {
        #expect(JSONSerialization.isValidJSONObject(MenuPrompt.jsonSchema))
        let text = MenuPrompt.userText(context)
        #expect(text.contains("2026-12-14"))
        #expect(MenuPrompt.userText(context, ocrText: "LUNES").contains("LUNES"))
    }
}

@Suite struct ServiceTests {
    @Test func buildsEndpoints() throws {
        var service = AIService(preset: .openAI)
        #expect(try service.endpoint(path: "chat/completions").absoluteString == "https://api.openai.com/v1/chat/completions")
        service.baseURL = "https://example.com/v1/chat/completions/"
        #expect(try service.endpoint(path: "chat/completions").absoluteString == "https://example.com/v1/chat/completions")
        service.baseURL = "http://example.com/v1"
        #expect(throws: AIError.invalidEndpoint) { try service.endpoint(path: "models") }
        service.baseURL = "http://192.168.1.20:11434/v1"
        #expect(try service.endpoint(path: "models").absoluteString == "http://192.168.1.20:11434/v1/models")
        service.baseURL = "https://user:pass@example.com/v1"
        #expect(throws: AIError.invalidEndpoint) { try service.endpoint(path: "models") }
    }

    @Test func everyPresetIsUsable() throws {
        for preset in ProviderPreset.allCases where !preset.style.isApple && preset != .azureOpenAI {
            let service = AIService(preset: preset)
            #expect(throws: Never.self, "\(preset)") { _ = try service.endpoint(path: "models") }
        }
        #expect(AIService(preset: .anthropic).isOfficialAnthropic)
        #expect(!AIService(preset: .deepSeek).supportsVision)
        #expect(AIService(preset: .anthropic).model.isEmpty)
        #expect(ServiceCatalog.starter.services.map(\.preset) == [.appleOnDevice])
    }

    @Test func extraBodyIsChecked() {
        var options = RequestOptions()
        options.extraBody = #"{"temperature": 0.2, "top_p": 0.9}"#
        #expect((try? options.extraParameters())?.count == 2)
        options.extraBody = #"{"model": "other"}"#
        #expect(throws: AIError.invalidOptions) { try options.extraParameters() }
        options.extraBody = "[1, 2]"
        #expect(throws: AIError.invalidOptions) { try options.extraParameters() }
    }

    @Test func catalogDropsUnknownPresets() throws {
        let json = #"{"services": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "name": "x", "preset": "futureThing", "baseURL": "", "model": "", "auth": "bearer", "supportsVision": true, "enabled": true, "options": {}}, \#(String(decoding: try JSONEncoder().encode(AIService(preset: .gemini)), as: UTF8.self))], "updatedAt": 0}"#
        let catalog = try JSONDecoder().decode(ServiceCatalog.self, from: Data(json.utf8))
        #expect(catalog.services.map(\.preset) == [.gemini])
    }
}

@Suite struct HTTPTests {
    let client = HTTPMenuClient()
    let request = RecognitionRequest(images: [Data([0xFF, 0xD8, 0xFF])], ocrText: nil, context: context)

    @Test func anthropicBodyUsesStructuredOutputs() throws {
        var service = AIService(preset: .anthropic)
        service.model = "claude-opus-5-5"
        service.options.effort = .medium
        let body = try client.anthropicBody(service: service, request: request, structured: true, fallbacks: true)
        #expect(body["model"] as? String == "claude-opus-5-5")
        #expect(body["max_tokens"] as? Int == 16_000)
        #expect(body["fallbacks"] as? String == "default")
        #expect(body["temperature"] == nil)
        #expect(body["thinking"] == nil)
        let config = try #require(body["output_config"] as? [String: Any])
        #expect(config["effort"] as? String == "medium")
        #expect((config["format"] as? [String: Any])?["type"] as? String == "json_schema")
        let messages = try #require(body["messages"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: Any]])
        #expect(content.first?["type"] as? String == "image")
        #expect(content.last?["type"] as? String == "text")
        #expect(JSONSerialization.isValidJSONObject(body))
        let plain = try client.anthropicBody(service: service, request: request, structured: false, fallbacks: false)
        #expect(plain["fallbacks"] == nil)
        #expect((plain["output_config"] as? [String: Any])?["format"] == nil)
    }

    @Test func openAIBodyChoosesTokenField() throws {
        var service = AIService(preset: .openAI)
        service.model = "gpt-5.2"
        let modern = try client.openAIBody(service: service, request: request, jsonMode: true, optional: true)
        #expect(modern["max_completion_tokens"] as? Int == 16_000)
        #expect(modern["max_tokens"] == nil)
        #expect((modern["response_format"] as? [String: Any])?["type"] as? String == "json_object")
        service.model = "qwen-vl-max"
        let classic = try client.openAIBody(service: service, request: request, jsonMode: false, optional: false)
        #expect(classic["max_tokens"] as? Int == 8_192)
        #expect(classic["response_format"] == nil)
        let messages = try #require(classic["messages"] as? [[String: Any]])
        let parts = try #require(messages.last?["content"] as? [[String: Any]])
        #expect(((parts.last?["image_url"] as? [String: Any])?["url"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true)
    }

    @Test func textOnlyServicesGetOCRText() throws {
        let ocr = RecognitionRequest(images: [], ocrText: "LUNES  Lentejas", context: context)
        let body = try client.openAIBody(service: AIService(preset: .deepSeek), request: ocr, jsonMode: true, optional: true)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect((messages.last?["content"] as? String)?.contains("Lentejas") == true)
    }

    @Test func geminiModelNamesAreBare() {
        var service = AIService(preset: .gemini)
        service.model = "models/gemini-3-flash"
        #expect(HTTPMenuClient.requestModel(service) == "gemini-3-flash")
    }

    @Test func readsAnthropicResponses() throws {
        let ok = #"{"content": [{"type": "text", "text": "{\"days\": []}"}], "stop_reason": "end_turn"}"#
        #expect(try HTTPMenuClient.anthropicText(from: Data(ok.utf8)) == #"{"days": []}"#)
        let refusal = #"{"content": [], "stop_reason": "refusal"}"#
        #expect(throws: AIError.refused) { try HTTPMenuClient.anthropicText(from: Data(refusal.utf8)) }
        let cut = #"{"content": [{"type": "text", "text": "{\"days\": [{\"weekday\": \"mon"}], "stop_reason": "max_tokens"}"#
        #expect(throws: AIError.outputTruncated) { try HTTPMenuClient.anthropicText(from: Data(cut.utf8)) }
    }

    @Test func readsOpenAIResponses() throws {
        let text = #"{"choices": [{"message": {"content": "{}"}, "finish_reason": "stop"}]}"#
        #expect(try HTTPMenuClient.openAIText(from: Data(text.utf8)) == "{}")
        let parts = #"{"choices": [{"message": {"content": [{"type": "text", "text": "{\"a\""}, {"type": "text", "text": ": 1}"}]}}]}"#
        #expect(try HTTPMenuClient.openAIText(from: Data(parts.utf8)) == #"{"a": 1}"#)
        let filtered = #"{"choices": [{"message": {"content": ""}, "finish_reason": "content_filter"}]}"#
        #expect(throws: AIError.refused) { try HTTPMenuClient.openAIText(from: Data(filtered.utf8)) }
    }

    @Test func readsModelLists() throws {
        let anthropic = #"{"data": [{"id": "claude-opus-5-5", "display_name": "Claude Opus 5.5", "capabilities": {"image_input": {"supported": true}}}], "has_more": false}"#
        let models = try HTTPMenuClient.parseModels(Data(anthropic.utf8), gemini: false)
        #expect(models == [ModelInfo(id: "claude-opus-5-5", name: "Claude Opus 5.5", supportsImages: true)])
        let gemini = #"{"data": [{"id": "models/gemini-3-flash"}, {"id": "models/gemini-3-flash"}]}"#
        #expect(try HTTPMenuClient.parseModels(Data(gemini.utf8), gemini: true).map(\.id) == ["gemini-3-flash"])
        #expect(HTTPMenuClient.errorMessage(Data(#"{"error": {"message": "invalid x-api-key"}}"#.utf8)) == "invalid x-api-key")
    }

    @Test func picksAModelFromTheList() {
        func list(_ ids: [String]) -> [ModelInfo] { ids.map { ModelInfo(id: $0, name: $0, supportsImages: nil) } }
        let openAI = list(["text-embedding-3-large", "gpt-5.2-pro", "gpt-4o", "gpt-5.2", "whisper-1", "gpt-5.2-mini", "dall-e-3", "o4-mini"])
        #expect(ModelInfo.arranged(openAI, style: .openAI).first?.id == "dall-e-3")
        #expect(ModelInfo.suggested(in: openAI, style: .openAI, needsImages: true)?.id == "o4-mini")
        let qwen = list(["qwen-max", "qwen3-vl-plus", "qwen-vl-max", "qwen2.5-vl-72b-instruct", "text-embedding-v4"])
        #expect(ModelInfo.suggested(in: qwen, style: .openAI, needsImages: true)?.id == "qwen3-vl-plus")
        #expect(ModelInfo.suggested(in: list(["deepseek-chat", "deepseek-reasoner"]), style: .openAI, needsImages: false)?.id == "deepseek-reasoner")
        let zhipu = list(["glm-4.6", "glm-4.5v", "glm-4.6v-flash", "cogview-4"])
        #expect(ModelInfo.suggested(in: zhipu, style: .openAI, needsImages: true)?.id == "glm-4.6v-flash")
        // Anthropic lists newest first and that order is kept.
        let claude = [ModelInfo(id: "claude-opus-5-5", name: "Opus", supportsImages: true), ModelInfo(id: "claude-sonnet-5", name: "Sonnet", supportsImages: true)]
        #expect(ModelInfo.arranged(claude, style: .anthropic) == claude)
        #expect(ModelInfo.suggested(in: claude, style: .anthropic, needsImages: true)?.id == "claude-opus-5-5")
        // A provider that says a model cannot see images is believed.
        let said = [ModelInfo(id: "gpt-5", name: "gpt-5", supportsImages: false), ModelInfo(id: "b-model", name: "b", supportsImages: true)]
        #expect(ModelInfo.suggested(in: said, style: .openAI, needsImages: true)?.id == "b-model")
        #expect(!ModelInfo.looksVisual("qwen-turbo3"))
        #expect(ModelInfo.looksVisual("openai/o3"))
    }
}
