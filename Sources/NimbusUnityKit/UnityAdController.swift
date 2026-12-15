//
//  UnityAdController.swift
//  NimbusUnityKit
//
//  Created on 6/2/21.
//  Copyright © 2021 Nimbus Advertising Solutions Inc. All rights reserved.
//

import NimbusKit
import UnityAds

// Internal: Do NOT implement delegate conformance as separate extensions as the methods will not be found in runtime when built as a static library
final class UnityAdController: AdController,
                               @MainActor UADSBannerAdDelegate,
                               @MainActor UADSRewardedShowDelegate {
    
    var bannerAd: UADSBannerAd?
    var interstitialAd: UADSInterstitialAd?
    var rewardedAd: UADSRewardedAd?
    
    private lazy var interstitialShowDelegate = UnityInterstitialShowDelegate(adController: self)
    
    override class func setup(
        response: NimbusResponse,
        container: UIView,
        adPresentingViewController: UIViewController?
    ) -> AdController {
        let adController = Self.init(
            response: response,
            isBlocking: false,
            isRewarded: false,
            container: container,
            adPresentingViewController: adPresentingViewController
        )
        
        return adController
    }
    
    override class func setupBlocking(
        response: NimbusResponse,
        isRewarded: Bool,
        adPresentingViewController: UIViewController
    ) -> AdController {
        let adController = Self.init(
            response: response,
            isBlocking: true,
            isRewarded: isRewarded,
            container: nil,
            adPresentingViewController: adPresentingViewController
        )
        
        return adController
    }
    
    override func load() {
        guard let placementId = response.bid.ext?.omp?.buyerPlacementId else {
            sendNimbusError(.unity(reason: .invalidState, stage: .render, detail: "Missing placement id"))
            return
        }
        
        switch adRenderType {
        case .banner:
            let config = UADSBannerLoadConfigurationBuilder(
                placementId: placementId,
                bannerSize: response.bid.size,
                delegate: self
            )
            .with(adMarkup: response.bid.adm)
            .with(mediationInfo: UnityExtension.mediation)
            .with(mediationAdUnitId: response.id)
            .build()
            
            UADSBannerAd.load(config) { [weak self] banner, error in
                guard let banner, error == nil else {
                    let errorMessage = error?.message ?? "unknown"
                    self?.sendNimbusError(.unity(stage: .render, detail: errorMessage))
                    return
                }
                
                self?.bannerAd = banner
                self?.onUnityAdLoad()
            }
        case .interstitial:
            let config = UADSLoadConfigurationBuilder(placementId: placementId)
                .with(adMarkup: response.bid.adm)
                .with(mediationInfo: UnityExtension.mediation)
                .with(mediationAdUnitId: response.id)
                .build()
            
            UADSInterstitialAd.load(config) { [weak self] interstitial, error in
                guard let interstitial, error == nil else {
                    let errorMessage = error?.message ?? "unknown"
                    self?.sendNimbusError(.unity(stage: .render, detail: errorMessage))
                    return
                }
                
                self?.interstitialAd = interstitial
                interstitial.onAdExpired = { [ weak self] _ in self?.interstitialAd = nil }
                self?.onUnityAdLoad()
            }
        case .rewarded:
            let config = UADSLoadConfigurationBuilder(placementId: placementId)
                .with(adMarkup: response.bid.adm)
                .with(mediationInfo: UnityExtension.mediation)
                .with(mediationAdUnitId: response.id)
                .build()
            
            UADSRewardedAd.load(config) { [weak self] rewarded, error in
                guard let rewarded, error == nil else {
                    let errorMessage = error?.message ?? "unknown"
                    self?.sendNimbusError(.unity(stage: .render, detail: errorMessage))
                    return
                }
                
                self?.rewardedAd = rewarded
                rewarded.onAdExpired = { [ weak self] _ in self?.rewardedAd = nil }
                self?.onUnityAdLoad()
            }
            
        default:
            sendNimbusError(.unity(reason: .unsupported, stage: .render, detail: "adRenderType: \(adRenderType.rawValue)"))
        }
    }
    
    private func presentIfNeeded() {
        guard started, adState == .ready else { return }
        
        adState = .resumed
        
        if let bannerAd {
            // Unity's banner view positions itself with Auto Layout at its superview's top-left,
            // which the creative scaler skips. A frame-based wrapper sized to the banner takes the scaling instead.
            let wrapper = UIView(frame: CGRect(origin: .zero, size: response.bid.size))
            wrapper.addSubview(bannerAd.view)
            adView.addSubview(wrapper)
        } else if let interstitialAd, let adPresentingViewController {
            let config = UADSShowConfigurationBuilder()
                .with(viewController: adPresentingViewController)
                .build()
            
            interstitialAd.show(config, delegate: interstitialShowDelegate)
        } else if let rewardedAd, let adPresentingViewController {
            let config = UADSShowConfigurationBuilder()
                .with(viewController: adPresentingViewController)
                .build()
            
            rewardedAd.show(config, delegate: self)
        } else {
            sendNimbusError(.unity(reason: .invalidState, stage: .render, detail: "Ad \(adRenderType) is invalid and could not be presented."))
        }
    }
    
    private func onUnityAdLoad() {
        sendNimbusEvent(.loaded)
        
        adState = .ready
        presentIfNeeded()
    }
    
    func onUnityAdShow() {
        sendNimbusEvent(.impression)
    }
    
    func onUnityAdClick() {
        sendNimbusEvent(.clicked)
    }
    
    func onUnityAdShowFail(error: any UnityAdsError) {
        sendNimbusError(.unity(stage: .render, detail: error.message))
    }
    
    /// Unity calls this when the fullscreen ad closes, whether it was skipped or watched to the end.
    func onUnityAdShowComplete(finishState: UADSShowFinishState) {
        switch finishState {
        case .skipped: sendNimbusEvent(.skipped)
        case .completed: sendNimbusEvent(.completed)
        @unknown default: break
        }
        
        destroy()
    }
    
    // MARK: - AdController
    
    override func onStart() {
        if adState == .ready {
            presentIfNeeded()
        }
    }
    
    override func onDestroy() {
        bannerAd = nil
        interstitialAd = nil
        rewardedAd = nil
    }
    
    // MARK: - Banner Delegate
    
    func bannerImpression(_ banner: UADSBannerAd) {
        onUnityAdShow()
    }
    
    func bannerDidClick(_ banner: UADSBannerAd) {
        onUnityAdClick()
    }
    
    func bannerDidFailShow(_ banner: UADSBannerAd, error: any UnityAdsError) {
        sendNimbusError(.unity(stage: .render, detail: error.message))
    }
    
    // MARK: - Rewarded Show Delegate
    
    func showDidStart(_ unityAd: UADSRewardedAd) {
        onUnityAdShow()
    }
    
    func showDidClick(_ unityAd: UADSRewardedAd) {
        onUnityAdClick()
    }
    
    func showDidFail(_ unityAd: UADSRewardedAd, error: any UnityAdsError) {
        onUnityAdShowFail(error: error)
    }
    
    func showDidComplete(_ unityAd: UADSRewardedAd, with finishState: UADSShowFinishState) {
        onUnityAdShowComplete(finishState: finishState)
    }
    
    func showDidReceiveReward(_ unityAd: UADSRewardedAd) {
        sendNimbusEvent(.rewardEarned)
    }
}

// Unity's interstitial and rewarded show delegates declare the same Objective-C selectors
// (showDidStart:, showDidClick:, showDidComplete:with:, showDidFail:error:) with different
// parameter types, so one class can't conform to both. The controller handles rewarded itself;
// interstitial callbacks go through this forwarder.

@MainActor
final class UnityInterstitialShowDelegate: NSObject, @MainActor UADSInterstitialShowDelegate {
    private weak var adController: UnityAdController?
    
    init(adController: UnityAdController) {
        self.adController = adController
    }
    
    func showDidStart(_ unityAd: UADSInterstitialAd) {
        adController?.onUnityAdShow()
    }
    
    func showDidClick(_ unityAd: UADSInterstitialAd) {
        adController?.onUnityAdClick()
    }
    
    func showDidFail(_ unityAd: UADSInterstitialAd, error: any UnityAdsError) {
        adController?.onUnityAdShowFail(error: error)
    }
    
    func showDidComplete(_ unityAd: UADSInterstitialAd, with finishState: UADSShowFinishState) {
        adController?.onUnityAdShowComplete(finishState: finishState)
    }
}
