import SwiftUI

struct ServicesView: View {
    @Environment(AppModel.self) private var model
    @State private var adding: AIService?

    var body: some View {
        List {
            Section {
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
                            HStack {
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
        HStack {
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
    @State private var models: [ModelInfo] = []
    @State private var busy = false
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                TextField("名称", text: $service.name)
            } header: {
                Text(service.preset.name)
            }
            if service.style.isApple {
                appleSection
            } else {
                endpointSection
                modelSection
                advancedSection
                Section {
                    Button {
                        Task { await test() }
                    } label: {
                        HStack {
                            Label("测试连接并获取模型", systemImage: "bolt.horizontal")
                            if busy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(busy)
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(failed ? .orange : .green)
                    }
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
        .onAppear {
            if apiKey.isEmpty { apiKey = KeychainStore.key(for: service.id) ?? "" }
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
            TextField("接口地址", text: $service.baseURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.callout.monospaced())
            Picker("认证方式", selection: $service.auth) {
                ForEach(AuthStyle.allCases) { Text($0.name).tag($0) }
            }
            if service.auth != .none {
                SecureField("API Key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)
            }
        } header: {
            Text("接口")
        } footer: {
            Text(service.style == .anthropic ? "Anthropic Messages 格式。" : "OpenAI Chat Completions 兼容格式。局域网地址可以用 http，其余必须 https。Key 只保存在钥匙串。")
        }
    }

    private var modelSection: some View {
        Section {
            TextField("模型 ID", text: $service.model)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.callout.monospaced())
            if !models.isEmpty {
                Picker("从列表选择", selection: $service.model) {
                    ForEach(models) { info in
                        Text(info.supportsImages == false ? "\(info.id)（不支持图片）" : info.id).tag(info.id)
                    }
                    if !models.contains(where: { $0.id == service.model }) {
                        Text(service.model).tag(service.model)
                    }
                }
                .pickerStyle(.navigationLink)
            }
            Toggle("模型能看图片", isOn: $service.supportsVision)
        } header: {
            Text("模型")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("建议：\(service.preset.modelHint)")
                if !service.supportsVision {
                    Text("纯文字模型会先在本机识别出菜单文字，再交给模型整理和翻译。")
                }
                if service.isOfficialAnthropic && HTTPMenuClient.fallbackModels.contains(service.model) {
                    Text("已开启 Anthropic 服务器端回退：主模型拒绝时自动改用备用模型。")
                }
            }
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

    private func test() async {
        busy = true
        message = nil
        defer { busy = false }
        do {
            try service.validate()
            let list = try await HTTPMenuClient().models(service: service, apiKey: apiKey)
            models = list
            failed = false
            message = "连接成功，找到 \(list.count) 个模型。"
            if service.model.isEmpty, let first = list.first { service.model = first.id }
            if let info = list.first(where: { $0.id == service.model }), let images = info.supportsImages {
                service.supportsVision = images
            }
        } catch {
            failed = true
            message = (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func save() {
        do {
            try service.validate()
        } catch {
            failed = true
            message = (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
            return
        }
        if !service.style.isApple {
            KeychainStore.setKey(apiKey, for: service.id, synchronizable: model.device.keychainSync)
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
