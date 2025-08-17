import UIKit
import AVFoundation
import Vision
import ARKit
import ObjectiveC

class FaceTracker: NSObject {
    
    // MARK: - Properties
    
    private let captureSession: AVCaptureSession
    private let cameraPosition: AVCaptureDevice.Position
    private var videoDataOutput: AVCaptureVideoDataOutput?
    private var faceDetectionRequest: VNDetectFaceLandmarksRequest?
    
    // Face tracking data
    private(set) var faceGeometry: ARFaceGeometry?
    private(set) var faceAnchor: ARFaceAnchor?
    private(set) var faceBounds: CGRect?
    private(set) var faceLandmarks: VNFaceLandmarks2D?
    
    // Current pixel buffer
    private(set) var currentPixelBuffer: CVPixelBuffer?
    
    // Delegate for callbacks
    weak var delegate: FaceTrackerDelegate?
    
    // MARK: - Initialization
    
    init(session: AVCaptureSession, position: AVCaptureDevice.Position) {
        self.captureSession = session
        self.cameraPosition = position
        super.init()
    }
    
    // MARK: - Camera Setup
    
    func setupCamera() {
        captureSession.beginConfiguration()
        
        // Add camera input
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: cameraPosition) else {
            print("Failed to get camera for position: \(cameraPosition)")
            captureSession.commitConfiguration()
            return
        }
        
        do {
            let cameraInput = try AVCaptureDeviceInput(device: camera)
            if captureSession.canAddInput(cameraInput) {
                captureSession.addInput(cameraInput)
            } else {
                print("Could not add camera input")
                captureSession.commitConfiguration()
                return
            }
        } catch {
            print("Error setting up camera input: \(error.localizedDescription)")
            captureSession.commitConfiguration()
            return
        }
        
        // Add video output
        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "videoQueue\(cameraPosition)"))
        videoOutput.alwaysDiscardsLateVideoFrames = true
        
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
            if let connection = videoOutput.connection(with: .video) {
                // Adjust video orientation based on camera position
                if cameraPosition == .front {
                    connection.videoOrientation = .portrait
                    connection.isVideoMirrored = true
                } else {
                    connection.videoOrientation = .portrait
                }
            }
            self.videoDataOutput = videoOutput
        } else {
            print("Could not add video output")
            captureSession.commitConfiguration()
            return
        }
        
        captureSession.commitConfiguration()
        
        // Setup face detection request
        setupFaceDetection()
    }
    
    private func setupFaceDetection() {
        faceDetectionRequest = VNDetectFaceLandmarksRequest { [weak self] request, error in
            if let error = error {
                print("Face detection error: \(error.localizedDescription)")
                return
            }
            
            guard let observations = request.results as? [VNFaceObservation], !observations.isEmpty else {
                // No faces detected
                return
            }
            
            // Process the first face detected
            if let faceObservation = observations.first {
                self?.processFaceObservation(faceObservation)
            }
        }
    }
    
    // MARK: - Face Processing
    
    private func processFaceObservation(_ observation: VNFaceObservation) {
        // Store face bounds and landmarks
        self.faceBounds = observation.boundingBox
        self.faceLandmarks = observation.landmarks
        
        // Notify delegate about new face data
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.faceTracker(self, didUpdateFace: observation)
        }
    }
    
    // For ARKit face tracking (TrueDepth camera only)
    func updateFaceAnchor(_ anchor: ARFaceAnchor) {
        self.faceAnchor = anchor
        self.faceGeometry = anchor.geometry
        
        // Notify delegate about new face anchor
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.faceTracker(self, didUpdateFaceAnchor: anchor)
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension FaceTracker: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        
        // Store the current pixel buffer
        self.currentPixelBuffer = pixelBuffer
        
        let imageRequestHandler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        
        do {
            if let request = faceDetectionRequest {
                try imageRequestHandler.perform([request])
                
                // Process face detection results
                if let results = request.results as? [VNFaceObservation], !results.isEmpty {
                    let faceObservation = results.first!
                    
                    // Add pixel buffer to observation for later use
                    let observation = VNFaceObservation(faceObservation)
                    observation.pixelBuffer = pixelBuffer
                    
                    // Notify delegate
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self else { return }
                        self.delegate?.faceTracker(self, didUpdateFace: observation)
                    }
                }
            }
        } catch {
            print("Failed to perform face detection: \(error.localizedDescription)")
        }
    }
}

// MARK: - FaceTrackerDelegate Protocol

protocol FaceTrackerDelegate: AnyObject {
    func faceTracker(_ tracker: FaceTracker, didUpdateFace observation: VNFaceObservation)
    func faceTracker(_ tracker: FaceTracker, didUpdateFaceAnchor anchor: ARFaceAnchor)
}

// MARK: - VNFaceObservation Extension

extension VNFaceObservation {
    // Add a property to store the pixel buffer
    private static var pixelBufferKey = "pixelBufferKey"
    
    var pixelBuffer: CVPixelBuffer? {
        get {
            return objc_getAssociatedObject(self, &VNFaceObservation.pixelBufferKey) as? CVPixelBuffer
        }
        set {
            objc_setAssociatedObject(self, &VNFaceObservation.pixelBufferKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}