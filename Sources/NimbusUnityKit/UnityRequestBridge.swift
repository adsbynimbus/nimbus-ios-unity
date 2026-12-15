//
//  UnityRequestBridge.swift
//  Nimbus
//  Created on 6/4/25
//  Copyright © 2025 Nimbus Advertising Solutions Inc. All rights reserved.
//

import Foundation
import UnityAds

protocol UnityRequestBridgeType: Sendable {
    var isInitialized: Bool { get }
    @concurrent func token(for format: UADSAdFormat) async -> String?
}

final class UnityRequestBridge: UnityRequestBridgeType {
    
    var isInitialized: Bool {
        UnityAds.isInitialized()
    }
    
    func token(for format: UADSAdFormat) async -> String? {
        await withCheckedContinuation { continuation in
            let config = UADSTokenConfigurationBuilder(adFormat: format)
                .with(mediationInfo: UnityExtension.mediation)
                .build()
            
            UnityAds.getToken(config) { token in
                continuation.resume(returning: token)
            }
        }
    }
}
