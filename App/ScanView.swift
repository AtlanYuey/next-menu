import PhotosUI
import SwiftUI
import VisionKit

/// Photograph or pick the menu, recognize it, then review before saving.
struct ScanView: View {
    var initialImages: [UIImage]

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var images: [UIImage] = []
    @State private var showScanner = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var run = RecognitionRun()
    @State private var result: WeekMenu?
    @State private var warnings: [String] = []
    @State private var didAppear = false

    private var scannerSupported: Bool { VNDocumentCameraViewController.isSupported }

    var body: some View {
        NavigationStack {
            Group {
                if result != nil {
                    WeekEditorForm(week: Binding { result ?? .template(model.nextMonday, calendar: model.calendar) } set: { result = $0 },
                                   warnings: warnings)
                } else {
                    capture
                }
            }
            .navigationTitle(result == nil ? "拍菜单" : "检查一下")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner { pages in
                showScanner = false
                images += pages
                startIfReady()
            } onCancel: {
                showScanner = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var loaded: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        loaded.append(image)
                    }
                }
                pickerItems = []
                images += loaded
                startIfReady()
            }
        }
        .onChange(of: run.isRunning) { _, running in
            guard !running else { return }
            if case .done(let week, let notes) = run.phase {
                warnings = notes
                withAnimation { result = week }
            }
        }
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            images = initialImages
            if images.isEmpty, scannerSupported {
                showScanner = true
            } else {
                startIfReady()
            }
        }
        .onDisappear { run.cancel() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("取消", role: .cancel) {
                run.cancel()
                dismiss()
            }
        }
        if result != nil {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", role: .confirm) { save() }
                    .disabled(result?.normalized().isEmptyMenu ?? true)
            }
        }
    }

    private var capture: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !images.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 140)
                                .clipShape(.rect(cornerRadius: 14))
                                .overlay(alignment: .topTrailing) {
                                    if !run.isRunning {
                                        Button("移除", systemImage: "xmark.circle.fill") { images.remove(at: index) }
                                            .labelStyle(.iconOnly)
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black.opacity(0.5))
                                            .padding(6)
                                    }
                                }
                        }
                    }
                }
                status
                if !run.isRunning {
                    GlassEffectContainer(spacing: 12) {
                        VStack(spacing: 12) {
                            if scannerSupported {
                                Button { showScanner = true } label: {
                                    Label(images.isEmpty ? "扫描菜单" : "再拍一张", systemImage: "doc.viewfinder")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                                .controlSize(.large)
                            }
                            PhotosPicker(selection: $pickerItems, maxSelectionCount: 6, matching: .images) {
                                Label("从相册选", systemImage: "photo.on.rectangle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                            if !images.isEmpty {
                                Button {
                                    run.start(images: images, services: model.catalog.chain)
                                } label: {
                                    Label("开始识别", systemImage: "sparkles")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glassProminent)
                                .controlSize(.large)
                            }
                        }
                    }
                }
                chainFooter
            }
            .padding()
        }
    }

    @ViewBuilder
    private var status: some View {
        switch run.phase {
        case .idle, .done:
            EmptyView()
        case .running(let text):
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(text)
                    .font(.headline)
                    .contentTransition(.opacity)
                Button("停止", role: .cancel) { run.cancel() }
                    .buttonStyle(.glass)
            }
            .padding()
            .frame(maxWidth: .infinity)
            log
        case .failed(let message):
            VStack(alignment: .leading, spacing: 10) {
                Label("没能识别出菜单", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("改为手动录入") {
                    result = .template(RecognitionContext(now: Date(), calendar: model.calendar, imageCount: 0).suggestedWeek, calendar: model.calendar)
                }
                .buttonStyle(.glass)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(.orange.opacity(0.12)), in: .rect(cornerRadius: 20))
        }
    }

    private var log: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(run.lines) { line in
                Text(line.text)
                    .font(.caption.monospaced())
                    .foregroundStyle(line.failed ? .orange : .secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chainFooter: some View {
        let names = model.catalog.chain.map(\.name)
        return Text(names.isEmpty ? "还没有启用识别服务，可在设置中添加。" : "依次尝试：" + names.joined(separator: " → "))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func startIfReady() {
        guard !images.isEmpty, !run.isRunning, result == nil else { return }
        run.start(images: images, services: model.catalog.chain)
    }

    private func save() {
        guard var week = result else { return }
        week.skipped = false
        model.save(week)
        dismiss()
    }
}

struct DocumentScanner: UIViewControllerRepresentable {
    var onFinish: ([UIImage]) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        let onCancel: () -> Void

        init(onFinish: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
            self.onFinish = onFinish
            self.onCancel = onCancel
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) {
            onCancel()
        }
    }
}
