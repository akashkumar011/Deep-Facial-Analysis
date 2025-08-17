import UIKit
import AVFoundation
import Metal
import MetalKit

class DeepfakeOutputView: UIView {
    
    // MARK: - Properties
    
    // Metal rendering properties
    private var metalDevice: MTLDevice?
    private var metalCommandQueue: MTLCommandQueue?
    private var metalLayer: CAMetalLayer?
    
    // Image display as fallback
    private let imageView = UIImageView()
    
    // Current rendering mode
    private var usesMetal = false
    
    // Display options
    var showFPSCounter = false
    var debugMode = false
    
    // MARK: - Initialization
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }
    
    private func setupView() {
        backgroundColor = .black
        layer.cornerRadius = 12
        clipsToBounds = true
        
        // Try to set up Metal rendering
        setupMetal()
        
        // Set up image view as fallback
        imageView.contentMode = .scaleAspectFill
        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(imageView)
        
        // Hide image view if Metal is available
        imageView.isHidden = usesMetal
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        metalLayer?.frame = bounds
        imageView.frame = bounds
    }
    
    // MARK: - Metal Setup
    
    private func setupMetal() {
        // Check if Metal is supported
        guard let device = MTLCreateSystemDefaultDevice() else {
            print("Metal is not supported on this device")
            usesMetal = false
            return
        }
        
        metalDevice = device
        metalCommandQueue = device.makeCommandQueue()
        
        // Set up Metal layer
        let metalLayer = CAMetalLayer()
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.frame = bounds
        layer.addSublayer(metalLayer)
        self.metalLayer = metalLayer
        
        usesMetal = true
    }
    
    // MARK: - Rendering Methods
    
    func displayPixelBuffer(_ pixelBuffer: CVPixelBuffer) {
        if usesMetal {
            renderWithMetal(pixelBuffer)
        } else {
            renderWithImageView(pixelBuffer)
        }
    }
    
    // Texture cache for efficient texture creation
    private static var textureCache: CVMetalTextureCache?
    private var frameCount = 0
    
    // Reusable command buffer for better performance
    private var reusableCommandBuffer: MTLCommandBuffer?
    
    private func renderWithMetal(_ pixelBuffer: CVPixelBuffer) {
        guard let device = metalDevice,
              let commandQueue = metalCommandQueue,
              let metalLayer = metalLayer else { return }
        
        // Initialize texture cache if needed
        if Self.textureCache == nil {
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &Self.textureCache)
        }
        
        // Get dimensions of the pixel buffer
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        
        // Create a Metal texture from the pixel buffer using texture cache (more efficient)
        var cvTexture: CVMetalTexture?
        let result = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            Self.textureCache!,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            width,
            height,
            0,
            &cvTexture
        )
        
        // Check if texture creation was successful
        guard result == kCVReturnSuccess, let cvTexture = cvTexture else {
            print("Failed to create Metal texture from pixel buffer")
            return
        }
        
        // Get Metal texture from CV texture
        guard let metalTexture = CVMetalTextureGetTexture(cvTexture) else {
            print("Failed to get Metal texture from CVMetalTexture")
            return
        }
        
        // Create a drawable and render to it
        guard let drawable = metalLayer.nextDrawable() else {
            print("Failed to get next drawable")
            return
        }
        
        // Create command buffer - reuse if possible for better performance
        let commandBuffer: MTLCommandBuffer
        if let reusable = reusableCommandBuffer, !reusable.status.contains(.completed) {
            // Wait for previous command buffer to complete if it's still in progress
            reusable.waitUntilCompleted()
        }
        
        // Create a new command buffer
        guard let newCommandBuffer = commandQueue.makeCommandBuffer() else {
            print("Failed to create command buffer")
            return
        }
        commandBuffer = newCommandBuffer
        reusableCommandBuffer = commandBuffer
        
        // Create blit encoder to copy texture to drawable
        guard let blitEncoder = commandBuffer.makeBlitCommandEncoder() else {
            print("Failed to create blit encoder")
            return
        }
        
        // Pre-calculate aspect ratio for better performance
        let viewAspect = Float(bounds.width / bounds.height)
        let imageAspect = Float(width) / Float(height)
        
        // Use integer math for better performance
        let drawableWidth = Int(drawable.texture.width)
        let drawableHeight = Int(drawable.texture.height)
        var destWidth = drawableWidth
        var destHeight = drawableHeight
        var destX = 0
        var destY = 0
        
        // Optimize aspect ratio calculation
        if imageAspect > viewAspect {
            // Image is wider than view
            destHeight = Int(Float(destWidth) / imageAspect)
            destY = (drawableHeight - destHeight) / 2
        } else {
            // Image is taller than view
            destWidth = Int(Float(destHeight) * imageAspect)
            destX = (drawableWidth - destWidth) / 2
        }
        
        // Copy texture to drawable with aspect ratio preservation
        blitEncoder.copy(
            from: metalTexture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: drawable.texture,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: destX, y: destY, z: 0)
        )
        blitEncoder.endEncoding()
        
        // Add completion handler to track performance
        if debugMode {
            commandBuffer.addCompletedHandler { [weak self] _ in
                let renderTime = commandBuffer.gpuEndTime - commandBuffer.gpuStartTime
                print("Metal render time: \(renderTime * 1000) ms")
            }
        }
        
        // Present drawable and commit command buffer
        commandBuffer.present(drawable)
        commandBuffer.commit()
        
        // Flush texture cache periodically to prevent memory buildup
        frameCount += 1
        if frameCount % 60 == 0 {
            CVMetalTextureCacheFlush(Self.textureCache!, 0)
        }
    }
    
    // Frame counter for texture cache management
    private var frameCount: Int = 0
    
    private func renderWithImageView(_ pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()
        
        if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
            let image = UIImage(cgImage: cgImage)
            DispatchQueue.main.async { [weak self] in
                self?.imageView.image = image
            }
        }
    }
}