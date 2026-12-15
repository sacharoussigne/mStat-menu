import Foundation
import Metal

/// Sustained CPU or GPU load used to heat the chip during calibration.
public final class LoadGenerator: @unchecked Sendable {
    public enum Kind: Sendable { case cpu, gpu }

    private let lock = NSLock()
    private var running = false
    private var threads: [Thread] = []
    public private(set) var kind: Kind?

    public init() {}

    private var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    public func start(_ kind: Kind) {
        stop()
        lock.lock()
        running = true
        self.kind = kind
        lock.unlock()
        switch kind {
        case .cpu:
            for _ in 0..<ProcessInfo.processInfo.activeProcessorCount {
                let t = Thread { [weak self] in self?.burnCPU() }
                t.qualityOfService = .userInitiated
                t.start()
                threads.append(t)
            }
        case .gpu:
            let t = Thread { [weak self] in self?.burnGPU() }
            t.qualityOfService = .userInitiated
            t.start()
            threads.append(t)
        }
    }

    public func stop() {
        lock.lock()
        running = false
        kind = nil
        lock.unlock()
        threads = []
    }

    private func burnCPU() {
        var x = 1.000_1
        while isRunning {
            for i in 0..<2_000_000 { x = (x * 1.000_000_1 + Double(i & 7) * 1e-9).squareRoot() + 0.5 }
            LoadGenerator.sink(x)
        }
    }

    @inline(never) static func sink(_ value: Double) {
        if value.isNaN { print(value) }   // keeps the loop from being optimized away
    }

    private static let kernel = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void burn(device float *out [[buffer(0)]], uint id [[thread_position_in_grid]]) {
        float x = float(id) * 0.0001;
        for (int i = 0; i < 2048; i++) { x = sin(x) * cos(x) + 1.0001; }
        out[id] = x;
    }
    """

    private func burnGPU() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let library = try? device.makeLibrary(source: Self.kernel, options: nil),
              let function = library.makeFunction(name: "burn"),
              let pipeline = try? device.makeComputePipelineState(function: function),
              let queue = device.makeCommandQueue() else { return }
        let count = 1 << 20
        guard let buffer = device.makeBuffer(length: count * MemoryLayout<Float>.stride, options: .storageModePrivate) else { return }
        let group = MTLSize(width: min(pipeline.maxTotalThreadsPerThreadgroup, 256), height: 1, depth: 1)
        while isRunning {
            guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return }
            encoder.setComputePipelineState(pipeline)
            encoder.setBuffer(buffer, offset: 0, index: 0)
            encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: group)
            encoder.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
        }
    }

    deinit { stop() }
}
