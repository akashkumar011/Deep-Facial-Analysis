import AVFoundation
import UIKit

class CameraUtility {
    
    // MARK: - Camera Permission
    
    static func checkCameraPermission(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    completion(granted)
                }
            }
        case .denied, .restricted:
            completion(false)
        @unknown default:
            completion(false)
        }
    }
    
    // MARK: - Camera Configuration
    
    static func configureCameraForHighestQuality(device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            
            // Set highest frame rate available
            var bestFrameRateRange: AVFrameRateRange?
            var bestFrameRate: Float64 = 0
            
            for range in device.activeFormat.videoSupportedFrameRateRanges {
                if range.maxFrameRate > bestFrameRate {
                    bestFrameRate = range.maxFrameRate
                    bestFrameRateRange = range
                }
            }
            
            if let frameRateRange = bestFrameRateRange {
                device.activeVideoMinFrameDuration = frameRateRange.minFrameDuration
                device.activeVideoMaxFrameDuration = frameRateRange.minFrameDuration
            }
            
            // Set highest resolution available
            if device.position == .front && device.hasMediaType(.depthData) {
                // For TrueDepth camera, prioritize formats that support depth
                let depthFormats = device.formats.filter { format in
                    return format.supportedDepthDataFormats.count > 0
                }
                
                if let bestFormat = depthFormats.max(by: { first, second in
                    let firstDimensions = CMVideoFormatDescriptionGetDimensions(first.formatDescription)
                    let secondDimensions = CMVideoFormatDescriptionGetDimensions(second.formatDescription)
                    let firstPixels = firstDimensions.width * firstDimensions.height
                    let secondPixels = secondDimensions.width * secondDimensions.height
                    return firstPixels < secondPixels
                }) {
                    device.activeFormat = bestFormat
                }
            } else {
                // For regular camera, just find highest resolution
                if let bestFormat = device.formats.max(by: { first, second in
                    let firstDimensions = CMVideoFormatDescriptionGetDimensions(first.formatDescription)
                    let secondDimensions = CMVideoFormatDescriptionGetDimensions(second.formatDescription)
                    let firstPixels = firstDimensions.width * firstDimensions.height
                    let secondPixels = secondDimensions.width * secondDimensions.height
                    return firstPixels < secondPixels
                }) {
                    device.activeFormat = bestFormat
                }
            }
            
            // Enable video stabilization if available
            if device.activeFormat.isVideoStabilizationModeSupported(.auto) {
                device.activeVideoStabilizationMode = .auto
            }
            
            // Enable low light boost if available
            if device.isLowLightBoostSupported {
                device.automaticallyEnablesLowLightBoostWhenAvailable = true
            }
            
            device.unlockForConfiguration()
        } catch {
            print("Error configuring camera: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Device Discovery
    
    static func getTrueDepthCamera() -> AVCaptureDevice? {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTrueDepthCamera],
            mediaType: .video,
            position: .front
        )
        return discoverySession.devices.first
    }
    
    static func getBackCamera() -> AVCaptureDevice? {
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }
    
    static func getFrontCamera() -> AVCaptureDevice? {
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }
}