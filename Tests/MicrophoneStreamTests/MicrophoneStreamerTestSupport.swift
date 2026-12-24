//
//  MicrophoneStreamTests
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

@testable import MicrophoneStream
import Foundation

// MARK: - MockAudioSession

/// 記錄 session 轉換、並可預先設定為失敗，讓 streamer 的 session 處理無需真實
/// 音訊硬體即可測試。
internal final class MockAudioSession: AudioSessionControlling, @unchecked Sendable {

	internal init(configureError: Error? = nil) {
		self.configureError = configureError
	}

	/// `configureForRecording()` 被呼叫的次數。
	internal var configureCount: Int { lock.withLock { configureCalls } }

	/// `deactivate()` 被呼叫的次數。
	internal var deactivateCount: Int { lock.withLock { deactivateCalls } }

	/// 最近一次 configure 收到的藍牙輸入旗標；尚未被呼叫過為 `nil`。
	internal var lastAllowsBluetoothInput: Bool? { lock.withLock { receivedBluetoothInputFlags.last } }

	internal func configureForRecording(allowingBluetoothInput: Bool) throws {
		lock.withLock {
			configureCalls += 1
			receivedBluetoothInputFlags.append(allowingBluetoothInput)
		}
		if let configureError { throw configureError }
	}

	internal func deactivate() throws {
		lock.withLock { deactivateCalls += 1 }
	}

	/// 保護計數器的鎖；呼叫端可能跨執行緒觸碰。
	private let lock: NSLock = .init()

	/// `configureForRecording()` 呼叫計數。
	private var configureCalls: Int = 0

	/// `deactivate()` 呼叫計數。
	private var deactivateCalls: Int = 0

	/// 每次 configure 收到的藍牙輸入旗標，依呼叫順序排列。
	private var receivedBluetoothInputFlags: [Bool] = []

	/// 預先設定的 configure 失敗；`nil` 表示成功。
	private let configureError: Error?
}

// MARK: - MockMicrophonePermission

/// 回報預設授權狀態的假權限控制器，讓 start() 的授權檢查無需真實系統權限即可測試。
internal struct MockMicrophonePermission: MicrophonePermissionControlling {

	internal var isGranted: Bool { granted }

	/// 預先設定的授權狀態；`isGranted` 與 `requestPermission()` 皆回報此值。
	internal let granted: Bool

	internal func requestPermission() async -> Bool {
		granted
	}
}
