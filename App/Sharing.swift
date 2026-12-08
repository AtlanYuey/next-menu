import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A menu file for ShareLink, AirDrop, Messages and Files.
struct ArchiveFile: Transferable {
    var archive: MenuArchive
    var name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .nextMenuArchive) { file in
            SentTransferredFile(try file.write())
        }
    }

    func write() throws -> URL {
        let directory = URL.temporaryDirectory.appending(path: "share-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(name).\(MenuArchive.fileExtension)", directoryHint: .notDirectory)
        try archive.encoded().write(to: url, options: .atomic)
        return url
    }
}

// MARK: Bring two iPhones together to share

/// What the screen currently offers when two devices are brought together.
@Observable @MainActor
final class ProximityShare {
    static let shared = ProximityShare()
    var file: ArchiveFile?
}

extension View {
    /// Offers `file` to AirDrop's "bring devices together" while this view is visible.
    func proximityShare(_ file: ArchiveFile) -> some View {
        onAppear { ProximityShare.shared.file = file }
            .onDisappear {
                if ProximityShare.shared.file?.name == file.name { ProximityShare.shared.file = nil }
            }
    }
}

/// Publishes the current file through UIKit's activity items configuration,
/// which the system reads for proximity sharing.
struct ProximityShareAnchor: UIViewControllerRepresentable {
    var file: ArchiveFile?

    func makeUIViewController(context: Context) -> AnchorController { AnchorController() }

    func updateUIViewController(_ controller: AnchorController, context: Context) {
        controller.offer(file)
    }

    final class AnchorController: UIViewController {
        private var offeredName: String?
        private var configuration: UIActivityItemsConfiguration?

        func offer(_ file: ArchiveFile?) {
            guard file?.name != offeredName else { apply(); return }
            offeredName = file?.name
            if let file, let url = try? file.write() {
                let configuration = UIActivityItemsConfiguration(objects: [url as NSURL])
                self.configuration = configuration
            } else {
                configuration = nil
            }
            apply()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        private func apply() {
            activityItemsConfiguration = configuration
            parent?.activityItemsConfiguration = configuration
            view.window?.rootViewController?.activityItemsConfiguration = configuration
        }
    }
}

// MARK: Poster image

@MainActor
enum PosterRenderer {
    static func image(for week: WeekMenu, preferences: MenuPreferences, scale: CGFloat) -> Image? {
        let poster = WeekPoster(week: week, showOriginal: preferences.showOriginal, meals: preferences.shownMeals,
                                mealDays: preferences.mealDays, color: preferences.theme.color)
        let renderer = ImageRenderer(content: poster.environment(\.colorScheme, .light))
        renderer.scale = max(2, scale)
        renderer.proposedSize = ProposedViewSize(width: 760, height: nil)
        guard let image = renderer.uiImage else { return nil }
        return Image(uiImage: image)
    }
}

struct WeekPoster: View {
    var week: WeekMenu
    var showOriginal: Bool
    var meals: [MealKind]
    var mealDays: Set<Weekday>
    var color: Color
    private let calendar = Calendar.menu()

    private func served(_ day: DayMenu) -> [Meal] {
        guard mealDays.contains(day.date.weekday(calendar)) else { return [] }
        return day.servedMeals.filter { meals.contains($0.kind) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("本周菜单").font(.largeTitle.weight(.heavy))
                Spacer()
                Text(week.rangeLabel(calendar, through: mealDays.max { $0.rawValue < $1.rawValue } ?? .friday))
                    .font(.title2.weight(.semibold)).foregroundStyle(.secondary)
            }
            ForEach(week.days.filter { !served($0).isEmpty }) { day in
                VStack(alignment: .leading, spacing: 10) {
                    Text(DayText.full(day.date, calendar: calendar))
                        .font(.title3.weight(.bold))
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(served(day)) { meal in
                            VStack(alignment: .leading, spacing: 6) {
                                Label(meal.kind.chinese, systemImage: meal.kind.symbol)
                                    .font(.headline)
                                    .foregroundStyle(color)
                                CourseRows(meal: meal, showOriginal: showOriginal)
                                    .font(.subheadline)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .background(color.opacity(0.08), in: .rect(cornerRadius: 14))
                        }
                    }
                }
            }
        }
        .padding(28)
        .frame(width: 760)
        .background(.white)
    }
}
