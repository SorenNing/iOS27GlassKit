import Metal
import Foundation

final class I27TBTexturePool {

    private let device: MTLDevice
    private var availableTextures: [I27TBTextureDimensions: [MTLTexture]] = [:]
    private var insertionOrder: [I27TBTextureDimensions] = []
    private var totalPooledCount = 0
    private var totalPooledBytes = 0
    private let lock = NSLock()
    private let maxPooledPerDimension = 8
    private let maxTotalCount = 28
    private let maxTotalBytes = 12 * 1024 * 1024

    private static func estimatedBytes(width: Int, height: Int, mipmapped: Bool) -> Int {
        let base = max(width, 1) * max(height, 1) * 4
        return mipmapped ? (base * 4) / 3 : base
    }

    struct I27TBTextureDimensions: Hashable {
        let width: Int
        let height: Int
        let format: MTLPixelFormat
        let mipmapped: Bool
    }

    init(device: MTLDevice) {
        self.device = device
    }

    func checkout(width: Int, height: Int, format: MTLPixelFormat = .bgra8Unorm, mipmapped: Bool = false) -> MTLTexture? {
        lock.lock()
        defer { lock.unlock() }

        let dims = I27TBTextureDimensions(width: width, height: height, format: format, mipmapped: mipmapped)

        if var pooled = availableTextures[dims], !pooled.isEmpty {
            let texture = pooled.removeLast()
            totalPooledCount = max(0, totalPooledCount - 1)
            totalPooledBytes = max(0, totalPooledBytes - Self.estimatedBytes(width: dims.width, height: dims.height, mipmapped: dims.mipmapped))
            if pooled.isEmpty {
                availableTextures.removeValue(forKey: dims)
                insertionOrder.removeAll { $0 == dims }
            } else {
                availableTextures[dims] = pooled
            }
            return texture
        }

        return createTexture(dimensions: dims)
    }

    func checkin(_ texture: MTLTexture) {
        lock.lock()
        defer { lock.unlock() }

        let dims = I27TBTextureDimensions(
            width: texture.width,
            height: texture.height,
            format: texture.pixelFormat,
            mipmapped: texture.mipmapLevelCount > 1
        )

        let bytes = Self.estimatedBytes(width: dims.width, height: dims.height, mipmapped: dims.mipmapped)
        guard bytes <= maxTotalBytes, (availableTextures[dims]?.count ?? 0) < maxPooledPerDimension else {
            return
        }

        while (totalPooledCount >= maxTotalCount || totalPooledBytes + bytes > maxTotalBytes),
              let oldest = insertionOrder.first {
            if var bucket = availableTextures[oldest], !bucket.isEmpty {
                bucket.removeFirst()
                totalPooledCount = max(0, totalPooledCount - 1)
                totalPooledBytes = max(0, totalPooledBytes - Self.estimatedBytes(width: oldest.width, height: oldest.height, mipmapped: oldest.mipmapped))
                if bucket.isEmpty {
                    availableTextures.removeValue(forKey: oldest)
                    insertionOrder.removeFirst()
                } else {
                    availableTextures[oldest] = bucket
                }
            } else {
                availableTextures.removeValue(forKey: oldest)
                insertionOrder.removeFirst()
            }
        }

        if availableTextures[dims] == nil {
            insertionOrder.append(dims)
        }
        availableTextures[dims, default: []].append(texture)
        totalPooledCount += 1
        totalPooledBytes += bytes
    }

    func drain() {
        lock.lock()
        defer { lock.unlock() }
        availableTextures.removeAll()
        insertionOrder.removeAll()
        totalPooledCount = 0
        totalPooledBytes = 0
    }

    func trimExcess() {
        lock.lock()
        defer { lock.unlock() }

        for dims in Array(availableTextures.keys) {
            if let textures = availableTextures[dims], textures.count > 1 {
                let removed = textures.count - 1
                availableTextures[dims] = Array(textures.suffix(1))
                totalPooledCount = max(0, totalPooledCount - removed)
                totalPooledBytes = max(0, totalPooledBytes - removed * Self.estimatedBytes(width: dims.width, height: dims.height, mipmapped: dims.mipmapped))
            }
        }
    }

    private func createTexture(dimensions dims: I27TBTextureDimensions) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: dims.format,
            width: dims.width,
            height: dims.height,
            mipmapped: dims.mipmapped
        )

        descriptor.storageMode = .private
        descriptor.usage = dims.mipmapped ? [.renderTarget, .shaderRead, .pixelFormatView] : [.renderTarget, .shaderRead]

        return device.makeTexture(descriptor: descriptor)
    }

}
