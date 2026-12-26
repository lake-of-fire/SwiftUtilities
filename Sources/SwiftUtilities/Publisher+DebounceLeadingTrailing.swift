import Foundation
import Combine

public extension Publisher {
    /// Leading + conditional trailing:
    /// - Emits the first value immediately (leading)
    /// - Starts a quiet window of `interval`
    /// - Emits the last value at the end of the quiet window (trailing) **only if** at least
    ///   one more value arrived after the leading within that window.
    /// - If only a single value occurs in a burst, no trailing is emitted.
    @inlinable
    func debounceLeadingTrailing<S: Scheduler>(
        for interval: S.SchedulerTimeType.Stride,
        scheduler: S
    ) -> AnyPublisher<Output, Failure> {
        let upstream = self
        return AnyPublisher(
            DebounceLeadingTrailingPublisher(
                upstream: upstream,
                interval: interval,
                scheduler: scheduler
            )
        )
    }
    
}

@usableFromInline
struct DebounceLeadingTrailingPublisher<Upstream: Publisher, S: Scheduler>: Publisher {
    @usableFromInline typealias Output = Upstream.Output
    @usableFromInline typealias Failure = Upstream.Failure

    @usableFromInline let upstream: Upstream
    @usableFromInline let interval: S.SchedulerTimeType.Stride
    @usableFromInline let scheduler: S

    @usableFromInline
    init(upstream: Upstream, interval: S.SchedulerTimeType.Stride, scheduler: S) {
        self.upstream = upstream
        self.interval = interval
        self.scheduler = scheduler
    }

    @usableFromInline
    func receive<Sub: Subscriber>(subscriber: Sub)
    where Sub.Input == Output, Sub.Failure == Failure {
        let relay = PassthroughSubject<Output, Failure>()
        // Annotate each element with a monotonically increasing burstID and index-in-burst.
        // A "burst" is a run of events where consecutive events are separated by ≤ interval.
        let annotated = relay
            .map { (value: $0, time: scheduler.now) }
            .scan((lastTime: Optional<S.SchedulerTimeType>.none,
                   burstID: 0,
                   indexInBurst: 0,
                   value: Optional<Output>.none)) { state, input in
                var burstID = state.burstID
                var index = state.indexInBurst
                if let last = state.lastTime, last.distance(to: input.time) <= interval {
                    index += 1 // same burst
                } else {
                    burstID += 1 // new burst
                    index = 1
                }
                return (lastTime: input.time,
                        burstID: burstID,
                        indexInBurst: index,
                        value: input.value)
            }
            .map { (value: $0.value!, burstID: $0.burstID, indexInBurst: $0.indexInBurst) }
            .share()

        // Leading = first element in each burst (immediate)
        let leading = annotated
            .filter { $0.indexInBurst == 1 }
            .map { $0.value }

        // Trailing = last element of each burst, but only if burst had ≥ 2 elements.
        // Debounce naturally fires at the end of a quiet window.
        let trailing = annotated
            .debounce(for: interval, scheduler: scheduler)
            .filter { $0.indexInBurst > 1 }
            .map { $0.value }

        // Connect upstream only after both branches have subscribed to `relay`,
        // preventing synchronous/prefixed upstream publishers from draining before
        // `trailing` attaches.
        let connectable = upstream.multicast(subject: relay)
        let subscription = DebounceLeadingTrailingSubscription(
            downstream: subscriber,
            merged: leading.merge(with: trailing),
            connectable: connectable
        )
        subscriber.receive(subscription: subscription)
        subscription.start()
    }
}

private final class DebounceLeadingTrailingSubscription<
    Output,
    Failure: Error,
    Merged: Publisher,
    Connectable: ConnectablePublisher
>: Subscription where Merged.Output == Output, Merged.Failure == Failure {
    private var mergedCancellable: AnyCancellable?
    private var upstreamConnection: Cancellable?
    private let lock = NSLock()
    private var started = false
    private var cancelled = false
    private var downstream: AnySubscriber<Output, Failure>?
    private var merged: Merged?
    private var connectable: Connectable?

    init<Sub: Subscriber>(
        downstream: Sub,
        merged: Merged,
        connectable: Connectable
    ) where Sub.Input == Output, Sub.Failure == Failure {
        self.downstream = AnySubscriber(downstream)
        self.merged = merged
        self.connectable = connectable
    }

    func start() {
        let localMerged: Merged?
        let localConnectable: Connectable?
        let localDownstream: AnySubscriber<Output, Failure>?
        lock.lock()
        guard !started, !cancelled else {
            lock.unlock()
            return
        }
        started = true
        localMerged = merged
        localConnectable = connectable
        localDownstream = downstream
        merged = nil
        connectable = nil
        lock.unlock()

        guard let localMerged, let localConnectable, let localDownstream else { return }
        let cancellable = localMerged.sink(
            receiveCompletion: { [weak self] completion in
                self?.finish(completion)
            },
            receiveValue: { [weak self] value in
                guard let self else { return }
                let target: AnySubscriber<Output, Failure>?
                self.lock.lock()
                target = self.cancelled ? nil : self.downstream
                self.lock.unlock()
                _ = target?.receive(value)
            }
        )
        let shouldConnect: Bool
        lock.lock()
        if cancelled {
            shouldConnect = false
        } else {
            mergedCancellable = cancellable
            shouldConnect = true
        }
        lock.unlock()
        guard shouldConnect else {
            cancellable.cancel()
            return
        }
        let connection = localConnectable.connect()
        lock.lock()
        if cancelled {
            lock.unlock()
            connection.cancel()
        } else {
            upstreamConnection = connection
            lock.unlock()
        }
    }

    private func finish(_ completion: Subscribers.Completion<Failure>) {
        let target: AnySubscriber<Output, Failure>?
        let upstream: Cancellable?
        let mergedSub: AnyCancellable?
        lock.lock()
        target = cancelled ? nil : downstream
        cancelled = true
        downstream = nil
        upstream = upstreamConnection
        upstreamConnection = nil
        mergedSub = mergedCancellable
        mergedCancellable = nil
        lock.unlock()
        upstream?.cancel()
        mergedSub?.cancel()
        target?.receive(completion: completion)
    }

    func request(_ demand: Subscribers.Demand) {}

    func cancel() {
        let upstream: Cancellable?
        let mergedSub: AnyCancellable?
        lock.lock()
        cancelled = true
        downstream = nil
        merged = nil
        connectable = nil
        upstream = upstreamConnection
        upstreamConnection = nil
        mergedSub = mergedCancellable
        mergedCancellable = nil
        lock.unlock()
        upstream?.cancel()
        mergedSub?.cancel()
    }
}
