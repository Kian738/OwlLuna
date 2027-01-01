import SwiftUI
import SwiftData

/// PDFs from another app waiting for a shelf, and notebook files coming in.
@MainActor
@Observable
final class IncomingPDFDesk {
    struct Added: Identifiable {
        let id = UUID()
        let notebook: UUID?
        let message: String
        let firstPage: UUID?
        var symbol = "doc.richtext"
        var stays = false
    }

    private(set) var asking: [URL] = []
    var showsShelfPicker = false
    private(set) var notebookRun: PDFImportRun?
    @ObservationIgnored private var notebookTally = Tally()
    var added: Added?

    @ObservationIgnored var toShelf: ([URL], UUID?) -> Void = { _, _ in }
    @ObservationIgnored var open: (UUID, UUID?) -> Void = { _, _ in }

    var waits: Bool { !asking.isEmpty && !showsShelfPicker }
    var isAsking: Bool { !asking.isEmpty || showsShelfPicker || notebookRun?.isAsking == true }

    /// An active shelf is the destination; otherwise, choose one if shelves exist.
    func receive(_ urls: [URL], shelf: UUID?, hasShelves: Bool) {
        guard !urls.isEmpty else { return }
        if shelf != nil || !hasShelves { return toShelf(urls, shelf) }
        asking += urls
    }

    func chooseShelf(_ shelf: UUID?) {
        let urls = take()
        showsShelfPicker = false
        if !urls.isEmpty { toShelf(urls, shelf) }
    }

    /// Closing the destination picker cancels import and removes only copies made for the app.
    func shelfPickerClosed() {
        showsShelfPicker = false
        discard()
    }

    func endRun(_ ended: PDFImportRun) {
        if notebookRun === ended { notebookRun = nil }
    }

    /// Files of notebooks, chosen in the library or opened from another app: each comes in whole on `shelf`.
    func bringIn(_ files: [URL], shelf: UUID?, store: LibraryStore) {
        guard !files.isEmpty else { return }
        let going = notebookRun.flatMap { $0.isFinished ? nil : $0 }
        let run = going ?? PDFImportRun(noun: .files)
        if going == nil { notebookTally = Tally() }
        let tally = notebookTally
        notebookRun = run
        run.add(files) { url, _, progress in
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
                IncomingPDFs.discard(url)
            }
            let summary = try await store.importNotebooks(from: url, shelf: shelf) { step in
                guard step.total > 0 else { return }
                let part = Double(step.done) / Double(step.total) / 2
                progress(step.step == .adding ? 0.5 + part : part)
            }
            tally.summary.add(summary)
            tally.files += 1
        }
        guard going == nil else { return }
        Task {
            await run.finish()
            guard tally.files > 0 else { return }
            let summary = tally.summary
            await AppModel.shared.flashcards.load()
            let only = summary.arrived.count == 1 ? summary.arrived[0] : nil
            let message = summary.importMessage(title: only.flatMap { store.record($0)?.title.orUntitled })
            AccessibilityNotification.Announcement(message).post()
            added = Added(notebook: only, message: message, firstPage: nil, symbol: "book.closed", stays: summary.unreadable > 0)
        }
    }

    private func take() -> [URL] {
        defer { asking = [] }
        return asking
    }

    private func discard() {
        for url in take() { IncomingPDFs.discard(url) }
    }

    @MainActor
    private final class Tally {
        var summary = LibraryBackup.Summary()
        var files = 0
    }
}

extension View {
    func incomingPDFs(_ desk: IncomingPDFDesk, active: Bool, edge: VerticalEdge = .bottom) -> some View {
        modifier(IncomingPDFStage(desk: desk, active: active, edge: edge))
    }
}

private struct IncomingPDFStage: ViewModifier {
    let desk: IncomingPDFDesk
    let active: Bool
    let edge: VerticalEdge
    @State private var front = FrontSpot()

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear.background(FrontProbe(spot: front))
            }
            .overlay(alignment: edge == .top ? .top : .bottom) {
                if active {
                    IncomingPDFNews(desk: desk, edge: edge)
                        .padding(.top, edge == .top ? 56 : 0)
                }
            }
            .sheet(isPresented: Binding(get: { active && desk.showsShelfPicker }, set: { if !$0 { desk.shelfPickerClosed() } })) {
                ShelfDestinationPicker(choose: desk.chooseShelf)
            }
            .task(id: active && desk.waits) { await askOnceInFront() }
    }

    private func askOnceInFront() async {
        while active, desk.waits, !Task.isCancelled {
            if front.isFront {
                desk.showsShelfPicker = true
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

@MainActor
final class FrontSpot {
    weak var view: UIView?

    var isFront: Bool {
        guard let view, var top = view.window?.rootViewController else { return false }
        while let presented = top.presentedViewController {
            if presented.isBeingDismissed || presented.isBeingPresented { return false }
            top = presented
        }
        return view.isDescendant(of: top.view)
    }

    /// Whether the screen is being taken down, with whatever is presented over it.
    var isLeaving: Bool {
        var responder: UIResponder? = view
        while let current = responder {
            if (current as? UIViewController)?.isBeingDismissed == true { return true }
            responder = current.next
        }
        return false
    }
}

struct FrontProbe: UIViewRepresentable {
    let spot: FrontSpot

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        spot.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { spot.view = view }
}

private struct IncomingPDFNews: View {
    let desk: IncomingPDFDesk
    let edge: VerticalEdge
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if let run = desk.notebookRun { PDFImportStatus(run: run, edge: edge) { desk.endRun(run) }.id(ObjectIdentifier(run)) }
            ZStack {
                if let added = desk.added {
                    IncomingPDFSlip(added: added) {
                        desk.added = nil
                        if let notebook = added.notebook { desk.open(notebook, added.firstPage) }
                    } dismiss: {
                        desk.added = nil
                    }
                    .padding(edge == .bottom ? .bottom : .top, Space.x4)
                    .transition(reduceMotion ? .opacity : .move(edge: edge == .bottom ? .bottom : .top).combined(with: .opacity))
                }
            }
            .animation(Motion.adaptive(Motion.standard, reduceMotion: reduceMotion), value: desk.added?.id)
        }
        .task(id: desk.added?.id) {
            guard let added = desk.added, !added.stays, !voiceOver, !LaunchOptions.keepsUndoVisible else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { desk.added = nil }
        }
    }
}

/// The library's slip for imported notebooks, with Open in place of Undo.
private struct IncomingPDFSlip: View {
    let added: IncomingPDFDesk.Added
    let open: () -> Void
    let dismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.x2)) : AnyLayout(HStackLayout(spacing: Space.x3))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: Space.x3) {
                Image(systemName: added.symbol)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
                Text(added.message)
                    .font(.subheadline)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            HStack(spacing: Space.x1) {
                if added.notebook != nil {
                    Button("Open", action: open)
                        .buttonStyle(.owlLuna(.primary, compact: true))
                        .accessibilityIdentifier("incomingPDF.slip.open")
                }
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.textSecondary)
                .accessibilityLabel(Text("Dismiss"))
            }
        }
        .padding(.leading, Space.x4)
        .padding(.trailing, Space.x1)
        .padding(.vertical, stacked ? Space.x3 : Space.x1)
        .frame(maxWidth: 520)
        .board(in: RoundedRectangle.bar)
        .padding(.horizontal, Space.x4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("incomingPDF.slip")
    }
}
