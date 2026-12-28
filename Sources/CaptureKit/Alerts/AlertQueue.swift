@MainActor
protocol AlertPresenter: AnyObject {
    func present(_ alert: CaptureAlert, then answer: @escaping @MainActor (AlertChoice) -> Void)
    func bringToFront()
    func finish()
}

@MainActor
final class AlertQueue {
    private let presenter: AlertPresenter
    private var waiting: [(alert: CaptureAlert, answer: @MainActor (AlertChoice) -> Void)] = []
    private(set) var isPresenting = false
    var onChange: @MainActor () -> Void = {}
    var isHeld = false {
        didSet { presentNext() }
    }

    var isIdle: Bool { !isPresenting && waiting.isEmpty }

    init(presenter: AlertPresenter) {
        self.presenter = presenter
    }

    func ask(_ alert: CaptureAlert, then answer: @escaping @MainActor (AlertChoice) -> Void) {
        waiting.append((alert, answer))
        presentNext()
        onChange()
    }

    func bringToFront() {
        presenter.bringToFront()
    }

    private func presentNext() {
        guard !isHeld, !isPresenting, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        isPresenting = true
        presenter.present(next.alert) { choice in
            self.isPresenting = false
            next.answer(choice)
            self.presentNext()
            if self.isIdle { self.presenter.finish() }
            self.onChange()
        }
    }
}
