//
//  UnityExtension.swift
//  Nimbus
//  Created on 4/2/25
//  Copyright © 2025 Nimbus Advertising Solutions Inc. All rights reserved.
//

import NimbusKit
import UnityAds

/// Nimbus extension for UnityAds.
///
/// Enables UnityAds rendering when included in `Nimbus.initialize(...)`.
/// Supports dynamic enable/disable at runtime.
///
/// ### Notes:
///   - Instantiate within the `Nimbus.initialize` block; the extension is installed and enabled automatically.
///   - Disable rendering with `UnityExtension.disable()`.
///   - Re-enable rendering with `UnityExtension.enable()`.
public struct UnityExtension: NimbusRequestExtension, NimbusRenderExtension {
    
    nonisolated static let version = "4.1.0"
    
    static var mediation: UADSMediationInfo {
        UADSMediationInfo(
            name: Nimbus.sdkName,
            version: Nimbus.version,
            adapterVersion: UnityExtension.version
        )
    }
    
    @_documentation(visibility: internal)
    public var interceptor: any NimbusRequest.Interceptor
    
    @_documentation(visibility: internal)
    public var enabled = true
    
    @_documentation(visibility: internal)
    public var network: String { "unity" }
    
    @_documentation(visibility: internal)
    public var controllerType: AdController.Type { UnityAdController.self }
    
    /// Creates a UnityAds extension.
    ///
    /// - Parameter gameId: UnityAds Game ID. If provided, Nimbus initializes the Unity Ads SDK automatically.
    ///
    /// ##### Usage
    /// ```swift
    /// Nimbus.initialize(publisher: "<publisher>", apiKey: "<apiKey>") {
    ///     UnityExtension(gameId: "<gameId>") // Enables UnityAds rendering
    /// }
    /// ```
    public init(gameId: String? = nil) {
        self.interceptor = UnityRequestInterceptor()
        
        guard let gameId else {
            Nimbus.Log.lifecycle.debug("Skipping Unity Ads SDK initialization, gameId was not provided")
            return
        }
        
        Task { await Self.initializeUnityAds(gameId: gameId) }
    }
    
    @_documentation(visibility: internal)
    public func coppaDidChange(coppa: Bool) {
        UnityAds.setNonBehavioral(coppa)
    }
    
    private static func initializeUnityAds(gameId: String) async {
        let testMode = await Nimbus.configuration.testMode
        
        let builder = UADSInitializationConfigurationBuilder(gameId: gameId)
            .with(mediationInfo: Self.mediation)
            .with(testMode: testMode)
        
        #if DEBUG
        _ = builder.with(logLevel: .debug)
        #else
        _ = builder.with(logLevel: .error)
        #endif
        
        await withCheckedContinuation { continuation in
            UnityAds.initialize(builder.build()) { error in
                if let error {
                    Nimbus.Log.lifecycle.error("Unity Ads SDK initialization failed: \(error.message)")
                } else {
                    Nimbus.Log.lifecycle.debug("Unity Ads SDK initialization completed")
                }
                continuation.resume()
            }
        }
    }
}
