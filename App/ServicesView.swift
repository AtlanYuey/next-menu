import SwiftUI
import UIKit

struct ServicesView: View {
    @Environment(AppModel.self) private var model
    @State private var adding: AIService?

    var body: some View {
        List {
            Section {
                if model.catalog.services.isEmpty {
                    ContentUnavailableView("还没有识别服务", systemImage: "sparkles", description: Text("从下面选一个服务添加。"))
                        .listRowBackground(Color.clear)
                }
                ForEach(model.catalog.services) { service in
                    NavigationLink {
                        ServiceEditor(service: service, isNew: false)
                    } label: {
                        ServiceRow(service: service)
                    }
                }
                .onMove { from, to in
                    model.updateCatalog { $0.services.move(fromOffsets: from, toOffset: to) }
                }
                .onDelete { offsets in
                    for index in offsets { KeychainStore.delete(model.catalog.services[index].id) }
                    model.updateCatalog { $0.services.remove(atOffsets: offsets) }
                }
            } header: {
                Text("尝试顺序")
            } footer: {
                Text("识别时从上往下依次尝试；一个失败（网络、额度、拒绝、格式错误）会自动换下一个。拖动可调整顺序，关掉开关可暂停使用。")
            }

            ForEach(ProviderPreset.Group.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(ProviderPreset.allCases.filter { $0.group == group }) { preset in
                        Button {
                            adding = AIService(preset: preset)
                        } label: {
                            HStack(spacing: 12) {
                                ProviderIcon(preset: preset, size: 28)
                                Text(preset.name)
                                Spacer()
                                if !preset.supportsVision {
                                    Text("文字模型").font(.caption).foregroundStyle(.secondary)
                                }
                                Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }

            Section {
                NavigationLink("图标许可") { IconLicenseView() }
            } footer: {
                Text("服务商图标来自 Lobe Icons（MIT），商标归各自公司所有。")
            }
        }
        .navigationTitle("识别服务")
        .toolbar { EditButton() }
        .sheet(item: $adding) { service in
            NavigationStack {
                ServiceEditor(service: service, isNew: true)
            }
        }
    }
}

struct ServiceRow: View {
    var service: AIService
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            ProviderIcon(preset: service.preset, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.name).font(.headline)
                Text(service.displayModel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if service.preset.needsKey && service.auth != .none && !KeychainStore.hasKey(for: service.id) {
                    Text("还没有填写 API Key").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            Toggle("启用", isOn: Binding {
                service.enabled
            } set: { on in
                model.updateCatalog { catalog in
                    if let index = catalog.services.firstIndex(where: { $0.id == service.id }) { catalog.services[index].enabled = on }
                }
            })
            .labelsHidden()
        }
    }
}

struct ServiceEditor: View {
    @State var service: AIService
    var isNew: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var apiKey = ""
    @State private var savedKey = ""
    @State private var savedHost: String?
    @State private var loaded = false
    @State private var models: [ModelInfo] = []
    @State private var fetching = false
    @State private var fetchError: String?
    @State private var refresh = 0
    @State private var saveError: String?
    @State private var copied = false

    private var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The model list depends on where the request goes and with which key.
    private var discoveryID: String {
        [service.baseURL, service.auth.rawValue, trimmedKey, String(refresh), loaded ? "1" : "0"].joined(separator: "\n")
    }

    private var canDiscover: Bool {
        loaded && !service.style.isApple && (service.auth == .none || !trimmedKey.isEmpty)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ProviderIcon(preset: service.preset, size: 40)
                    TextField("名称", text: $service.name)
                }
            } header: {
                Text(service.preset.name)
            }
            if service.style.isApple {
                appleSection
            } else {
                endpointSection
                modelSection
                advancedSection
            }
            if let saveError {
                Section {
                    Text(saveError).foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle(isNew ? "添加服务" : "编辑服务")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", role: .cancel) { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", role: .confirm) { save() }
            }
        }
        .task {
            guard !loaded else { return }
            savedKey = KeychainStore.key(for: service.id) ?? ""
            apiKey = savedKey
            savedHost = (try? service.endpoint(path: ""))?.host
            loaded = true
        }
        .task(id: discoveryID) { await discoverModels() }
        .onChange(of: service.baseURL) {
            models = []
            fetchError = nil
            // A saved key is not sent on to a different server by itself.
            let host = (try? service.endpoint(path: ""))?.host
            if !savedKey.isEmpty, apiKey == savedKey, host != savedHost { apiKey = "" }
        }
    }

    private var appleSection: some View {
        Section {
            LabeledContent("状态", value: AppleEngine.status(service.style == .appleOnDevice ? .onDevice : .privateCloud))
        } footer: {
            if service.style == .appleOnDevice {
                Text("在本机离线运行，免费、不需要密钥，也不上传照片。适合作为最后的兜底。")
            } else {
                Text("使用 Apple 私有云计算，需要 Apple 单独批准的权限（private-cloud-compute）。没有权限时会自动跳过，不会影响其他服务。")
            }
        }
    }

    private var endpointSection: some View {
        Section {
            TextField("接口地址", text: $service.baseURL, axis: .vertical)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.callout.monospaced())
            Picker("认证方式", selection: $service.auth) {
                ForEach(AuthStyle.allCases) { Text($0.name).tag($0) }
            }
            if service.auth != .none {
                TextField("API Key", text: $apiKey, axis: .vertical)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.callout.monospaced())
                    .privacySensitive()
                Button(copied ? "已复制" : "复制 API Key", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = trimmedKey
                    copied = true
                }
                .disabled(trimmedKey.isEmpty)
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            }
        } header: {
            Text("接口")
        } footer: {
            Text((service.style == .anthropic ? "Anthropic Messages 格式。" : "OpenAI Chat Completions 兼容格式。") + "局域网地址可以用 http，其余必须 https。Key 明文显示方便核对，只保存在钥匙串里；改到别的服务器时，已保存的 Key 不会跟过去，需要重新粘贴。")
        }
    }

    private var modelSection: some View {
        Section {
            if models.isEmpty {
                TextField("模型 ID", text: $service.model)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.callout.monospaced())
            } else {
                NavigationLink {
                    ModelPicker(models: models, selection: service.model) { id, info in
                        service.model = id
                        if let info { service.supportsVision = info.seesImages }
                    }
                } label: {
                    LabeledContent("模型") {
                        Text(service.model.isEmpty ? "请选择" : service.model)
                            .font(.callout.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            HStack {
                discoveryStatus
                Spacer()
                Button("重新获取", systemImage: "arrow.clockwise") { refresh += 1 }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(!canDiscover || fetching)
            }
            Toggle("模型能看图片", isOn: $service.supportsVision)
        } header: {
            Text("模型")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("填好 Key 后会自动获取这个服务的模型列表，没选过模型时会自动选一个能看图片的最新模型。获取不到时可以直接填写模型 ID，例如 \(service.preset.modelHint)。")
                if !service.supportsVision {
                    Text("纯文字模型会先在本机识别出菜单文字，再交给模型整理和翻译。")
                }
                if service.isOfficialAnthropic && HTTPMenuClient.fallbackModels.contains(service.model) {
                    Text("已开启 Anthropic 服务器端回退：主模型拒绝时自动改用备用模型。")
                }
            }
        }
    }

    @ViewBuilder private var discoveryStatus: some View {
        if fetching {
            HStack(spacing: 8) {
                ProgressView()
                Text("正在获取模型列表…")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        } else if let fetchError {
            Text("获取模型列表失败：\(fetchError)").font(.footnote).foregroundStyle(.orange)
        } else if !models.isEmpty {
            Text("已获取 \(models.count) 个模型").font(.footnote).foregroundStyle(.secondary)
        } else if service.auth != .none && trimmedKey.isEmpty {
            Text("填写 API Key 后自动获取模型列表").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var advancedSection: some View {
        Section {
            Picker("推理强度", selection: $service.options.effort) {
                ForEach(ReasoningEffort.allCases) { Text($0.name).tag($0) }
            }
            if service.style == .openAI {
                Picker("JSON 模式", selection: $service.options.jsonMode) {
                    ForEach(JSONModeSetting.allCases) { Text($0.name).tag($0) }
                }
            }
            Stepper(value: $service.options.timeoutSeconds, in: 30...600, step: 30) {
                LabeledContent("超时", value: "\(service.options.timeoutSeconds) 秒")
            }
            LabeledContent("最大输出 token") {
                TextField("默认", value: $service.options.maxTokens, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading) {
                Text("额外请求参数（JSON）").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $service.options.extraBody)
                    .font(.caption.monospaced())
                    .frame(minHeight: 60)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("高级")
        } footer: {
            Text("额外参数会合并进请求体，例如 {\"temperature\": 0.2}。0 表示使用默认 token 上限。")
        }
    }

    /// Fetches the model list shortly after the address or key stops changing.
    private func discoverModels() async {
        fetching = false
        guard canDiscover else { return }
        let identity = discoveryID
        do {
            try await Task.sleep(for: .milliseconds(700))
            fetching = true
            fetchError = nil
            let list = try await HTTPMenuClient().models(service: service, apiKey: trimmedKey)
            guard identity == discoveryID else { return }
            models = ModelInfo.arranged(list, style: service.style)
            if service.model.trimmingCharacters(in: .whitespaces).isEmpty,
               let pick = ModelInfo.suggested(in: models, style: service.style, needsImages: service.preset.supportsVision) {
                service.model = pick.id
                service.supportsVision = pick.seesImages
            } else if let info = models.first(where: { $0.id == service.model }), let images = info.supportsImages {
                service.supportsVision = images
            }
        } catch is CancellationError {
            return
        } catch {
            guard identity == discoveryID else { return }
            models = []
            fetchError = (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        if identity == discoveryID { fetching = false }
    }

    private func save() {
        do {
            try service.validate()
        } catch {
            saveError = (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
            return
        }
        if !service.style.isApple {
            KeychainStore.setKey(trimmedKey, for: service.id, synchronizable: model.device.keychainSync)
        }
        model.updateCatalog { catalog in
            if let index = catalog.services.firstIndex(where: { $0.id == service.id }) {
                catalog.services[index] = service
            } else {
                catalog.services.append(service)
            }
        }
        dismiss()
    }
}

/// Searchable list of the service's models, with room to type one that
/// is not listed.
struct ModelPicker: View {
    var models: [ModelInfo]
    var selection: String
    var choose: (String, ModelInfo?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var custom = ""

    private var shown: [ModelInfo] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return models }
        return models.filter { $0.id.localizedStandardContains(text) || $0.name.localizedStandardContains(text) }
    }

    var body: some View {
        List {
            Section {
                TextField("手动填写模型 ID", text: $custom)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.callout.monospaced())
                    .submitLabel(.done)
                    .onSubmit {
                        let id = custom.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !id.isEmpty else { return }
                        choose(id, models.first { $0.id == id })
                        dismiss()
                    }
            } footer: {
                Text("列表里没有的模型，可以在这里填写后按完成。")
            }
            Section("\(shown.count) 个模型") {
                ForEach(shown) { info in
                    Button {
                        choose(info.id, info)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(info.id).font(.callout.monospaced())
                                if info.name != info.id {
                                    Text(info.name).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if !info.isChatModel {
                                Text("非对话模型").font(.caption2).foregroundStyle(.secondary)
                            } else if !info.seesImages {
                                Text("不看图片").font(.caption2).foregroundStyle(.secondary)
                            }
                            if info.id == selection {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .searchable(text: $query, prompt: "搜索模型")
        .navigationTitle("选择模型")
        .navigationBarTitleDisplayMode(.inline)
    }
}
