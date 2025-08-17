import UIKit
import AVFoundation
import Vision
import ARKit

// MARK: - Enums

enum RenderingQuality: Int {
    case low = 0
    case medium = 1
    case high = 2
    
    var scale: CGFloat {
        switch self {
        case .low: return 0.5
        case .medium: return 1.0
        case .high: return 1.5
        }
    }
    
    var frameRate: Int {
        switch self {
        case .low: return 15
        case .medium: return 30
        case .high: return 60
        }
    }
}

enum DevicePerformanceTier {
    case low      // Older devices (iPhone X and below)
    case medium   // Mid-range devices (iPhone 11, XR, XS)
    case high     // High-end devices (iPhone 12 Pro and above)
    
    // Default frame rate based on device tier
    var recommendedFrameRate: Int {
        switch self {
        case .low: return 24
        case .medium: return 30
        case .high: return 60
        }
    }
    
    // Default quality settings based on device tier
    var recommendedRenderingQuality: RenderingQuality {
        switch self {
        case .low: return .low
        case .medium: return .medium
        case .high: return .high
        }
    }
    
    // Determine current device performance tier
    static var current: DevicePerformanceTier {
        // Get device model identifier
        var systemInfo = utsname()
        uname(&systemInfo)
        let modelCode = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                ptr in String(validatingUTF8: ptr)
            }
        }
        
        // Check for simulator
        if let modelCode = modelCode, modelCode.contains("iPhone") {
            // Extract model number
            let modelNumber = modelCode.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            
            if let modelInt = Int(modelNumber) {
                // iPhone 12 series and newer (model numbers 13 and above)
                if modelInt >= 13 {
                    return .high
                }
                // iPhone 11, XR, XS (model numbers 11, 12)
                else if modelInt >= 11 {
                    return .medium
                }
            }
        }
        
        // Default to low tier for older devices or if detection fails
        return .low
    }
}

class DeepfakeProcessor: NSObject {
    
    // MARK: - Properties
    
    // Output video writer
    private var videoWriter: AVAssetWriter?
    private var videoWriterInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    
    // Processing queue
    private let processingQueue = DispatchQueue(label: "com.deepfakeapp.processingQueue", qos: .userInteractive)
    private let renderingQueue = DispatchQueue(label: "com.deepfakeapp.renderingQueue", qos: .userInteractive)
    
    // Face data
    private var sourceFaceObservation: VNFaceObservation?
    private var targetFaceAnchor: ARFaceAnchor?
    
    // Output view
    weak var outputView: UIView?
    
    // Delegate
    weak var delegate: DeepfakeProcessorDelegate?
    
    // Processing state
    private(set) var isProcessing = false
    
    // Current frame
    private var currentFrame: CVPixelBuffer?
    
    // Quality settings
    private var renderingQuality: RenderingQuality = .medium
    private var showFPSCounter = false
    private var debugMode = false
    
    // Performance optimization
    private var frameRateThrottling = true
    private var targetFrameRate: Int = 30
    private var lastFrameTime: CFTimeInterval = 0
    private var frameInterval: CFTimeInterval = 1.0 / 30.0
    private var pixelBufferPool: CVPixelBufferPool?
    
    // FPS tracking
    private var frameCount = 0
    private var lastFPSUpdateTime = CACurrentMediaTime()
    private var currentFPS: Double = 0
    
    // Device capability detection
    private let devicePerformanceTier: DevicePerformanceTier = DevicePerformanceTier.current
    
    // MARK: - Initialization
    
    override init() {
        super.init()
        applyDeviceSpecificOptimizations()
    }
    
    private func applyDeviceSpecificOptimizations() {
        // Apply device-specific settings
        targetFrameRate = devicePerformanceTier.recommendedFrameRate
        frameInterval = 1.0 / Double(targetFrameRate)
        renderingQuality = devicePerformanceTier.recommendedRenderingQuality
        
        // Create pixel buffer pool for faster rendering
        createPixelBufferPool()
    }
    
    private func createPixelBufferPool() {
        // Calculate dimensions based on quality setting
        let qualityScale = renderingQuality.scale
        let width = Int(1080 * qualityScale)
        let height = Int(1920 * qualityScale)
        
        // Create pixel buffer pool attributes
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        
        // Create pixel buffer pool
        var pixelBufferPool: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pixelBufferPool)
        if status == kCVReturnSuccess {
            self.pixelBufferPool = pixelBufferPool
        } else {
            print("Failed to create pixel buffer pool: \(status)")
        }
    }
    
    // MARK: - Public Methods
    
    /// Captures the current frame as a UIImage
    /// - Parameter completion: Callback with the captured image or nil if capture failed
    func captureCurrentFrame(completion: @escaping (UIImage?) -> Void) {
        guard let pixelBuffer = currentFrame else {
            completion(nil)
            return
        }
        
        // Convert pixel buffer to UIImage
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()
        
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            completion(nil)
            return
        }
        
        let image = UIImage(cgImage: cgImage)
        completion(image)
    }
    
    /// Sets the rendering quality
    /// - Parameter quality: The desired rendering quality
    func setRenderingQuality(_ quality: RenderingQuality) {
        self.renderingQuality = quality
        
        // Recreate pixel buffer pool with new quality settings
        createPixelBufferPool()
    }
    
    /// Sets the rendering quality from a raw value
    /// - Parameter rawValue: The raw value of the rendering quality
    func setRenderingQuality(_ rawValue: Int) {
        let quality: RenderingQuality
        switch rawValue {
        case 0: quality = .low
        case 1: quality = .medium
        case 2: quality = .high
        default: quality = .medium
        }
        
        self.renderingQuality = quality
        
        // Recreate pixel buffer pool with new quality settings
        createPixelBufferPool()
    }
    
    /// Enables or disables frame rate throttling
    /// - Parameter enabled: Whether to enable frame rate throttling
    func setFrameRateThrottling(enabled: Bool) {
        frameRateThrottling = enabled
    }
    
    /// Sets the target frame rate for throttling
    /// - Parameter fps: Target frames per second
    func setTargetFrameRate(_ fps: Int) {
        targetFrameRate = max(15, min(60, fps)) // Clamp between 15-60 FPS
        frameInterval = 1.0 / Double(targetFrameRate)
    }
    
    /// Sets the face tracking quality
    /// - Parameter rawValue: The raw value of the face tracking quality (0=low, 1=medium, 2=high)
    func setFaceTrackingQuality(_ rawValue: Int) {
        // Adjust face tracking parameters based on quality
        switch rawValue {
        case 0: // Low
            // Lower precision, higher performance
            print("Face tracking quality set to low")
        case 1: // Medium
            // Balanced precision and performance
            print("Face tracking quality set to medium")
        case 2: // High
            // Higher precision, lower performance
            print("Face tracking quality set to high")
        default:
            break
        }
    }
    
    /// Toggles between front and back camera as primary source
    func togglePrimaryCamera() {
        // Implementation would depend on the specific camera setup
        print("Toggling primary camera")
    }
    
    /// Toggles the FPS counter visibility
    /// - Parameter show: Whether to show the FPS counter
    func setShowFPSCounter(_ show: Bool) {
        self.showFPSCounter = show
    }
    
    /// Toggles debug mode
    /// - Parameter enabled: Whether to enable debug mode
    func setDebugMode(_ enabled: Bool) {
        self.debugMode = enabled
    }
    
    // MARK: - Processing Methods
    
    func startProcessing() {
        guard !isProcessing else { return }
        isProcessing = true
        
        // Setup video writer for recording if needed
        setupVideoWriter()
        
        delegate?.deepfakeProcessorDidStartProcessing(self)
    }
    
    func stopProcessing() {
        guard isProcessing else { return }
        isProcessing = false
        
        // Finalize video recording if needed
        finalizeVideoWriter()
        
        delegate?.deepfakeProcessorDidStopProcessing(self)
    }
    
    // Update source face (from back camera)
    func updateSourceFace(_ observation: VNFaceObservation) {
        self.sourceFaceObservation = observation
        processFrameIfReady()
    }
    
    // Update target face (from front camera with depth)
    func updateTargetFace(_ anchor: ARFaceAnchor) {
        self.targetFaceAnchor = anchor
        processFrameIfReady()
    }
    
    // Process frame when both source and target faces are available
    private func processFrameIfReady() {
        guard isProcessing, let sourceFace = sourceFaceObservation, let targetFace = targetFaceAnchor else { return }
        
        // Apply frame rate throttling if enabled
        if frameRateThrottling {
            let currentTime = CACurrentMediaTime()
            let elapsedTime = currentTime - lastFrameTime
            
            // Skip this frame if we're processing frames too quickly
            if elapsedTime < frameInterval {
                return
            }
            
            // Update last frame time
            lastFrameTime = currentTime
        }
        
        // Start performance measurement
        let startTime = CACurrentMediaTime()
        
        // Use dedicated rendering queue for better performance
        renderingQueue.async { [weak self] in
            guard let self = self else { return }
            
            // Process the frame
            self.createDeepfakeFrame(sourceFace: sourceFace, targetFace: targetFace)
            
            // Calculate and log processing time
            let processingTime = CACurrentMediaTime() - startTime
            
            // Only print in debug mode to reduce overhead
            if self.debugMode {
                print("Deepfake frame processing time: \(processingTime * 1000) ms")
            }
            
            // Update FPS counter
            self.updateFPSCounter()
        }
    }
    
    // Update FPS counter
    private func updateFPSCounter() {
        frameCount += 1
        
        let currentTime = CACurrentMediaTime()
        let elapsed = currentTime - lastFPSUpdateTime
        
        // Update FPS calculation approximately once per second
        if elapsed >= 1.0 {
            currentFPS = Double(frameCount) / elapsed
            frameCount = 0
            lastFPSUpdateTime = currentTime
            
            // Notify delegate on main thread
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.deepfakeProcessorDidUpdateFPS(self, fps: self.currentFPS)
            }
        }
    }
    
    // MARK: - Deepfake Generation
    
    private func createDeepfakeFrame(sourceFace: VNFaceObservation, targetFace: ARFaceAnchor) {
        // 1. Extract facial landmarks from source face
        guard let landmarks = sourceFace.landmarks else { return }
        
        // 2. Map source face landmarks to target face geometry
        let mappedFace = mapFacialFeatures(sourceLandmarks: landmarks, targetGeometry: targetFace.geometry)
        
        // 3. Generate output frame
        if let outputFrame = renderDeepfakeFrame(mappedFace: mappedFace) {
            // Store current frame for capture
            self.currentFrame = outputFrame
            
            // 4. Display the frame
            displayFrame(outputFrame)
            
            // 5. Write frame to video if recording
            writeFrameToVideo(outputFrame)
        }
    }
    
    // Map facial features from source to target
    private func mapFacialFeatures(sourceLandmarks: VNFaceLandmarks2D, targetGeometry: ARFaceGeometry) -> FaceMappingResult {
        // Extract key points from source face
        let sourceEyes = extractEyePoints(from: sourceLandmarks)
        let sourceNose = extractNosePoints(from: sourceLandmarks)
        let sourceMouth = extractMouthPoints(from: sourceLandmarks)
        let sourceJaw = extractJawPoints(from: sourceLandmarks)
        
        // Calculate transformations based on source landmarks and target geometry
        let eyeTransform = calculateEyeTransform(sourcePoints: sourceEyes, targetGeometry: targetGeometry)
        let noseTransform = calculateNoseTransform(sourcePoints: sourceNose, targetGeometry: targetGeometry)
        let mouthTransform = calculateMouthTransform(sourcePoints: sourceMouth, targetGeometry: targetGeometry)
        let jawTransform = calculateJawTransform(sourcePoints: sourceJaw, targetGeometry: targetGeometry)
        
        // Create custom blend shapes based on source face expressions
        let customBlendShapes = createCustomBlendShapes(from: sourceLandmarks, baseBlendShapes: targetGeometry.blendShapes)
        
        let mappingResult = FaceMappingResult(
            eyeTransform: eyeTransform,
            noseTransform: noseTransform,
            mouthTransform: mouthTransform,
            jawTransform: jawTransform,
            blendShapes: customBlendShapes
        )
        
        return mappingResult
    }
    
    // Extract eye points from landmarks
    private func extractEyePoints(from landmarks: VNFaceLandmarks2D) -> [CGPoint] {
        var points: [CGPoint] = []
        
        if let leftEye = landmarks.leftEye?.normalizedPoints {
            points.append(contentsOf: leftEye.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        }
        
        if let rightEye = landmarks.rightEye?.normalizedPoints {
            points.append(contentsOf: rightEye.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        }
        
        return points
    }
    
    // Extract nose points from landmarks
    private func extractNosePoints(from landmarks: VNFaceLandmarks2D) -> [CGPoint] {
        guard let nose = landmarks.nose?.normalizedPoints else { return [] }
        return nose.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
    }
    
    // Extract mouth points from landmarks
    private func extractMouthPoints(from landmarks: VNFaceLandmarks2D) -> [CGPoint] {
        var points: [CGPoint] = []
        
        if let outerLips = landmarks.outerLips?.normalizedPoints {
            points.append(contentsOf: outerLips.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        }
        
        if let innerLips = landmarks.innerLips?.normalizedPoints {
            points.append(contentsOf: innerLips.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        }
        
        return points
    }
    
    // Extract jaw points from landmarks
    private func extractJawPoints(from landmarks: VNFaceLandmarks2D) -> [CGPoint] {
        guard let faceContour = landmarks.faceContour?.normalizedPoints else { return [] }
        return faceContour.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
    }
    
    // Calculate eye transform
    private func calculateEyeTransform(sourcePoints: [CGPoint], targetGeometry: ARFaceGeometry) -> simd_float4x4 {
        guard !sourcePoints.isEmpty else { return simd_float4x4.identity }
        
        // Get eye vertices from target geometry
        let leftEyeIndices = [1204, 1206, 1208, 1210, 1212] // Example indices for left eye vertices
        let rightEyeIndices = [1214, 1216, 1218, 1220, 1222] // Example indices for right eye vertices
        
        // Calculate centroid of source points
        let sourceCentroid = sourcePoints.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        let sourceCenter = CGPoint(x: sourceCentroid.x / CGFloat(sourcePoints.count), 
                                  y: sourceCentroid.y / CGFloat(sourcePoints.count))
        
        // Calculate centroid of target eye vertices
        var targetCentroid = simd_float3(0, 0, 0)
        let eyeIndices = leftEyeIndices + rightEyeIndices
        
        for index in eyeIndices where index < targetGeometry.vertices.count {
            targetCentroid += targetGeometry.vertices[index]
        }
        
        targetCentroid /= Float(eyeIndices.count)
        
        // Create translation matrix to align centroids
        let translation = simd_float4x4(translation: targetCentroid)
        
        // Calculate scale factor based on eye width
        let sourceWidth = sourcePoints.map { $0.x }.max()! - sourcePoints.map { $0.x }.min()!
        
        // Get width of target eyes in 3D space
        var minX: Float = .greatestFiniteMagnitude
        var maxX: Float = -.greatestFiniteMagnitude
        
        for index in eyeIndices where index < targetGeometry.vertices.count {
            let vertex = targetGeometry.vertices[index]
            minX = min(minX, vertex.x)
            maxX = max(maxX, vertex.x)
        }
        
        let targetWidth = maxX - minX
        let scale = Float(sourceWidth) / targetWidth
        
        // Create scale matrix
        let scaleMatrix = simd_float4x4(scale: simd_float3(scale, scale, scale))
        
        // Combine transformations: first scale, then translate
        return matrix_multiply(translation, scaleMatrix)
    }
    
    // Calculate nose transform
    private func calculateNoseTransform(sourcePoints: [CGPoint], targetGeometry: ARFaceGeometry) -> simd_float4x4 {
        guard !sourcePoints.isEmpty else { return simd_float4x4.identity }
        
        // Get nose vertices from target geometry
        let noseIndices = [985, 986, 987, 988, 989, 990, 991, 992] // Example indices for nose vertices
        
        // Calculate centroid of source points
        let sourceCentroid = sourcePoints.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        let sourceCenter = CGPoint(x: sourceCentroid.x / CGFloat(sourcePoints.count), 
                                  y: sourceCentroid.y / CGFloat(sourcePoints.count))
        
        // Calculate centroid of target nose vertices
        var targetCentroid = simd_float3(0, 0, 0)
        
        for index in noseIndices where index < targetGeometry.vertices.count {
            targetCentroid += targetGeometry.vertices[index]
        }
        
        targetCentroid /= Float(noseIndices.count)
        
        // Create translation matrix to align centroids
        let translation = simd_float4x4(translation: targetCentroid)
        
        // Calculate scale factor based on nose height
        let sourceHeight = sourcePoints.map { $0.y }.max()! - sourcePoints.map { $0.y }.min()!
        
        // Get height of target nose in 3D space
        var minY: Float = .greatestFiniteMagnitude
        var maxY: Float = -.greatestFiniteMagnitude
        
        for index in noseIndices where index < targetGeometry.vertices.count {
            let vertex = targetGeometry.vertices[index]
            minY = min(minY, vertex.y)
            maxY = max(maxY, vertex.y)
        }
        
        let targetHeight = maxY - minY
        let scale = Float(sourceHeight) / targetHeight
        
        // Create scale matrix
        let scaleMatrix = simd_float4x4(scale: simd_float3(scale, scale, scale))
        
        // Combine transformations: first scale, then translate
        return matrix_multiply(translation, scaleMatrix)
    }
    
    // Calculate mouth transform
    private func calculateMouthTransform(sourcePoints: [CGPoint], targetGeometry: ARFaceGeometry) -> simd_float4x4 {
        guard !sourcePoints.isEmpty else { return simd_float4x4.identity }
        
        // Get mouth vertices from target geometry
        let mouthIndices = [800, 801, 802, 803, 804, 805, 806, 807, 808, 809, 810] // Example indices for mouth vertices
        
        // Calculate centroid of source points
        let sourceCentroid = sourcePoints.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        let sourceCenter = CGPoint(x: sourceCentroid.x / CGFloat(sourcePoints.count), 
                                  y: sourceCentroid.y / CGFloat(sourcePoints.count))
        
        // Calculate centroid of target mouth vertices
        var targetCentroid = simd_float3(0, 0, 0)
        
        for index in mouthIndices where index < targetGeometry.vertices.count {
            targetCentroid += targetGeometry.vertices[index]
        }
        
        targetCentroid /= Float(mouthIndices.count)
        
        // Create translation matrix to align centroids
        let translation = simd_float4x4(translation: targetCentroid)
        
        // Calculate scale factors based on mouth width and height
        let sourceWidth = sourcePoints.map { $0.x }.max()! - sourcePoints.map { $0.x }.min()!
        let sourceHeight = sourcePoints.map { $0.y }.max()! - sourcePoints.map { $0.y }.min()!
        
        // Get dimensions of target mouth in 3D space
        var minX: Float = .greatestFiniteMagnitude
        var maxX: Float = -.greatestFiniteMagnitude
        var minY: Float = .greatestFiniteMagnitude
        var maxY: Float = -.greatestFiniteMagnitude
        
        for index in mouthIndices where index < targetGeometry.vertices.count {
            let vertex = targetGeometry.vertices[index]
            minX = min(minX, vertex.x)
            maxX = max(maxX, vertex.x)
            minY = min(minY, vertex.y)
            maxY = max(maxY, vertex.y)
        }
        
        let targetWidth = maxX - minX
        let targetHeight = maxY - minY
        
        // Calculate average scale to maintain aspect ratio
        let scaleX = Float(sourceWidth) / targetWidth
        let scaleY = Float(sourceHeight) / targetHeight
        let avgScale = (scaleX + scaleY) / 2.0
        
        // Create scale matrix
        let scaleMatrix = simd_float4x4(scale: simd_float3(avgScale, avgScale, avgScale))
        
        // Combine transformations: first scale, then translate
        return matrix_multiply(translation, scaleMatrix)
    }
    
    // Calculate jaw transform
    private func calculateJawTransform(sourcePoints: [CGPoint], targetGeometry: ARFaceGeometry) -> simd_float4x4 {
        guard !sourcePoints.isEmpty else { return simd_float4x4.identity }
        
        // Get jaw vertices from target geometry
        let jawIndices = [32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45] // Example indices for jaw vertices
        
        // Calculate centroid of source points
        let sourceCentroid = sourcePoints.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        let sourceCenter = CGPoint(x: sourceCentroid.x / CGFloat(sourcePoints.count), 
                                  y: sourceCentroid.y / CGFloat(sourcePoints.count))
        
        // Calculate centroid of target jaw vertices
        var targetCentroid = simd_float3(0, 0, 0)
        
        for index in jawIndices where index < targetGeometry.vertices.count {
            targetCentroid += targetGeometry.vertices[index]
        }
        
        targetCentroid /= Float(jawIndices.count)
        
        // Create translation matrix to align centroids
        let translation = simd_float4x4(translation: targetCentroid)
        
        // Calculate scale factor based on jaw width
        let sourceWidth = sourcePoints.map { $0.x }.max()! - sourcePoints.map { $0.x }.min()!
        
        // Get width of target jaw in 3D space
        var minX: Float = .greatestFiniteMagnitude
        var maxX: Float = -.greatestFiniteMagnitude
        
        for index in jawIndices where index < targetGeometry.vertices.count {
            let vertex = targetGeometry.vertices[index]
            minX = min(minX, vertex.x)
            maxX = max(maxX, vertex.x)
        }
        
        let targetWidth = maxX - minX
        let scale = Float(sourceWidth) / targetWidth
        
        // Create scale matrix
        let scaleMatrix = simd_float4x4(scale: simd_float3(scale, scale, scale))
        
        // Combine transformations: first scale, then translate
        return matrix_multiply(translation, scaleMatrix)
    }
    
    // Create custom blend shapes based on source face
    private func createCustomBlendShapes(from landmarks: VNFaceLandmarks2D, baseBlendShapes: [ARFaceAnchor.BlendShapeLocation: Float]) -> [ARFaceAnchor.BlendShapeLocation: Float] {
        var customBlendShapes = baseBlendShapes
        
        // Analyze source landmarks to determine expressions
        // For example, detect if mouth is open, eyes are closed, etc.
        if let innerLips = landmarks.innerLips?.normalizedPoints, let outerLips = landmarks.outerLips?.normalizedPoints {
            // Calculate mouth openness from source face
            let mouthOpenness = calculateMouthOpenness(innerLips: innerLips, outerLips: outerLips)
            customBlendShapes[.jawOpen] = mouthOpenness
        }
        
        if let leftEye = landmarks.leftEye?.normalizedPoints, let rightEye = landmarks.rightEye?.normalizedPoints {
            // Calculate eye blink from source face
            let leftBlink = calculateEyeOpenness(eyePoints: leftEye)
            let rightBlink = calculateEyeOpenness(eyePoints: rightEye)
            
            customBlendShapes[.eyeBlinkLeft] = 1.0 - leftBlink
            customBlendShapes[.eyeBlinkRight] = 1.0 - rightBlink
        }
        
        return customBlendShapes
    }
    
    // Calculate mouth openness from lip points
    private func calculateMouthOpenness(innerLips: [CGPoint], outerLips: [CGPoint]) -> Float {
        // Find top and bottom points of inner lips
        let topInnerY = innerLips.min { $0.y < $1.y }?.y ?? 0
        let bottomInnerY = innerLips.max { $0.y < $1.y }?.y ?? 0
        
        // Calculate vertical distance
        let distance = bottomInnerY - topInnerY
        
        // Normalize to 0-1 range (0 = closed, 1 = fully open)
        // In a real implementation, this would be calibrated based on face size
        return Float(min(max(distance * 5.0, 0.0), 1.0))
    }
    
    // Calculate eye openness from eye points
    private func calculateEyeOpenness(eyePoints: [CGPoint]) -> Float {
        // Find top and bottom points of eye
        let topY = eyePoints.min { $0.y < $1.y }?.y ?? 0
        let bottomY = eyePoints.max { $0.y < $1.y }?.y ?? 0
        
        // Calculate vertical distance
        let distance = bottomY - topY
        
        // Normalize to 0-1 range (0 = closed, 1 = fully open)
        return Float(min(max(distance * 10.0, 0.0), 1.0))
    }
    
    // Render the deepfake frame
    private func renderDeepfakeFrame(mappedFace: FaceMappingResult) -> CVPixelBuffer? {
        // In a real implementation, this would use Metal or SceneKit to render a 3D face
        // with the mapped facial features from source face applied to target geometry
        
        // Apply rendering quality settings
        let qualityScale = renderingQuality.scale
        
        // For this prototype, we'll create a visualization of the face mapping
        let baseWidth = 1080
        let baseHeight = 1920
        
        // Adjust dimensions based on quality setting
        let width = Int(CGFloat(baseWidth) * qualityScale)
        let height = Int(CGFloat(baseHeight) * qualityScale)
        
        // Try to get a pixel buffer from the pool for better performance
        var pixelBuffer: CVPixelBuffer?
        
        if let pool = pixelBufferPool {
            // Use the pixel buffer pool (much faster than creating new buffers)
            let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
            
            if status != kCVReturnSuccess {
                // If pool allocation fails, fall back to creating a new buffer
                print("Failed to allocate pixel buffer from pool: \(status)")
                pixelBuffer = nil
            }
        }
        
        // Fall back to creating a new pixel buffer if pool is not available or allocation failed
        if pixelBuffer == nil {
            let attributes: [String: Any] = [
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
            
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                attributes as CFDictionary,
                &pixelBuffer
            )
            
            if status != kCVReturnSuccess {
                print("Failed to create pixel buffer: \(status)")
                return nil
            }
        }
        
        guard let buffer = pixelBuffer else {
            print("Failed to obtain pixel buffer")
            return nil
        }
        
        CVPixelBufferLockBaseAddress(buffer, [])
        let baseAddress = CVPixelBufferGetBaseAddress(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        
        // Create a CGContext to draw into the pixel buffer
        let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        
        guard let context = context else {
            CVPixelBufferUnlockBaseAddress(buffer, [])
            return nil
        }
        
        // Fill background with gradient
        let gradientColors = [UIColor(red: 0.1, green: 0.1, blue: 0.2, alpha: 1.0).cgColor,
                             UIColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0).cgColor]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let gradient = CGGradient(colorsSpace: colorSpace, colors: gradientColors as CFArray, locations: [0.0, 1.0])!
        
        context.drawLinearGradient(gradient,
                                  start: CGPoint(x: 0, y: 0),
                                  end: CGPoint(x: 0, y: height),
                                  options: [])
        
        // Center the drawing in the frame
        context.translateBy(x: CGFloat(width) / 2.0, y: CGFloat(height) / 2.0)
        
        // Draw face outline using jaw transform
        context.saveGState()
        let jawTransform = mappedFace.jawTransform
        let jawTranslation = simd_float3(jawTransform.columns.3.x, jawTransform.columns.3.y, jawTransform.columns.3.z)
        context.translateBy(x: CGFloat(jawTranslation.x), y: CGFloat(jawTranslation.y))
        drawFaceOutline(in: context, width: width, height: height, mappedFace: mappedFace)
        context.restoreGState()
        
        // Draw eyes using eye transform
        context.saveGState()
        let eyeTransform = mappedFace.eyeTransform
        let eyeTranslation = simd_float3(eyeTransform.columns.3.x, eyeTransform.columns.3.y, eyeTransform.columns.3.z)
        context.translateBy(x: CGFloat(eyeTranslation.x), y: CGFloat(eyeTranslation.y))
        drawEyes(in: context, width: width, height: height, mappedFace: mappedFace)
        context.restoreGState()
        
        // Draw mouth using mouth transform
        context.saveGState()
        let mouthTransform = mappedFace.mouthTransform
        let mouthTranslation = simd_float3(mouthTransform.columns.3.x, mouthTransform.columns.3.y, mouthTransform.columns.3.z)
        context.translateBy(x: CGFloat(mouthTranslation.x), y: CGFloat(mouthTranslation.y))
        drawMouth(in: context, width: width, height: height, mappedFace: mappedFace)
        context.restoreGState()
        
        // Draw nose using nose transform
        context.saveGState()
        let noseTransform = mappedFace.noseTransform
        let noseTranslation = simd_float3(noseTransform.columns.3.x, noseTransform.columns.3.y, noseTransform.columns.3.z)
        context.translateBy(x: CGFloat(noseTranslation.x), y: CGFloat(noseTranslation.y))
        drawNose(in: context, width: width, height: height, mappedFace: mappedFace)
        context.restoreGState()
        
        // Add text overlay with blend shape values and transformation info
        drawBlendShapeValues(in: context, width: width, height: height, blendShapes: mappedFace.blendShapes)
        
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }
    
    // Draw face outline
    private func drawFaceOutline(in context: CGContext, width: Int, height: Int, mappedFace: FaceMappingResult) {
        // Use jaw transform to position and scale the face outline
        let jawTransform = mappedFace.jawTransform
        
        // Extract scale from transform matrix
        let scaleX = simd_length(jawTransform.columns.0.xyz)
        
        // Calculate face size based on transform scale
        let faceSize = CGFloat(scaleX) * CGFloat(width/4)
        
        // Create face oval
        let faceRect = CGRect(x: -faceSize/2, y: -faceSize/2, width: faceSize, height: faceSize * 1.3)
        
        // Apply jaw transform effects
        context.saveGState()
        
        // Set appearance
        context.setStrokeColor(UIColor.white.cgColor)
        context.setLineWidth(5.0)
        context.strokeEllipse(in: faceRect)
        
        // Draw jaw line with more detail
        context.setStrokeColor(UIColor(white: 0.9, alpha: 0.8).cgColor)
        context.setLineWidth(3.0)
        
        // Draw a more detailed jaw curve
        context.beginPath()
        context.move(to: CGPoint(x: -faceSize/2.5, y: faceSize/4))
        context.addCurve(to: CGPoint(x: faceSize/2.5, y: faceSize/4),
                        control1: CGPoint(x: -faceSize/3, y: faceSize/2),
                        control2: CGPoint(x: faceSize/3, y: faceSize/2))
        context.strokePath()
        
        context.restoreGState()
    }
    
    // Draw eyes
    private func drawEyes(in context: CGContext, width: Int, height: Int, mappedFace: FaceMappingResult) {
        // Use eye transform to position and scale the eyes
        let eyeTransform = mappedFace.eyeTransform
        
        // Extract scale from transform matrix
        let scaleX = simd_length(eyeTransform.columns.0.xyz)
        
        // Get eye blink values from blend shapes
        let leftBlink = mappedFace.blendShapes[.eyeBlinkLeft] ?? 0.0
        let rightBlink = mappedFace.blendShapes[.eyeBlinkRight] ?? 0.0
        
        // Calculate eye openness (inverse of blink)
        let leftEyeOpenness = 1.0 - leftBlink
        let rightEyeOpenness = 1.0 - rightBlink
        
        // Calculate eye size based on transform scale
        let baseEyeSize = CGFloat(scaleX) * CGFloat(width/16)
        
        // Save graphics state before drawing eyes
        context.saveGState()
        
        // Draw left eye
        let leftEyeCenter = CGPoint(x: -baseEyeSize * 2, y: -baseEyeSize * 1.5)
        let leftEyeWidth = baseEyeSize
        let leftEyeHeight = baseEyeSize * CGFloat(leftEyeOpenness)
        
        let leftEyeRect = CGRect(
            x: leftEyeCenter.x - leftEyeWidth/2,
            y: leftEyeCenter.y - leftEyeHeight/2,
            width: leftEyeWidth,
            height: leftEyeHeight
        )
        
        // Draw right eye
        let rightEyeCenter = CGPoint(x: baseEyeSize * 2, y: -baseEyeSize * 1.5)
        let rightEyeWidth = baseEyeSize
        let rightEyeHeight = baseEyeSize * CGFloat(rightEyeOpenness)
        
        let rightEyeRect = CGRect(
            x: rightEyeCenter.x - rightEyeWidth/2,
            y: rightEyeCenter.y - rightEyeHeight/2,
            width: rightEyeWidth,
            height: rightEyeHeight
        )
        
        // Draw eye whites
        context.setFillColor(UIColor.white.cgColor)
        context.fillEllipse(in: leftEyeRect)
        context.fillEllipse(in: rightEyeRect)
        
        // Draw eye outlines
        context.setStrokeColor(UIColor(white: 0.7, alpha: 0.8).cgColor)
        context.setLineWidth(1.5)
        context.strokeEllipse(in: leftEyeRect.insetBy(dx: -1, dy: -1))
        context.strokeEllipse(in: rightEyeRect.insetBy(dx: -1, dy: -1))
        
        // Draw pupils with eye movement based on lookAt blend shapes
        let lookLeft = mappedFace.blendShapes[.eyeLookInLeft] ?? 0.0
        let lookRight = mappedFace.blendShapes[.eyeLookOutLeft] ?? 0.0
        let lookUp = mappedFace.blendShapes[.eyeLookUpLeft] ?? 0.0
        let lookDown = mappedFace.blendShapes[.eyeLookDownLeft] ?? 0.0
        
        // Calculate pupil offset based on look direction
        let horizontalOffset = (CGFloat(lookRight) - CGFloat(lookLeft)) * leftEyeWidth * 0.3
        let verticalOffset = (CGFloat(lookDown) - CGFloat(lookUp)) * leftEyeHeight * 0.3
        
        // Calculate pupil size
        let pupilSize = baseEyeSize * 0.4
        
        // Left pupil
        let leftPupilRect = CGRect(
            x: leftEyeCenter.x - pupilSize/2 + horizontalOffset,
            y: leftEyeCenter.y - pupilSize/2 + verticalOffset,
            width: pupilSize,
            height: pupilSize
        )
        
        // Right pupil
        let rightPupilRect = CGRect(
            x: rightEyeCenter.x - pupilSize/2 + horizontalOffset,
            y: rightEyeCenter.y - pupilSize/2 + verticalOffset,
            width: pupilSize,
            height: pupilSize
        )
        
        context.setFillColor(UIColor.black.cgColor)
        context.fillEllipse(in: leftPupilRect)
        context.fillEllipse(in: rightPupilRect)
        
        // Add catchlights (reflections) to make eyes more realistic
        context.setFillColor(UIColor.white.cgColor)
        
        let leftCatchlightRect = CGRect(
            x: leftPupilRect.minX + leftPupilRect.width * 0.6,
            y: leftPupilRect.minY + leftPupilRect.height * 0.3,
            width: leftPupilRect.width * 0.3,
            height: leftPupilRect.height * 0.3
        )
        
        let rightCatchlightRect = CGRect(
            x: rightPupilRect.minX + rightPupilRect.width * 0.6,
            y: rightPupilRect.minY + rightPupilRect.height * 0.3,
            width: rightPupilRect.width * 0.3,
            height: rightPupilRect.height * 0.3
        )
        
        context.fillEllipse(in: leftCatchlightRect)
        context.fillEllipse(in: rightCatchlightRect)
        
        context.restoreGState()
    }
    
    // Draw mouth
    private func drawMouth(in context: CGContext, width: Int, height: Int, mappedFace: FaceMappingResult) {
        // Use mouth transform to position and scale the mouth
        let mouthTransform = mappedFace.mouthTransform
        
        // Extract scale from transform matrix
        let scaleX = simd_length(mouthTransform.columns.0.xyz)
        
        // Get mouth-related blend shapes
        let jawOpen = mappedFace.blendShapes[.jawOpen] ?? 0.0
        let mouthClose = mappedFace.blendShapes[.mouthClose] ?? 0.0
        let mouthPucker = mappedFace.blendShapes[.mouthPucker] ?? 0.0
        let mouthSmileLeft = mappedFace.blendShapes[.mouthSmileLeft] ?? 0.0
        let mouthSmileRight = mappedFace.blendShapes[.mouthSmileRight] ?? 0.0
        let mouthFrownLeft = mappedFace.blendShapes[.mouthFrownLeft] ?? 0.0
        let mouthFrownRight = mappedFace.blendShapes[.mouthFrownRight] ?? 0.0
        
        // Calculate mouth openness (jaw open minus mouth close)
        let mouthOpenness = jawOpen - mouthClose
        
        // Calculate smile factor (average of left and right smile)
        let smileFactor = (mouthSmileLeft + mouthSmileRight) / 2.0
        
        // Calculate frown factor (average of left and right frown)
        let frownFactor = (mouthFrownLeft + mouthFrownRight) / 2.0
        
        // Calculate mouth width based on pucker (inverse relationship)
        let puckerFactor = 1.0 - mouthPucker
        
        // Save graphics state before drawing mouth
        context.saveGState()
        
        // Calculate mouth size based on transform scale
        let baseMouthWidth = CGFloat(scaleX) * CGFloat(width/6) * CGFloat(puckerFactor)
        let baseMouthHeight = CGFloat(scaleX) * CGFloat(width/12) * CGFloat(1.0 + mouthOpenness * 2.0)
        
        // Calculate mouth curvature based on smile/frown
        let mouthCurvature = CGFloat(smileFactor - frownFactor) * baseMouthHeight
        
        // Draw lips outline
        let mouthPath = UIBezierPath()
        
        // Top lip
        mouthPath.move(to: CGPoint(x: -baseMouthWidth/2, y: -mouthCurvature/2))
        mouthPath.addQuadCurve(
            to: CGPoint(x: baseMouthWidth/2, y: -mouthCurvature/2),
            controlPoint: CGPoint(x: 0, y: -mouthCurvature/2 - baseMouthHeight/4)
        )
        
        // Bottom lip
        mouthPath.addQuadCurve(
            to: CGPoint(x: -baseMouthWidth/2, y: -mouthCurvature/2),
            controlPoint: CGPoint(x: 0, y: -mouthCurvature/2 + baseMouthHeight * CGFloat(mouthOpenness))
        )
        
        // Set lip color based on blend shapes
        let lipColor = UIColor(red: 0.8, green: 0.2, blue: 0.3, alpha: 0.8)
        context.setFillColor(lipColor.cgColor)
        context.setStrokeColor(UIColor(red: 0.6, green: 0.1, blue: 0.2, alpha: 0.9).cgColor)
        context.setLineWidth(1.0)
        
        // Fill and stroke the mouth path
        context.addPath(mouthPath.cgPath)
        context.drawPath(using: .fillStroke)
        
        // If mouth is open enough, draw inner mouth
        if mouthOpenness > 0.2 {
            let innerMouthRect = CGRect(
                x: -baseMouthWidth/3,
                y: -mouthCurvature/2 + baseMouthHeight/8,
                width: baseMouthWidth*2/3,
                height: baseMouthHeight * CGFloat(mouthOpenness) * 0.8
            )
            
            context.setFillColor(UIColor(red: 0.6, green: 0.1, blue: 0.2, alpha: 0.7).cgColor)
            context.fillEllipse(in: innerMouthRect)
        }
        
        context.restoreGState()
    }
    
    // Draw nose
    private func drawNose(in context: CGContext, width: Int, height: Int, mappedFace: FaceMappingResult) {
        // Use nose transform to position and scale the nose
        let noseTransform = mappedFace.noseTransform
        
        // Extract scale from transform matrix
        let scaleX = simd_length(noseTransform.columns.0.xyz)
        
        // Save graphics state before drawing nose
        context.saveGState()
        
        // Calculate nose size based on transform scale
        let baseNoseWidth = CGFloat(scaleX) * CGFloat(width/12)
        let baseNoseHeight = CGFloat(scaleX) * CGFloat(width/10)
        
        // Create nose path
        let nosePath = UIBezierPath()
        
        // Nose bridge
        nosePath.move(to: CGPoint(x: 0, y: -baseNoseHeight * 0.8))
        nosePath.addLine(to: CGPoint(x: 0, y: 0))
        
        // Nose base
        nosePath.addQuadCurve(
            to: CGPoint(x: -baseNoseWidth/2, y: baseNoseHeight/4),
            controlPoint: CGPoint(x: -baseNoseWidth/4, y: 0)
        )
        
        nosePath.move(to: CGPoint(x: 0, y: 0))
        nosePath.addQuadCurve(
            to: CGPoint(x: baseNoseWidth/2, y: baseNoseHeight/4),
            controlPoint: CGPoint(x: baseNoseWidth/4, y: 0)
        )
        
        // Nose tip
        let noseOvalRect = CGRect(
            x: -baseNoseWidth/3,
            y: -baseNoseHeight/8,
            width: baseNoseWidth*2/3,
            height: baseNoseHeight/3
        )
        
        // Set nose colors
        let noseColor = UIColor(red: 0.9, green: 0.7, blue: 0.6, alpha: 0.7)
        context.setStrokeColor(UIColor(red: 0.8, green: 0.6, blue: 0.5, alpha: 0.8).cgColor)
        context.setFillColor(noseColor.cgColor)
        context.setLineWidth(1.5)
        
        // Draw nose outline
        context.addPath(nosePath.cgPath)
        context.strokePath()
        
        // Draw nose tip
        context.fillEllipse(in: noseOvalRect)
        
        // Add nostril details
        let leftNostrilRect = CGRect(
            x: -baseNoseWidth/3,
            y: baseNoseHeight/8,
            width: baseNoseWidth/5,
            height: baseNoseHeight/8
        )
        
        let rightNostrilRect = CGRect(
            x: baseNoseWidth/3 - baseNoseWidth/5,
            y: baseNoseHeight/8,
            width: baseNoseWidth/5,
            height: baseNoseHeight/8
        )
        
        context.setFillColor(UIColor(red: 0.4, green: 0.3, blue: 0.3, alpha: 0.6).cgColor)
        context.fillEllipse(in: leftNostrilRect)
        context.fillEllipse(in: rightNostrilRect)
        
        context.restoreGState()
    }
    
    // Draw blend shape values as text overlay
    private func drawBlendShapeValues(in context: CGContext, width: Int, height: Int, blendShapes: [ARFaceAnchor.BlendShapeLocation: Float]) {
        // Only show debug information when debug mode is enabled
        guard debugMode else { return }
        
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 24),
            .foregroundColor: UIColor.white.cgColor
        ]
        
        // Get key blend shape values
        let jawOpen = blendShapes[.jawOpen] ?? 0.0
        let leftBlink = blendShapes[.eyeBlinkLeft] ?? 0.0
        let rightBlink = blendShapes[.eyeBlinkRight] ?? 0.0
        let mouthSmile = blendShapes[.mouthSmileLeft] ?? 0.0
        let mouthPucker = blendShapes[.mouthPucker] ?? 0.0
        
        // Create debug text with more information
        let text = "Jaw: \(String(format: "%.2f", jawOpen)) | Blink L/R: \(String(format: "%.2f", leftBlink))/\(String(format: "%.2f", rightBlink)) | Smile: \(String(format: "%.2f", mouthSmile)) | Pucker: \(String(format: "%.2f", mouthPucker))"
        
        let attributedString = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
        let line = CTLineCreateWithAttributedString(attributedString!)
        
        context.textPosition = CGPoint(x: 20, y: height - 50)
        CTLineDraw(line, context)
    }
    
    // Display the frame on the output view
    private func displayFrame(_ pixelBuffer: CVPixelBuffer) {
        // Prepare any CPU-bound work off the main thread
        if let outputView = self.outputView as? UIImageView {
            // For UIImageView, prepare the image off the main thread
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let context = CIContext(options: [.priorityRequestLow: true])
            
            if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
                let image = UIImage(cgImage: cgImage)
                
                // Only dispatch to main thread for the final UI update
                DispatchQueue.main.async {
                    outputView.image = image
                }
            }
            return
        }
        
        // For DeepfakeOutputView, dispatch to main thread for Metal rendering
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            if let outputView = self.outputView as? DeepfakeOutputView {
                // Update view properties
                outputView.showFPSCounter = self.showFPSCounter
                outputView.debugMode = self.debugMode
                
                // Use the specialized DeepfakeOutputView to render the frame
                outputView.displayPixelBuffer(pixelBuffer)
                
                // Add FPS counter and debug info if enabled
                if self.showFPSCounter || self.debugMode {
                    self.updateOverlayInfo(on: outputView)
                }
            }
            
            // Track frame rate
            self.frameCount += 1
            
            // Calculate and log FPS every 30 frames
            if self.frameCount % 30 == 0 {
                let currentTime = CACurrentMediaTime()
                let elapsed = currentTime - self.lastFPSUpdate
                let fps = 30.0 / elapsed
                self.currentFPS = fps
                print("Deepfake rendering FPS: \(fps)")
                self.lastFPSUpdate = currentTime
                
                // Notify delegate about FPS update
                self.delegate?.deepfakeProcessor(self, didUpdateFPS: fps)
            }
        }
    }
    
    // Update overlay information (FPS counter, debug info)
    private func updateOverlayInfo(on view: UIView) {
        // Remove any existing overlay labels
        view.subviews.forEach { subview in
            if subview.tag == 999 { // Tag for overlay labels
                subview.removeFromSuperview()
            }
        }
        
        if self.showFPSCounter {
            let fpsLabel = UILabel()
            fpsLabel.tag = 999
            fpsLabel.text = String(format: "FPS: %.1f", self.currentFPS)
            fpsLabel.textColor = UIColor.green
            fpsLabel.font = UIFont.systemFont(ofSize: 14, weight: .bold)
            fpsLabel.backgroundColor = UIColor(white: 0, alpha: 0.5)
            fpsLabel.layer.cornerRadius = 4
            fpsLabel.layer.masksToBounds = true
            fpsLabel.sizeToFit()
            fpsLabel.frame = CGRect(x: 10, y: 10, width: fpsLabel.frame.width + 10, height: fpsLabel.frame.height + 5)
            view.addSubview(fpsLabel)
        }
        
        if self.debugMode {
            let qualityLabel = UILabel()
            qualityLabel.tag = 999
            qualityLabel.text = "Quality: \(self.renderingQuality)"
            qualityLabel.textColor = UIColor.yellow
            qualityLabel.font = UIFont.systemFont(ofSize: 14, weight: .bold)
            qualityLabel.backgroundColor = UIColor(white: 0, alpha: 0.5)
            qualityLabel.layer.cornerRadius = 4
            qualityLabel.layer.masksToBounds = true
            qualityLabel.sizeToFit()
            qualityLabel.frame = CGRect(x: 10, y: 40, width: qualityLabel.frame.width + 10, height: qualityLabel.frame.height + 5)
            view.addSubview(qualityLabel)
            
            // Add more debug info as needed
        }
    }
    
    // Frame rate tracking properties
    private var frameCount: Int = 0
    private var lastFPSUpdate: CFTimeInterval = CACurrentMediaTime()
    
    // MARK: - Video Recording
    
    private func setupVideoWriter() {
        let outputURL = getOutputFileURL()
        
        do {
            videoWriter = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
            
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 1080,
                AVVideoHeightKey: 1920
            ]
            
            videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            videoWriterInput?.expectsMediaDataInRealTime = true
            
            let sourcePixelBufferAttributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 1080,
                kCVPixelBufferHeightKey as String: 1920
            ]
            
            pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: videoWriterInput!,
                sourcePixelBufferAttributes: sourcePixelBufferAttributes
            )
            
            if let videoWriter = videoWriter, videoWriter.canAdd(videoWriterInput!) {
                videoWriter.add(videoWriterInput!)
                videoWriter.startWriting()
                videoWriter.startSession(atSourceTime: CMTime.zero)
            }
        } catch {
            print("Error setting up video writer: \(error.localizedDescription)")
        }
    }
    
    private func writeFrameToVideo(_ pixelBuffer: CVPixelBuffer) {
        guard let videoWriterInput = videoWriterInput, let pixelBufferAdaptor = pixelBufferAdaptor, videoWriterInput.isReadyForMoreMediaData else { return }
        
        // In a real implementation, we would track the presentation time
        // For simplicity, we'll use a static time increment
        let frameTime = CMTimeMake(value: Int64(pixelBufferAdaptor.assetWriterInput.mediaTimeScale), timescale: pixelBufferAdaptor.assetWriterInput.mediaTimeScale)
        
        pixelBufferAdaptor.append(pixelBuffer, withPresentationTime: frameTime)
    }
    
    private func finalizeVideoWriter() {
        videoWriterInput?.markAsFinished()
        videoWriter?.finishWriting { [weak self] in
            self?.videoWriter = nil
            self?.videoWriterInput = nil
            self?.pixelBufferAdaptor = nil
        }
    }
    
    private func getOutputFileURL() -> URL {
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0] as NSString
        let outputPath = documentsPath.appendingPathComponent("deepfake_\(Date().timeIntervalSince1970).mp4")
        let outputURL = URL(fileURLWithPath: outputPath)
        
        // Remove any existing file
        try? FileManager.default.removeItem(at: outputURL)
        
        return outputURL
    }
}

// MARK: - Supporting Types

struct FaceMappingResult {
    let eyeTransform: simd_float4x4
    let noseTransform: simd_float4x4
    let mouthTransform: simd_float4x4
    let jawTransform: simd_float4x4
    let blendShapes: [ARFaceAnchor.BlendShapeLocation: Float]
}

// MARK: - Matrix Extensions

extension simd_float4x4 {
    init(translation: simd_float3) {
        self = matrix_identity_float4x4
        columns.3.x = translation.x
        columns.3.y = translation.y
        columns.3.z = translation.z
    }
    
    init(scale: simd_float3) {
        self = matrix_identity_float4x4
        columns.0.x = scale.x
        columns.1.y = scale.y
        columns.2.z = scale.z
    }
    
    static var identity: simd_float4x4 {
        return matrix_identity_float4x4
    }
}

// MARK: - DeepfakeProcessorDelegate Protocol

protocol DeepfakeProcessorDelegate: AnyObject {
    func deepfakeProcessorDidStartProcessing(_ processor: DeepfakeProcessor)
    func deepfakeProcessorDidStopProcessing(_ processor: DeepfakeProcessor)
    func deepfakeProcessor(_ processor: DeepfakeProcessor, didUpdateFPS fps: Double)
}