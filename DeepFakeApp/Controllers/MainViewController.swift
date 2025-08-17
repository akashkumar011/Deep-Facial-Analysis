import UIKit
import AVFoundation
import Vision
import ARKit

class MainViewController: UIViewController, BackCameraFaceAnalyzerDelegate, FrontCameraFaceTrackerDelegate, DeepfakeProcessorDelegate {
    
    // MARK: - Properties
    
    // Camera views
    private let frontCameraView = UIView()
    private let backCameraView = UIView()
    private let outputView = UIView()
    
    // Camera capture sessions
    private let frontCameraSession = AVCaptureSession()
    private let backCameraSession = AVCaptureSession()
    
    // Camera layers
    private var frontCameraLayer: AVCaptureVideoPreviewLayer?
    private var backCameraLayer: AVCaptureVideoPreviewLayer?
    
    // Face tracking
    private var frontFaceTracker: FaceTracker?
    private var backFaceTracker: FaceTracker?
    private var backCameraAnalyzer: BackCameraFaceAnalyzer?
    private var frontCameraFaceTracker: FrontCameraFaceTracker?
    
    // Deepfake processor
    private var deepfakeProcessor: DeepfakeProcessor?
    
    // UI elements
    private let startButton = UIButton(type: .system)
    private let statusLabel = UILabel()
    private let controlsContainerView = UIView()
    private let settingsButton = UIButton(type: .system)
    private let switchCameraButton = UIButton(type: .system)
    private let captureButton = UIButton(type: .system)
    private let qualitySegmentedControl = UISegmentedControl(items: ["Low", "Medium", "High"])
    
    // Settings panel
    private let settingsPanel = UIView()
    private let settingsPanelVisible = false
    private var settingsPanelBottomConstraint: NSLayoutConstraint?
    
    // MARK: - Lifecycle Methods
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        checkCameraPermissions()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        frontCameraLayer?.frame = frontCameraView.bounds
        backCameraLayer?.frame = backCameraView.bounds
    }
    
    // MARK: - Setup Methods
    
    private func setupUI() {
        view.backgroundColor = .black
        title = "DeepFake Face"
        
        // Configure camera views with improved styling
        [frontCameraView, backCameraView].forEach {
            $0.backgroundColor = .darkGray
            $0.layer.cornerRadius = 12
            $0.clipsToBounds = true
            $0.layer.borderWidth = 2
            $0.layer.borderColor = UIColor.darkGray.cgColor
            $0.translatesAutoresizingMaskIntoConstraints = false
            
            // Add camera labels
            let label = UILabel()
            label.text = $0 == frontCameraView ? "Front" : "Back"
            label.textColor = .white
            label.backgroundColor = UIColor(white: 0, alpha: 0.5)
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: 12, weight: .medium)
            label.translatesAutoresizingMaskIntoConstraints = false
            $0.addSubview(label)
            
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: $0.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: $0.trailingAnchor),
                label.bottomAnchor.constraint(equalTo: $0.bottomAnchor),
                label.heightAnchor.constraint(equalToConstant: 24)
            ])
            
            view.addSubview($0)
        }
    
        // Configure output view as DeepfakeOutputView with improved styling
        let deepfakeOutputView = DeepfakeOutputView(frame: .zero)
        deepfakeOutputView.backgroundColor = .black
        deepfakeOutputView.layer.cornerRadius = 12
        deepfakeOutputView.clipsToBounds = true
        deepfakeOutputView.layer.borderWidth = 2
        deepfakeOutputView.layer.borderColor = UIColor.systemBlue.cgColor
        deepfakeOutputView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(deepfakeOutputView)
        outputView = deepfakeOutputView
        
        // Add output label
        let outputLabel = UILabel()
        outputLabel.text = "Deepfake Output"
        outputLabel.textColor = .white
        outputLabel.backgroundColor = UIColor(white: 0, alpha: 0.5)
        outputLabel.textAlignment = .center
        outputLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        outputLabel.translatesAutoresizingMaskIntoConstraints = false
        outputView.addSubview(outputLabel)
        
        NSLayoutConstraint.activate([
            outputLabel.leadingAnchor.constraint(equalTo: outputView.leadingAnchor),
            outputLabel.trailingAnchor.constraint(equalTo: outputView.trailingAnchor),
            outputLabel.bottomAnchor.constraint(equalTo: outputView.bottomAnchor),
            outputLabel.heightAnchor.constraint(equalToConstant: 24)
        ])
        
        // Configure controls container
        controlsContainerView.backgroundColor = UIColor(white: 0.1, alpha: 0.8)
        controlsContainerView.layer.cornerRadius = 12
        controlsContainerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controlsContainerView)
        
        // Configure status label with improved styling
        statusLabel.text = "Ready to start"
        statusLabel.textColor = .white
        statusLabel.textAlignment = .center
        statusLabel.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        controlsContainerView.addSubview(statusLabel)
        
        // Configure start button with improved styling
        startButton.setTitle("Start", for: .normal)
        startButton.backgroundColor = .systemBlue
        startButton.setTitleColor(.white, for: .normal)
        startButton.layer.cornerRadius = 25
        startButton.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        startButton.addTarget(self, action: #selector(startButtonTapped), for: .touchUpInside)
        startButton.translatesAutoresizingMaskIntoConstraints = false
        controlsContainerView.addSubview(startButton)
        
        // Configure capture button
        captureButton.setImage(UIImage(systemName: "camera.circle.fill"), for: .normal)
        captureButton.tintColor = .white
        captureButton.backgroundColor = .systemRed
        captureButton.layer.cornerRadius = 25
        captureButton.addTarget(self, action: #selector(captureButtonTapped), for: .touchUpInside)
        captureButton.translatesAutoresizingMaskIntoConstraints = false
        controlsContainerView.addSubview(captureButton)
        
        // Configure switch camera button
        switchCameraButton.setImage(UIImage(systemName: "arrow.triangle.2.circlepath.camera"), for: .normal)
        switchCameraButton.tintColor = .white
        switchCameraButton.backgroundColor = UIColor(white: 0.3, alpha: 1.0)
        switchCameraButton.layer.cornerRadius = 20
        switchCameraButton.addTarget(self, action: #selector(switchCameraButtonTapped), for: .touchUpInside)
        switchCameraButton.translatesAutoresizingMaskIntoConstraints = false
        controlsContainerView.addSubview(switchCameraButton)
        
        // Configure settings button
        settingsButton.setImage(UIImage(systemName: "gear"), for: .normal)
        settingsButton.tintColor = .white
        settingsButton.backgroundColor = UIColor(white: 0.3, alpha: 1.0)
        settingsButton.layer.cornerRadius = 20
        settingsButton.addTarget(self, action: #selector(settingsButtonTapped), for: .touchUpInside)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        controlsContainerView.addSubview(settingsButton)
        
        // Configure quality segmented control
        qualitySegmentedControl.selectedSegmentIndex = 1 // Medium by default
        qualitySegmentedControl.backgroundColor = UIColor(white: 0.2, alpha: 1.0)
        qualitySegmentedControl.selectedSegmentTintColor = .systemBlue
        qualitySegmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .normal)
        qualitySegmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        qualitySegmentedControl.addTarget(self, action: #selector(qualityChanged), for: .valueChanged)
        qualitySegmentedControl.translatesAutoresizingMaskIntoConstraints = false
        controlsContainerView.addSubview(qualitySegmentedControl)
        
        // Configure settings panel
        setupSettingsPanel()
        
        // Layout constraints
        NSLayoutConstraint.activate([
            // Front camera view (top left)
            frontCameraView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            frontCameraView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            frontCameraView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.45),
            frontCameraView.heightAnchor.constraint(equalTo: frontCameraView.widthAnchor, multiplier: 4/3),
            
            // Back camera view (top right)
            backCameraView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            backCameraView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            backCameraView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.45),
            backCameraView.heightAnchor.constraint(equalTo: backCameraView.widthAnchor, multiplier: 4/3),
            
            // Output view (middle)
            outputView.topAnchor.constraint(equalTo: frontCameraView.bottomAnchor, constant: 20),
            outputView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            outputView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.9),
            outputView.heightAnchor.constraint(equalTo: outputView.widthAnchor, multiplier: 4/3),
            
            // Controls container
            controlsContainerView.topAnchor.constraint(equalTo: outputView.bottomAnchor, constant: 20),
            controlsContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            controlsContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            controlsContainerView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            
            // Status label
            statusLabel.topAnchor.constraint(equalTo: controlsContainerView.topAnchor, constant: 10),
            statusLabel.centerXAnchor.constraint(equalTo: controlsContainerView.centerXAnchor),
            statusLabel.widthAnchor.constraint(equalTo: controlsContainerView.widthAnchor, multiplier: 0.9),
            
            // Quality segmented control
            qualitySegmentedControl.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            qualitySegmentedControl.centerXAnchor.constraint(equalTo: controlsContainerView.centerXAnchor),
            qualitySegmentedControl.widthAnchor.constraint(equalTo: controlsContainerView.widthAnchor, multiplier: 0.8),
            qualitySegmentedControl.heightAnchor.constraint(equalToConstant: 36),
            
            // Button row
            settingsButton.topAnchor.constraint(equalTo: qualitySegmentedControl.bottomAnchor, constant: 15),
            settingsButton.leadingAnchor.constraint(equalTo: controlsContainerView.leadingAnchor, constant: 30),
            settingsButton.widthAnchor.constraint(equalToConstant: 40),
            settingsButton.heightAnchor.constraint(equalToConstant: 40),
            
            startButton.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            startButton.centerXAnchor.constraint(equalTo: controlsContainerView.centerXAnchor),
            startButton.widthAnchor.constraint(equalToConstant: 120),
            startButton.heightAnchor.constraint(equalToConstant: 50),
            
            captureButton.centerYAnchor.constraint(equalTo: settingsButton.centerYAnchor),
            captureButton.trailingAnchor.constraint(equalTo: controlsContainerView.trailingAnchor, constant: -30),
            captureButton.widthAnchor.constraint(equalToConstant: 50),
            captureButton.heightAnchor.constraint(equalToConstant: 50),
            
            switchCameraButton.topAnchor.constraint(equalTo: startButton.bottomAnchor, constant: 15),
            switchCameraButton.centerXAnchor.constraint(equalTo: controlsContainerView.centerXAnchor),
            switchCameraButton.widthAnchor.constraint(equalToConstant: 40),
            switchCameraButton.heightAnchor.constraint(equalToConstant: 40),
            switchCameraButton.bottomAnchor.constraint(lessThanOrEqualTo: controlsContainerView.bottomAnchor, constant: -10)
        ])
    }
    
    private func checkCameraPermissions() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupCameras()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    DispatchQueue.main.async {
                        self?.setupCameras()
                    }
                } else {
                    self?.showPermissionAlert()
                }
            }
        default:
            showPermissionAlert()
        }
    }
    
    private func setupCameras() {
        // Setup will be implemented in FaceTracker class
        setupFrontCamera()
        setupBackCamera()
        
        // Initialize deepfake processor
        setupDeepfakeProcessor()
        
        updateStatus("Cameras ready. Press Start to begin.")
    }
    
    private func setupDeepfakeProcessor() {
        deepfakeProcessor = DeepfakeProcessor()
        deepfakeProcessor?.outputView = outputView
        deepfakeProcessor?.delegate = self
        
        // Enable performance optimizations by default
        deepfakeProcessor?.setFrameRateThrottling(true)
        deepfakeProcessor?.setTargetFrameRate(30) // Default to 30 FPS
    }
    
    private func setupFrontCamera() {
        // Setup regular camera capture for preview
        frontFaceTracker = FaceTracker(session: frontCameraSession, position: .front)
        frontFaceTracker?.setupCamera()
        
        frontCameraLayer = AVCaptureVideoPreviewLayer(session: frontCameraSession)
        if let layer = frontCameraLayer {
            layer.videoGravity = .resizeAspectFill
            layer.frame = frontCameraView.bounds
            frontCameraView.layer.addSublayer(layer)
        }
        
        // Setup TrueDepth camera tracking
        frontCameraFaceTracker = FrontCameraFaceTracker()
        frontCameraFaceTracker?.delegate = self
    }
    
    private func setupBackCamera() {
        backFaceTracker = FaceTracker(session: backCameraSession, position: .back)
        backFaceTracker?.setupCamera()
        backFaceTracker?.delegate = self
        
        // Initialize back camera analyzer
        backCameraAnalyzer = BackCameraFaceAnalyzer()
        backCameraAnalyzer?.delegate = self
        
        backCameraLayer = AVCaptureVideoPreviewLayer(session: backCameraSession)
        if let layer = backCameraLayer {
            layer.videoGravity = .resizeAspectFill
            layer.frame = backCameraView.bounds
            backCameraView.layer.addSublayer(layer)
        }
    }
    
    // MARK: - Settings Panel Setup
    
    private func setupSettingsPanel() {
        // Configure settings panel
        settingsPanel.backgroundColor = UIColor(white: 0.15, alpha: 0.95)
        settingsPanel.layer.cornerRadius = 12
        settingsPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(settingsPanel)
        
        // Add settings title
        let titleLabel = UILabel()
        titleLabel.text = "Settings"
        titleLabel.textColor = .white
        titleLabel.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(titleLabel)
        
        // Add close button
        let closeButton = UIButton(type: .system)
        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = .white
        closeButton.addTarget(self, action: #selector(closeSettingsPanel), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(closeButton)
        
        // Add settings options
        let stackView = UIStackView()
        stackView.axis = .vertical
        stackView.spacing = 20
        stackView.distribution = .fillEqually
        stackView.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(stackView)
        
        // Add face tracking quality option
        let faceTrackingQualityLabel = UILabel()
        faceTrackingQualityLabel.text = "Face Tracking Quality"
        faceTrackingQualityLabel.textColor = .white
        faceTrackingQualityLabel.font = UIFont.systemFont(ofSize: 16)
        
        let faceTrackingQualityControl = UISegmentedControl(items: ["Low", "Medium", "High"])
        faceTrackingQualityControl.selectedSegmentIndex = 1
        faceTrackingQualityControl.backgroundColor = UIColor(white: 0.2, alpha: 1.0)
        faceTrackingQualityControl.selectedSegmentTintColor = .systemBlue
        faceTrackingQualityControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .normal)
        faceTrackingQualityControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        faceTrackingQualityControl.tag = 1
        faceTrackingQualityControl.addTarget(self, action: #selector(settingChanged(_:)), for: .valueChanged)
        
        let faceTrackingQualityStack = UIStackView(arrangedSubviews: [faceTrackingQualityLabel, faceTrackingQualityControl])
        faceTrackingQualityStack.axis = .vertical
        faceTrackingQualityStack.spacing = 8
        stackView.addArrangedSubview(faceTrackingQualityStack)
        
        // Add rendering quality option
        let renderingQualityLabel = UILabel()
        renderingQualityLabel.text = "Rendering Quality"
        renderingQualityLabel.textColor = .white
        renderingQualityLabel.font = UIFont.systemFont(ofSize: 16)
        
        let renderingQualityControl = UISegmentedControl(items: ["Low", "Medium", "High"])
        renderingQualityControl.selectedSegmentIndex = 1
        renderingQualityControl.backgroundColor = UIColor(white: 0.2, alpha: 1.0)
        renderingQualityControl.selectedSegmentTintColor = .systemBlue
        renderingQualityControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .normal)
        renderingQualityControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        renderingQualityControl.tag = 2
        renderingQualityControl.addTarget(self, action: #selector(settingChanged(_:)), for: .valueChanged)
        
        let renderingQualityStack = UIStackView(arrangedSubviews: [renderingQualityLabel, renderingQualityControl])
        renderingQualityStack.axis = .vertical
        renderingQualityStack.spacing = 8
        stackView.addArrangedSubview(renderingQualityStack)
        
        // Add show FPS switch
        let showFPSLabel = UILabel()
        showFPSLabel.text = "Show FPS Counter"
        showFPSLabel.textColor = .white
        showFPSLabel.font = UIFont.systemFont(ofSize: 16)
        
        let showFPSSwitch = UISwitch()
        showFPSSwitch.isOn = false
        showFPSSwitch.onTintColor = .systemBlue
        showFPSSwitch.tag = 3
        showFPSSwitch.addTarget(self, action: #selector(switchChanged(_:)), for: .valueChanged)
        
        let showFPSStack = UIStackView(arrangedSubviews: [showFPSLabel, showFPSSwitch])
        showFPSStack.axis = .horizontal
        showFPSStack.distribution = .equalSpacing
        stackView.addArrangedSubview(showFPSStack)
        
        // Add debug mode switch
        let debugModeLabel = UILabel()
        debugModeLabel.text = "Debug Mode"
        debugModeLabel.textColor = .white
        debugModeLabel.font = UIFont.systemFont(ofSize: 16)
        
        let debugModeSwitch = UISwitch()
        debugModeSwitch.isOn = false
        debugModeSwitch.onTintColor = .systemBlue
        debugModeSwitch.tag = 4
        debugModeSwitch.addTarget(self, action: #selector(switchChanged(_:)), for: .valueChanged)
        
        let debugModeStack = UIStackView(arrangedSubviews: [debugModeLabel, debugModeSwitch])
        debugModeStack.axis = .horizontal
        debugModeStack.distribution = .equalSpacing
        stackView.addArrangedSubview(debugModeStack)
        
        // Add version info
        let versionLabel = UILabel()
        versionLabel.text = "DeepFake App v1.0"
        versionLabel.textColor = UIColor(white: 0.7, alpha: 1.0)
        versionLabel.font = UIFont.systemFont(ofSize: 12)
        versionLabel.textAlignment = .center
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(versionLabel)
        
        // Layout constraints
        settingsPanelBottomConstraint = settingsPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: 500)
        
        NSLayoutConstraint.activate([
            settingsPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            settingsPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            settingsPanel.heightAnchor.constraint(equalToConstant: 400),
            settingsPanelBottomConstraint!,
            
            titleLabel.topAnchor.constraint(equalTo: settingsPanel.topAnchor, constant: 20),
            titleLabel.centerXAnchor.constraint(equalTo: settingsPanel.centerXAnchor),
            
            closeButton.topAnchor.constraint(equalTo: settingsPanel.topAnchor, constant: 20),
            closeButton.trailingAnchor.constraint(equalTo: settingsPanel.trailingAnchor, constant: -20),
            closeButton.widthAnchor.constraint(equalToConstant: 30),
            closeButton.heightAnchor.constraint(equalToConstant: 30),
            
            stackView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 30),
            stackView.leadingAnchor.constraint(equalTo: settingsPanel.leadingAnchor, constant: 30),
            stackView.trailingAnchor.constraint(equalTo: settingsPanel.trailingAnchor, constant: -30),
            
            versionLabel.bottomAnchor.constraint(equalTo: settingsPanel.bottomAnchor, constant: -20),
            versionLabel.centerXAnchor.constraint(equalTo: settingsPanel.centerXAnchor)
        ])
    }
    
    private func createSettingsPanel() {
        // Create settings panel container
        let panel = UIView()
        panel.backgroundColor = UIColor(white: 0.1, alpha: 0.9)
        panel.layer.cornerRadius = 12
        panel.layer.borderWidth = 1
        panel.layer.borderColor = UIColor.gray.cgColor
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.isHidden = true
        view.addSubview(panel)
        
        // Add close button
        let closeButton = UIButton(type: .system)
        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = .white
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(closeSettingsPanel), for: .touchUpInside)
        panel.addSubview(closeButton)
        
        // Add title label
        let titleLabel = UILabel()
        titleLabel.text = "Settings"
        titleLabel.textColor = .white
        titleLabel.font = UIFont.boldSystemFont(ofSize: 18)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(titleLabel)
        
        // Create stack view for settings
        let stackView = UIStackView()
        stackView.axis = .vertical
        stackView.spacing = 20
        stackView.alignment = .fill
        stackView.distribution = .fillEqually
        stackView.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(stackView)
        
        // Add settings options
        
        // 1. Face Tracking Quality
        let faceTrackingView = createSettingRow(title: "Face Tracking Quality", type: .segmented, options: ["Low", "Medium", "High"], tag: 1)
        stackView.addArrangedSubview(faceTrackingView)
        
        // 2. Rendering Quality
        let renderingView = createSettingRow(title: "Rendering Quality", type: .segmented, options: ["Low", "Medium", "High"], tag: 2)
        stackView.addArrangedSubview(renderingView)
        
        // 3. Frame Rate Throttling
        let frameRateView = createSettingRow(title: "Target Frame Rate", type: .segmented, options: ["24 FPS", "30 FPS", "60 FPS"], tag: 5)
        stackView.addArrangedSubview(frameRateView)
        
        // 4. FPS Counter
        let fpsView = createSettingRow(title: "Show FPS Counter", type: .toggle, tag: 3)
        stackView.addArrangedSubview(fpsView)
        
        // 5. Debug Mode
         let debugView = createSettingRow(title: "Debug Mode", type: .toggle, tag: 4)
         stackView.addArrangedSubview(debugView)
         
         // 6. Performance Mode
         let performanceView = createSettingRow(title: "Performance Mode", type: .toggle, tag: 6, isOn: true)
         stackView.addArrangedSubview(performanceView)
        
        // Set constraints
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            panel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            panel.heightAnchor.constraint(equalToConstant: 400),
            
            closeButton.topAnchor.constraint(equalTo: panel.topAnchor, constant: 10),
            closeButton.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -10),
            closeButton.widthAnchor.constraint(equalToConstant: 30),
            closeButton.heightAnchor.constraint(equalToConstant: 30),
            
            titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 20),
            titleLabel.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            
            stackView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 30),
            stackView.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
            stackView.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
            stackView.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -30)
        ])
        
        self.settingsPanel = panel
    }
    
    private enum SettingType {
        case segmented
        case toggle
    }
    
    private func createSettingRow(title: String, type: SettingType, options: [String]? = nil, tag: Int, isOn: Bool = false) -> UIView {
        let containerView = UIView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        
        // Title label
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.textColor = .white
        titleLabel.font = UIFont.systemFont(ofSize: 16)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(titleLabel)
        
        // Control based on type
        switch type {
        case .segmented:
            guard let options = options else { return containerView }
            
            let segmentedControl = UISegmentedControl(items: options)
            segmentedControl.selectedSegmentIndex = 1 // Default to medium
            segmentedControl.tag = tag
            segmentedControl.addTarget(self, action: #selector(settingChanged(_:)), for: .valueChanged)
            segmentedControl.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(segmentedControl)
            
            NSLayoutConstraint.activate([
                titleLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                titleLabel.topAnchor.constraint(equalTo: containerView.topAnchor),
                titleLabel.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
                titleLabel.widthAnchor.constraint(equalTo: containerView.widthAnchor, multiplier: 0.4),
                
                segmentedControl.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 10),
                segmentedControl.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                segmentedControl.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
                segmentedControl.heightAnchor.constraint(equalToConstant: 30)
            ])
            
        case .toggle:
            let toggleSwitch = UISwitch()
            toggleSwitch.isOn = isOn
            toggleSwitch.tag = tag
            toggleSwitch.accessibilityIdentifier = tag == 3 ? "fpsCounter" : (tag == 4 ? "debugMode" : "performanceMode")
            toggleSwitch.addTarget(self, action: #selector(switchChanged(_:)), for: .valueChanged)
            toggleSwitch.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(toggleSwitch)
            
            NSLayoutConstraint.activate([
                titleLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                titleLabel.topAnchor.constraint(equalTo: containerView.topAnchor),
                titleLabel.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
                titleLabel.widthAnchor.constraint(equalTo: containerView.widthAnchor, multiplier: 0.7),
                
                toggleSwitch.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                toggleSwitch.centerYAnchor.constraint(equalTo: containerView.centerYAnchor)
            ])
        }
        
        // Set height constraint for the container
        containerView.heightAnchor.constraint(equalToConstant: 50).isActive = true
        
        return containerView
    }
    
    // MARK: - Action Methods
    
    @objc private func startButtonTapped() {
        if frontCameraSession.isRunning && backCameraSession.isRunning {
            stopCameras()
            startButton.setTitle("Start", for: .normal)
            updateStatus("Stopped")
        } else {
            startCameras()
            startButton.setTitle("Stop", for: .normal)
            updateStatus("Processing...")
        }
    }
    
    @objc private func captureButtonTapped() {
        // Capture current frame as image
        guard let processor = deepfakeProcessor else { return }
        
        // Visual feedback for capture
        UIView.animate(withDuration: 0.1, animations: {
            self.captureButton.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
        }) { _ in
            UIView.animate(withDuration: 0.1) {
                self.captureButton.transform = .identity
            }
        }
        
        updateStatus("Capturing image...")
        processor.captureCurrentFrame { [weak self] image in
            guard let self = self, let image = image else {
                self?.updateStatus("Failed to capture image")
                return
            }
            
            // Save image to photo library
            UIImageWriteToSavedPhotosAlbum(image, self, #selector(self.image(_:didFinishSavingWithError:contextInfo:)), nil)
        }
    }
    
    @objc private func image(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        if let error = error {
            updateStatus("Error saving image: \(error.localizedDescription)")
        } else {
            updateStatus("Image saved to Photos")
        }
    }
    
    @objc private func switchCameraButtonTapped() {
        // Toggle between front and back camera as source
        updateStatus("Switching camera...")
        
        // Visual feedback for camera switch
        UIView.animate(withDuration: 0.3) {
            // Scale effect to indicate which camera is primary
            self.frontCameraView.transform = self.frontCameraView.transform == .identity ? 
                CGAffineTransform(scaleX: 1.2, y: 1.2) : .identity
            self.backCameraView.transform = self.backCameraView.transform == .identity ? 
                CGAffineTransform(scaleX: 1.2, y: 1.2) : .identity
        }
        
        // Use deepfake processor to toggle primary camera
        deepfakeProcessor?.togglePrimaryCamera()
    }
    
    @objc private func settingsButtonTapped() {
        // Show settings panel with animation
        UIView.animate(withDuration: 0.3) { [weak self] in
            guard let self = self else { return }
            self.settingsPanelBottomConstraint?.constant = 0
            self.view.layoutIfNeeded()
        }
    }
    
    @objc private func closeSettingsPanel() {
        // Hide settings panel with animation
        UIView.animate(withDuration: 0.3) { [weak self] in
            guard let self = self else { return }
            self.settingsPanelBottomConstraint?.constant = 500
            self.view.layoutIfNeeded()
        }
    }
    
    @objc private func qualityChanged(_ sender: UISegmentedControl) {
        let qualities = ["Low", "Medium", "High"]
        let quality = qualities[sender.selectedSegmentIndex]
        updateStatus("Output quality set to \(quality)")
        
        // Update deepfake processor quality setting
        deepfakeProcessor?.setFaceTrackingQuality(sender.selectedSegmentIndex)
        deepfakeProcessor?.setRenderingQuality(sender.selectedSegmentIndex)
    }
    
    @objc private func settingChanged(_ sender: UISegmentedControl) {
        let qualities = ["Low", "Medium", "High"]
        
        switch sender.tag {
        case 1:
            let quality = qualities[sender.selectedSegmentIndex]
            updateStatus("Face tracking quality set to \(quality)")
            // Update face tracking quality
            deepfakeProcessor?.setFaceTrackingQuality(sender.selectedSegmentIndex)
        case 2:
            let quality = qualities[sender.selectedSegmentIndex]
            updateStatus("Rendering quality set to \(quality)")
            // Update rendering quality
            deepfakeProcessor?.setRenderingQuality(sender.selectedSegmentIndex)
        case 5:
            let frameRates = [24, 30, 60]
            let frameRate = frameRates[sender.selectedSegmentIndex]
            updateStatus("Target frame rate set to \(frameRate) FPS")
            // Update frame rate throttling
            deepfakeProcessor?.setFrameRateThrottling(true)
            deepfakeProcessor?.setTargetFrameRate(frameRate)
        default:
            break
        }
    }
    
    @objc private func switchChanged(_ sender: UISwitch) {
        switch sender.tag {
        case 3:
            updateStatus("FPS counter \(sender.isOn ? "enabled" : "disabled")")
            // Toggle FPS counter visibility
            deepfakeProcessor?.setShowFPSCounter(sender.isOn)
            // Also update the output view
            if let outputView = outputView as? DeepfakeOutputView {
                outputView.showFPSCounter = sender.isOn
            }
        case 4:
            updateStatus("Debug mode \(sender.isOn ? "enabled" : "disabled")")
            // Toggle debug mode
            deepfakeProcessor?.setDebugMode(sender.isOn)
            // Also update the output view
            if let outputView = outputView as? DeepfakeOutputView {
                outputView.debugMode = sender.isOn
            }
        case 6:
            updateStatus("Performance mode \(sender.isOn ? "enabled" : "disabled")")
            // Toggle frame rate throttling
            deepfakeProcessor?.setFrameRateThrottling(sender.isOn)
            if sender.isOn {
                // If performance mode is enabled, apply device-specific optimizations
                // and use the target frame rate from the settings
                if let frameRateControl = settingsPanel.viewWithTag(5) as? UISegmentedControl {
                    let frameRates = [24, 30, 60]
                    let frameRate = frameRates[frameRateControl.selectedSegmentIndex]
                    deepfakeProcessor?.setTargetFrameRate(frameRate)
                }
            } else {
                // If performance mode is disabled, use maximum frame rate
                deepfakeProcessor?.setTargetFrameRate(60)
            }
        default:
            break
        }
    }
    
    private func startCameras() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.frontCameraSession.startRunning()
            self?.backCameraSession.startRunning()
            self?.frontCameraFaceTracker?.startTracking()
            
            // Start deepfake processing
            DispatchQueue.main.async {
                self?.deepfakeProcessor?.startProcessing()
            }
        }
    }
    
    private func stopCameras() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.frontCameraSession.stopRunning()
            self?.backCameraSession.stopRunning()
            self?.frontCameraFaceTracker?.pauseTracking()
            
            // Stop deepfake processing
            DispatchQueue.main.async {
                self?.deepfakeProcessor?.stopProcessing()
            }
        }
    }
    
    // MARK: - Helper Methods
    
    private func updateStatus(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.statusLabel.text = message
        }
    }
    
    private func showPermissionAlert() {
        let alert = UIAlertController(
            title: "Camera Access Required",
            message: "This app needs camera access to create deepfake videos. Please enable camera access in Settings.",
            preferredStyle: .alert
        )
        
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Settings", style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        })
        
        DispatchQueue.main.async { [weak self] in
            self?.present(alert, animated: true)
        }
    }
    
    // MARK: - BackCameraFaceAnalyzerDelegate Methods
    
    func backCameraFaceAnalyzer(_ analyzer: BackCameraFaceAnalyzer, didDetectFace face: VNFaceObservation, withLandmarks landmarks: VNFaceLandmarks2D) {
        // Update UI to show face detected
        updateStatus("Face detected in back camera")
        
        // Pass face data to deepfake processor
        deepfakeProcessor?.updateSourceFace(face)
    }
    
    func backCameraFaceAnalyzerDidLoseFace(_ analyzer: BackCameraFaceAnalyzer) {
        // Update UI to show face lost
        updateStatus("No face detected in back camera")
    }
    
    // MARK: - FaceTrackerDelegate Methods
    
    func faceTracker(_ tracker: FaceTracker, didUpdateFace observation: VNFaceObservation) {
        // Process face observation from the appropriate camera
        if tracker === backFaceTracker {
            // Process back camera face
            backCameraAnalyzer?.analyzeFrame(observation.pixelBuffer)
        } else if tracker === frontFaceTracker {
            // Process front camera face for regular tracking
            // Note: For depth data, we use the FrontCameraFaceTracker instead
        }
    }
    
    // MARK: - FrontCameraFaceTrackerDelegate Methods
    
    func frontCameraFaceTracker(_ tracker: FrontCameraFaceTracker, didUpdateFaceAnchor anchor: ARFaceAnchor) {
        // Update UI to show face detected
        updateStatus("Face detected in front camera")
        
        // Pass face anchor to deepfake processor
        deepfakeProcessor?.updateTargetFace(anchor)
    }
    
    func frontCameraFaceTrackerDidLoseFace(_ tracker: FrontCameraFaceTracker) {
        // Update UI to show face lost
        updateStatus("No face detected in front camera")
    }
    
    func frontCameraFaceTracker(_ tracker: FrontCameraFaceTracker, didFailWithError error: Error) {
        // Handle face tracking errors
        updateStatus("Front camera error: \(error.localizedDescription)")
    }
    
    func frontCameraFaceTrackerWasInterrupted(_ tracker: FrontCameraFaceTracker) {
        // Handle tracking interruption
        updateStatus("Front camera tracking was interrupted")
    }
    
    func frontCameraFaceTrackerInterruptionEnded(_ tracker: FrontCameraFaceTracker) {
        // Handle end of interruption
        updateStatus("Front camera tracking resumed")
    }
    
    // MARK: - DeepfakeProcessorDelegate Methods
    
    func deepfakeProcessorDidStartProcessing(_ processor: DeepfakeProcessor) {
        // Update UI to show processing started
        updateStatus("Deepfake processing started")
    }
    
    func deepfakeProcessorDidStopProcessing(_ processor: DeepfakeProcessor) {
        // Update UI to show processing stopped
        updateStatus("Deepfake processing stopped")
    }
    
    func deepfakeProcessor(_ processor: DeepfakeProcessor, didUpdateFPS fps: Double) {
        // Update UI to show current FPS
        if let outputView = outputView as? DeepfakeOutputView, outputView.showFPSCounter {
            DispatchQueue.main.async { [weak self] in
                self?.statusLabel.text = String(format: "Processing... (%.1f FPS)", fps)
            }
        }
    }
}