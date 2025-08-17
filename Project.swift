import ProjectDescription

let project = Project(
    name: "DeepFakeApp",
    organizationName: "DeepFakeApp",
    targets: [
        Target(
            name: "DeepFakeApp",
            platform: .iOS,
            product: .app,
            bundleId: "com.deepfakeapp.DeepFakeApp",
            deploymentTarget: .iOS(targetVersion: "14.0", devices: [.iphone]),
            infoPlist: .file(path: "DeepFakeApp/Info.plist"),
            sources: ["DeepFakeApp/**"],
            resources: ["DeepFakeApp/Assets/**"],
            dependencies: [
                // Add any external dependencies here
            ]
        ),
        Target(
            name: "DeepFakeAppTests",
            platform: .iOS,
            product: .unitTests,
            bundleId: "com.deepfakeapp.DeepFakeAppTests",
            infoPlist: .default,
            sources: ["DeepFakeAppTests/**"],
            dependencies: [
                .target(name: "DeepFakeApp")
            ]
        )
    ]
)