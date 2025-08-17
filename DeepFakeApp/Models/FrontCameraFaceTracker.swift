import UIKit
import AVFoundation
import Vision
import ARKit

class FrontCameraFaceTracker: NSObject, ARSessionDelegate {
    
    // MARK: - Properties
    
    // AR Session for face tracking
    private let arSession = ARSession()
    
    // Face tracking configuration
    private let faceTrackingConfiguration = ARFaceTrackingConfiguration()
    
    // Latest face anchor
    private(set) var currentFaceAnchor: ARFaceAnchor?
    
    // Face tracking state
    private(set) var isFaceTracking = false
    
    // Delegate
    weak var delegate: FrontCameraFaceTrackerDelegate?
    
    // MARK: - Initialization
    
    override init() {
        super.init()
        setupARSession()
    }
    
    // MARK: - Setup
    
    private func setupARSession() {
        // Set delegate
        arSession.delegate = self
        
        // Configure face tracking
        if ARFaceTrackingConfiguration.isSupported {
            // Configure world tracking to use the front camera
            faceTrackingConfiguration.isLightEstimationEnabled = true
            
            // Enable face tracking features
            if #available(iOS 13.0, *) {
                faceTrackingConfiguration.maximumNumberOfTrackedFaces = 1
            }
            
            // Set video format
            faceTrackingConfiguration.videoFormat = selectBestVideoFormat()
        } else {
            print("Face tracking is not supported on this device")
        }
    }
    
    private func selectBestVideoFormat() -> ARVideoFormat {
        // Get all available video formats
        let availableFormats = ARFaceTrackingConfiguration.supportedVideoFormats
        
        // Select the format with the highest resolution
        return availableFormats.max { format1, format2 in
            let resolution1 = format1.imageResolution
            let resolution2 = format2.imageResolution
            return resolution1.width * resolution1.height < resolution2.width * resolution2.height
        } ?? availableFormats.first!
    }
    
    // MARK: - Control Methods
    
    func startTracking() {
        if ARFaceTrackingConfiguration.isSupported {
            arSession.run(faceTrackingConfiguration, options: [.resetTracking, .removeExistingAnchors])
        } else {
            delegate?.frontCameraFaceTracker(self, didFailWithError: FrontCameraError.faceTrackingNotSupported)
        }
    }
    
    func pauseTracking() {
        arSession.pause()
    }
    
    // MARK: - ARSessionDelegate Methods
    
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        // Filter for face anchors
        let faceAnchors = anchors.compactMap { $0 as? ARFaceAnchor }
        
        if let faceAnchor = faceAnchors.first {
            // Update current face anchor
            currentFaceAnchor = faceAnchor
            isFaceTracking = true
            
            // Notify delegate
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.frontCameraFaceTracker(self, didUpdateFaceAnchor: faceAnchor)
            }
        } else if isFaceTracking {
            // Face was tracking but now lost
            isFaceTracking = false
            currentFaceAnchor = nil
            
            // Notify delegate
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.frontCameraFaceTrackerDidLoseFace(self)
            }
        }
    }
    
    func session(_ session: ARSession, didFailWithError error: Error) {
        // Handle session failures
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.frontCameraFaceTracker(self, didFailWithError: error)
        }
    }
    
    func sessionWasInterrupted(_ session: ARSession) {
        // Handle session interruption
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.frontCameraFaceTrackerWasInterrupted(self)
        }
    }
    
    func sessionInterruptionEnded(_ session: ARSession) {
        // Handle end of interruption
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.frontCameraFaceTrackerInterruptionEnded(self)
        }
    }
    
    // MARK: - Helper Methods
    
    func getBlendShapes() -> [ARFaceAnchor.BlendShapeLocation: Float]? {
        return currentFaceAnchor?.blendShapes
    }
    
    func getFaceGeometry() -> ARFaceGeometry? {
        return currentFaceAnchor?.geometry
    }
}

// MARK: - FrontCameraFaceTrackerDelegate Protocol

protocol FrontCameraFaceTrackerDelegate: AnyObject {
    func frontCameraFaceTracker(_ tracker: FrontCameraFaceTracker, didUpdateFaceAnchor anchor: ARFaceAnchor)
    func frontCameraFaceTrackerDidLoseFace(_ tracker: FrontCameraFaceTracker)
    func frontCameraFaceTracker(_ tracker: FrontCameraFaceTracker, didFailWithError error: Error)
    func frontCameraFaceTrackerWasInterrupted(_ tracker: FrontCameraFaceTracker)
    func frontCameraFaceTrackerInterruptionEnded(_ tracker: FrontCameraFaceTracker)
}

// MARK: - FrontCameraError Enum

enum FrontCameraError: Error {
    case faceTrackingNotSupported
    
    var localizedDescription: String {
        switch self {
        case .faceTrackingNotSupported:
            return "Face tracking is not supported on this device. TrueDepth camera is required."
        }
    }
}