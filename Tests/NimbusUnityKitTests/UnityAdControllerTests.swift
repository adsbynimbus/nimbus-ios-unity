//
//  UnityAdControllerTests.swift
//  NimbusUnityKitTests
//  Created on 12/9/26
//  Copyright © 2026 Nimbus Advertising Solutions Inc. All rights reserved.
//

import Testing
@testable import NimbusUnityKit
@testable import NimbusKit
import UIKit
import UnityAds

/// Unity's `UADSBannerAd`, `UADSInterstitialAd` and `UADSRewardedAd` are `public` (not `open`) Swift classes
/// with no public initializers: they only come out of the static `load(_:completion:)` calls, which need an
/// initialized SDK and the network. Tests can't create, subclass or mock them, so the delegate methods that take
/// one can't be called here. Those methods are one-line forwards to the handlers below, and all of Unity's
/// delegate requirements are non-optional, so a misnamed method is already a compile error.
@Suite("Unity AdController tests")
@MainActor
struct UnityAdControllerTests {

    // MARK: - Show events

    @Test(arguments: [Format.banner, .interstitial, .rewarded])
    func impressionAndClickGetFired(format: Format) {
        let (adController, delegate) = makeAdController(format)

        adController.onUnityAdShow()
        #expect(delegate.events == [.impression])

        adController.onUnityAdClick()
        #expect(delegate.events == [.impression, .clicked])
        #expect(delegate.lastError == nil)
    }

    @Test(arguments: [Format.interstitial, .rewarded])
    func completedSendsCompletedAndDestroys(format: Format) {
        let (adController, delegate) = makeAdController(format)

        adController.onUnityAdShowComplete(finishState: .completed)

        // Rewarded ads get .rewardEarned from showDidReceiveReward only, so completing must not send it too.
        #expect(delegate.events.first == .completed)
        #expect(!delegate.events.contains(.rewardEarned))
        #expect(delegate.events.last == .destroyed)
        #expect(delegate.lastError == nil)
        #expect(adController.interstitialAd == nil)
        #expect(adController.rewardedAd == nil)
    }

    @Test(arguments: [Format.interstitial, .rewarded])
    func skippedSendsSkippedAndDestroys(format: Format) {
        let (adController, delegate) = makeAdController(format)

        adController.onUnityAdShowComplete(finishState: .skipped)

        #expect(delegate.events.first == .skipped)
        #expect(!delegate.events.contains(.completed))
        #expect(delegate.events.last == .destroyed)
        #expect(delegate.lastError == nil)
    }

    @Test(arguments: [Format.banner, .interstitial, .rewarded])
    func showFailureSendsErrorAndDestroys(format: Format) throws {
        let (adController, delegate) = makeAdController(format)

        adController.onUnityAdShowFail(error: MockUnityAdsError(code: 1, message: "Unity test error"))

        #expect(delegate.errors.count == 1)
        let error = try #require(delegate.lastError)
        #expect(error.domain == .unity)
        #expect(error.detail == "Unity test error")
        #expect(!delegate.events.contains(.impression))
        #expect(delegate.events.last == .destroyed)
    }

    // MARK: - Presentation

    /// Covers an ad that expired (Unity's onAdExpired clears it) or was never stored before start().
    @Test(arguments: [Format.banner, .interstitial, .rewarded])
    func startWithoutAdSendsInvalidState(format: Format) throws {
        let (adController, delegate) = makeAdController(format)
        adController.adState = .ready

        adController.start()

        let error = try #require(delegate.lastError)
        #expect(error.domain == .unity)
        #expect(error.reason == .invalidState)
        #expect(delegate.events.last == .destroyed)
    }

    // MARK: - Load validation

    @Test(arguments: [Format.banner, .interstitial, .rewarded])
    func loadFailsWithoutPlacementId(format: Format) throws {
        let (adController, delegate) = makeAdController(format, withPlacementId: false)

        adController.load()

        #expect(adController.bannerAd == nil)
        #expect(adController.interstitialAd == nil)
        #expect(adController.rewardedAd == nil)
        let error = try #require(delegate.lastError)
        #expect(error.domain == .unity)
        #expect(error.reason == .invalidState)
        #expect(error.detail == "Missing placement id")
        #expect(delegate.events.last == .destroyed)
    }

    @Test func loadFailsForNative() throws {
        let adController = UnityAdController(
            response: NimbusResponse(id: "", bid: .init(
                mtype: .native,
                adm: "test-ad-markup",
                price: 0,
                ext: .init(omp: .init(buyer: "unity", buyerPlacementId: placementId))
            )),
            isBlocking: false,
            isRewarded: false,
            container: container,
            adPresentingViewController: presenter
        )
        let delegate = MockDelegate()
        adController.delegate = delegate

        adController.load()

        let error = try #require(delegate.lastError)
        #expect(error.domain == .unity)
        #expect(error.reason == .unsupported)
        #expect(delegate.events.last == .destroyed)
    }

    // MARK: - Helpers

    private let placementId = "test-placement"

    /// Fresh per test: Swift Testing creates a new suite instance for every @Test.
    private let container = UIView()

    /// AdController holds adPresentingViewController weakly, so it must outlive the test body.
    private let presenter = UIViewController()

    enum Format { case banner, interstitial, rewarded }

    private func makeAdController(
        _ format: Format,
        withPlacementId: Bool = true
    ) -> (UnityAdController, MockDelegate) {
        let mtype: NimbusResponse.Bid.MarkupType = format == .rewarded ? .video : .static
        let bid: NimbusResponse.Bid = withPlacementId
            ? .init(mtype: mtype, adm: "test-ad-markup", price: 0, ext: .init(omp: .init(buyer: "unity", buyerPlacementId: placementId)), w: 320, h: 50)
            : .init(mtype: mtype, adm: "test-ad-markup", price: 0, ext: .init(), w: 320, h: 50)

        let adController = UnityAdController(
            response: NimbusResponse(id: "", bid: bid),
            isBlocking: format != .banner,
            isRewarded: format == .rewarded,
            container: container,
            adPresentingViewController: presenter
        )
        let delegate = MockDelegate()
        adController.delegate = delegate
        return (adController, delegate)
    }
}

// MARK: - Mocks

class MockDelegate: AdController.Delegate {
    var events: [AdEvent] = []
    var errors: [NimbusError] = []
    var lastError: NimbusError? { errors.last }

    func didReceiveNimbusEvent(event: NimbusKit.AdEvent) {
        events.append(event)
    }

    func didReceiveNimbusError(error: NimbusKit.NimbusError) {
        errors.append(error)
    }
}

/// `UnityAdsError` is a protocol, so unlike Unity's ad classes it can be mocked.
final class MockUnityAdsError: NSObject, UnityAdsError {
    let code: Int
    let message: String

    init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}
