import Foundation
import OSLog

protocol CaptureSchedulerDelegate: AnyObject {
    func schedulerDidTick(_ scheduler: CaptureScheduler)
}

final class CaptureScheduler {
    private var timer: DispatchSourceTimer?
    private var intervalSeconds: Int
    weak var delegate: CaptureSchedulerDelegate?

    init(intervalSeconds: Int) {
        self.intervalSeconds = max(1, intervalSeconds)
    }

    func updateInterval(seconds: Int) {
        intervalSeconds = max(1, seconds)
        restart()
    }

    func start() {
        guard timer == nil else { return }
        let q = DispatchQueue(label: "capture.scheduler.timer")
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + .seconds(intervalSeconds), repeating: .seconds(intervalSeconds), leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.delegate?.schedulerDidTick(self)
            }
        }
        timer = t
        t.resume()
        Log.scheduler.info("started @ \(self.intervalSeconds, privacy: .public)s")
        NSLog("[Scheduler] started @ %ds", self.intervalSeconds)
        // Fire an immediate tick so users can verify quickly
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.schedulerDidTick(self)
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        Log.scheduler.info("stopped")
        NSLog("[Scheduler] stopped")
    }

    private func restart() {
        stop()
        start()
        Log.scheduler.info("interval updated -> \(self.intervalSeconds, privacy: .public)s")
        NSLog("[Scheduler] interval updated -> %ds", self.intervalSeconds)
    }
}


