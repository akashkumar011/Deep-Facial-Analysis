import UIKit
import Vision
import AVFoundation

class BackCameraFaceAnalyzer: NSObject {
    
    // MARK: - Properties
    
    // Face detection request
    private let faceDetectionRequest = VNDetectFaceRectanglesRequest()
    
    // Face landmarks request
    private let faceLandmarksRequest = VNDetectFaceLandmarksRequest()
    
    // Face attributes request
    private let faceAttributesRequest = VNDetectFaceRectanglesRequest()
    
    // Processing queue
    private let processingQueue = DispatchQueue(label: "com.deepfakeapp.backCameraProcessingQueue", qos: .userInteractive)
    
    // Latest face data
    private(set) var latestFaceObservation: VNFaceObservation?
    private(set) var latestFaceLandmarks: VNFaceLandmarks2D?
    private(set) var faceDetected = false
    
    // Face feature extraction
    private(set) var faceFeatures = FaceFeatures()
    
    // Delegate
    weak var delegate: BackCameraFaceAnalyzerDelegate?
    
    // MARK: - Initialization
    
    override init() {
        super.init()
        setupVisionRequests()
    }
    
    // MARK: - Setup
    
    private func setupVisionRequests() {
        // Configure face detection request
        faceDetectionRequest.revision = VNDetectFaceRectanglesRequestRevision1
        
        // Configure face landmarks request
        faceLandmarksRequest.revision = VNDetectFaceLandmarksRequestRevision3
        
        // Configure face attributes request (for additional attributes like age, gender, etc.)
        if #available(iOS 15.0, *) {
            faceAttributesRequest.revision = VNDetectFaceRectanglesRequestRevision3
        } else {
            faceAttributesRequest.revision = VNDetectFaceRectanglesRequestRevision2
        }
    }
    
    // MARK: - Face Analysis
    
    func analyzeFrame(_ pixelBuffer: CVPixelBuffer) {
        let imageRequestHandler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        
        processingQueue.async { [weak self] in
            guard let self = self else { return }
            
            // Perform face detection
            do {
                try imageRequestHandler.perform([self.faceDetectionRequest])
                
                if let results = self.faceDetectionRequest.results as? [VNFaceObservation], !results.isEmpty {
                    // Face detected, now get landmarks
                    self.faceDetected = true
                    self.latestFaceObservation = results.first
                    
                    // Perform landmarks detection
                    self.faceLandmarksRequest.inputFaceObservations = [results.first!]
                    try imageRequestHandler.perform([self.faceLandmarksRequest])
                    
                    if let landmarkResults = self.faceLandmarksRequest.results as? [VNFaceObservation], !landmarkResults.isEmpty {
                        self.latestFaceLandmarks = landmarkResults.first?.landmarks
                        
                        // Extract facial features
                        self.extractFacialFeatures(from: landmarkResults.first!)
                        
                        // Notify delegate on main thread
                        DispatchQueue.main.async {
                            self.delegate?.backCameraFaceAnalyzer(self, didDetectFace: results.first!, withLandmarks: self.latestFaceLandmarks!)
                        }
                    }
                } else {
                    // No face detected
                    self.faceDetected = false
                    self.latestFaceObservation = nil
                    self.latestFaceLandmarks = nil
                    
                    // Notify delegate on main thread
                    DispatchQueue.main.async {
                        self.delegate?.backCameraFaceAnalyzerDidLoseFace(self)
                    }
                }
            } catch {
                print("Error analyzing face: \(error.localizedDescription)")
            }
        }
    }
    
    // MARK: - Feature Extraction
    
    private func extractFacialFeatures(from faceObservation: VNFaceObservation) {
        guard let landmarks = faceObservation.landmarks else { return }
        
        // Extract key facial features
        let features = FaceFeatures()
        
        // Extract eye features
        if let leftEye = landmarks.leftEye {            
            features.leftEyeCenter = averagePoint(from: leftEye.normalizedPoints)
            features.leftEyeOpenness = calculateEyeOpenness(leftEye.normalizedPoints)
        }
        
        if let rightEye = landmarks.rightEye {
            features.rightEyeCenter = averagePoint(from: rightEye.normalizedPoints)
            features.rightEyeOpenness = calculateEyeOpenness(rightEye.normalizedPoints)
        }
        
        // Extract mouth features
        if let outerLips = landmarks.outerLips {
            features.mouthCenter = averagePoint(from: outerLips.normalizedPoints)
            features.mouthWidth = calculateMouthWidth(outerLips.normalizedPoints)
            features.mouthHeight = calculateMouthHeight(outerLips.normalizedPoints)
        }
        
        // Extract nose features
        if let nose = landmarks.nose {
            features.noseCenter = averagePoint(from: nose.normalizedPoints)
        }
        
        // Extract eyebrow features
        if let leftEyebrow = landmarks.leftEyebrow {
            features.leftEyebrowCenter = averagePoint(from: leftEyebrow.normalizedPoints)
        }
        
        if let rightEyebrow = landmarks.rightEyebrow {
            features.rightEyebrowCenter = averagePoint(from: rightEyebrow.normalizedPoints)
        }
        
        // Calculate face orientation
        if let faceAngle = faceObservation.roll?.doubleValue {
            features.faceAngle = faceAngle
        }
        
        // Store the extracted features
        self.faceFeatures = features
    }
    
    // MARK: - Helper Methods
    
    private func averagePoint(from points: [CGPoint]) -> CGPoint {
        let sum = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / CGFloat(points.count), y: sum.y / CGFloat(points.count))
    }
    
    private func calculateEyeOpenness(_ points: [CGPoint]) -> CGFloat {
        // Simplified calculation - in a real app, this would be more sophisticated
        guard points.count >= 6 else { return 0 }
        
        // Find top and bottom points of eye
        let sortedByY = points.sorted { $0.y < $1.y }
        let topPoint = sortedByY.last!
        let bottomPoint = sortedByY.first!
        
        return topPoint.y - bottomPoint.y
    }
    
    private func calculateMouthWidth(_ points: [CGPoint]) -> CGFloat {
        // Find leftmost and rightmost points
        let sortedByX = points.sorted { $0.x < $1.x }
        let leftPoint = sortedByX.first!
        let rightPoint = sortedByX.last!
        
        return rightPoint.x - leftPoint.x
    }
    
    private func calculateMouthHeight(_ points: [CGPoint]) -> CGFloat {
        // Find top and bottom points
        let sortedByY = points.sorted { $0.y < $1.y }
        let topPoint = sortedByY.last!
        let bottomPoint = sortedByY.first!
        
        return topPoint.y - bottomPoint.y
    }
}

// MARK: - FaceFeatures Structure

struct FaceFeatures {
    // Eye features
    var leftEyeCenter: CGPoint = .zero
    var rightEyeCenter: CGPoint = .zero
    var leftEyeOpenness: CGFloat = 0
    var rightEyeOpenness: CGFloat = 0
    
    // Mouth features
    var mouthCenter: CGPoint = .zero
    var mouthWidth: CGFloat = 0
    var mouthHeight: CGFloat = 0
    
    // Nose features
    var noseCenter: CGPoint = .zero
    
    // Eyebrow features
    var leftEyebrowCenter: CGPoint = .zero
    var rightEyebrowCenter: CGPoint = .zero
    
    // Face orientation
    var faceAngle: Double = 0
}

// MARK: - BackCameraFaceAnalyzerDelegate Protocol

protocol BackCameraFaceAnalyzerDelegate: AnyObject {
    func backCameraFaceAnalyzer(_ analyzer: BackCameraFaceAnalyzer, didDetectFace face: VNFaceObservation, withLandmarks landmarks: VNFaceLandmarks2D)
    func backCameraFaceAnalyzerDidLoseFace(_ analyzer: BackCameraFaceAnalyzer)
}