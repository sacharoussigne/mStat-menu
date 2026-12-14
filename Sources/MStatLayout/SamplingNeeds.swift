import Foundation

/// Which collectors must run on the next tick. CPU and memory are always sampled (a few µs).
public struct SamplingNeeds: Equatable, Sendable {
    public var sensors = false
    /// Read every SMC sensor instead of the summary groups.
    public var sensorsDetailed = false
    public var gpu = false
    public var network = false
    public var diskIO = false
    public var processes = false
    /// Read temperatures on every tick (fan control) instead of every few seconds.
    public var sensorsFresh = false
    /// SMC keys to read even in summary mode.
    public var extraSensorKeys: Set<String> = []

    public init() {}

    /// - Parameters:
    ///   - layout: current user layout; only enabled modules count.
    ///   - openPanel: module whose detail panel is open, if any.
    public static func compute(layout: MenuLayout, openPanel: MetricKind?) -> SamplingNeeds {
        var needs = SamplingNeeds()
        let metrics = Set(layout.modules.filter(\.enabled).flatMap { $0.elements.flatMap(\.metrics) })
        needs.sensors = metrics.contains(where: \.usesSensors)
        needs.gpu = metrics.contains(.gpuUsage)
        needs.network = metrics.contains(where: \.usesNetwork)
        // Disk I/O counters are cheap: always read while the disk module is shown, so its
        // activity graph has history when the panel opens.
        needs.diskIO = metrics.contains(where: \.usesDiskIO) || layout.module(.disk).enabled

        guard let open = openPanel else { return needs }
        let module = layout.module(open)
        needs.processes = module.visibleSections.contains(where: \.isProcesses)
        switch open {
        case .cpu:
            // The CPU graph card shows the CPU temperature, the GPU card shows temperatures too.
            if module.isVisible(.cpuGraph) || module.isVisible(.cpuGPU) { needs.sensors = true }
            if module.isVisible(.cpuGPU) { needs.gpu = true }
        case .memory:
            break
        case .disk:
            if module.isVisible(.diskActivity) || module.isVisible(.diskProcesses) { needs.diskIO = true }
        case .network:
            needs.network = true
        case .sensors:
            needs.sensors = true
            needs.sensorsDetailed = module.isVisible(.sensorsAll)
        }
        return needs
    }
}
