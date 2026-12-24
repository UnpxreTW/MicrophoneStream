//
//  MicrophoneStream
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import AVFoundation

// MARK: - StreamInterruptionObserver

/// 監聽會讓擷取中止的系統通知；釋放時一併取消監聽。
///
/// - Important: `onInterruption` 在發出通知的執行緒上呼叫。engine 的通知來自其內部佇列，
///   在該處釋放 engine 可能死結，因此呼叫端不得在回呼內持有或拆除 engine，須轉到別處處理。
/// - Note: 標 `@unchecked Sendable`，因為建立後不再變動，且 `NotificationCenter` 可跨執行緒使用。
internal final class StreamInterruptionObserver: @unchecked Sendable {

	/// 開始監聽。
	///
	/// - Parameters:
	///   - notificationCenter: 接收通知的通知中心。
	///   - engine: 只處理這個 engine 發出的設定變更通知。
	///   - onInterruption: 擷取中止時的回呼，帶中止原因。
	internal init(
		notificationCenter: NotificationCenter,
		engine: AVAudioEngine,
		onInterruption: @escaping @Sendable (MicrophoneStreamInterruption) -> Void
	) {
		self.notificationCenter = notificationCenter
		var tokens: [NSObjectProtocol] = [
			notificationCenter.addObserver(
				forName: .AVAudioEngineConfigurationChange,
				object: engine,
				queue: nil
			) { _ in
				onInterruption(.hardwareConfigurationChanged)
			}
		]

		#if os(iOS)

		tokens.append(
			notificationCenter.addObserver(
				forName: AVAudioSession.interruptionNotification,
				object: AVAudioSession.sharedInstance(),
				queue: nil
			) { notification in
				// 中斷結束時也會發同一個通知，只處理開始。
				let rawType: UInt? = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
				guard rawType == AVAudioSession.InterruptionType.began.rawValue else { return }
				onInterruption(.sessionInterrupted)
			}
		)

		#endif

		self.tokens = tokens
	}

	deinit {
		for token in tokens {
			notificationCenter.removeObserver(token)
		}
	}

	/// 註冊時使用的通知中心；取消監聽須向同一個通知中心提出。
	private let notificationCenter: NotificationCenter

	/// 各項監聽的憑據，取消監聽時交回通知中心。
	private let tokens: [NSObjectProtocol]
}
