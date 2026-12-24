//
//  MicrophoneStreamTests
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

@testable import MicrophoneStream
import AVFoundation
import Testing

// MARK: - StreamInterruptionTests

private final class StreamInterruptionTests {

	/// engine 因硬體設定變更停下並發出通知後，consumer 的迴圈會結束，且查得到原因。
	@Test
	private func `stream ends when engine stops after configuration change`() async throws {
		nonisolated(unsafe) let engine: AVAudioEngine = try makeManualRenderingEngine()
		let center: NotificationCenter = .init()
		let streamer: MicrophoneStreamer = makeStreamer(engine: engine, notificationCenter: center)
		let stream: AsyncStream<(Data, UInt64)> = try await streamer.start()
		engine.stop()
		center.post(name: .AVAudioEngineConfigurationChange, object: engine)
		#expect(await ends(stream))
		#expect(await streamer.lastInterruption == .hardwareConfigurationChanged)
	}

	/// engine 仍在執行時收到的設定變更通知不會結束串流。
	@Test
	private func `configuration change is ignored while engine keeps running`() async throws {
		nonisolated(unsafe) let engine: AVAudioEngine = try makeManualRenderingEngine()
		let session: MockAudioSession = .init()
		let streamer: MicrophoneStreamer = makeStreamer(engine: engine, session: session)
		let stream: AsyncStream<(Data, UInt64)> = try await streamer.start()
		await streamer.handleInterruption(.hardwareConfigurationChanged, generation: 1)
		#expect(await streamer.lastInterruption == nil)
		#expect(session.deactivateCount == 0)
		engine.stop()
		await streamer.handleInterruption(.hardwareConfigurationChanged, generation: 1)
		#expect(await ends(stream))
		#expect(session.deactivateCount == 1)
	}

	/// 上一輪遲到的中斷通知不會結束新的一輪。
	@Test
	private func `interruption from an earlier run does not end the current one`() async throws {
		let session: MockAudioSession = .init()
		let streamer: MicrophoneStreamer = try makeStreamer(engine: makeManualRenderingEngine(), session: session)
		_ = try await streamer.start()
		let stream: AsyncStream<(Data, UInt64)> = try await streamer.start()
		#expect(session.deactivateCount == 1)
		await streamer.handleInterruption(.sessionInterrupted, generation: 1)
		#expect(await streamer.lastInterruption == nil)
		#expect(session.deactivateCount == 1)
		await streamer.handleInterruption(.sessionInterrupted, generation: 2)
		#expect(await ends(stream))
		#expect(await streamer.lastInterruption == .sessionInterrupted)
	}

	/// 上一輪遲到的取消不會拆掉新的一輪；目前這一輪的取消才會。
	@Test
	private func `late cancellation of an earlier run does not end the current one`() async throws {
		let session: MockAudioSession = .init()
		let streamer: MicrophoneStreamer = try makeStreamer(engine: makeManualRenderingEngine(), session: session)
		_ = try await streamer.start()
		let stream: AsyncStream<(Data, UInt64)> = try await streamer.start()
		#expect(session.deactivateCount == 1)
		await streamer.stop(generation: 1)
		#expect(session.deactivateCount == 1)
		await streamer.stop(generation: 2)
		#expect(session.deactivateCount == 2)
		#expect(await ends(stream))
	}

	/// 由 `stop()` 結束的串流沒有中斷原因；重新啟動會清掉上一輪的原因。
	@Test
	private func `last interruption is cleared by restart and absent after stop`() async throws {
		let streamer: MicrophoneStreamer = try makeStreamer(engine: makeManualRenderingEngine())
		_ = try await streamer.start()
		await streamer.handleInterruption(.sessionInterrupted, generation: 1)
		#expect(await streamer.lastInterruption == .sessionInterrupted)
		let stream: AsyncStream<(Data, UInt64)> = try await streamer.start()
		#expect(await streamer.lastInterruption == nil)
		await streamer.stop()
		#expect(await ends(stream))
		#expect(await streamer.lastInterruption == nil)
	}

	/// 只留串流、不留 streamer 時，streamer 釋放後串流會結束。
	@Test
	private func `stream ends when streamer is released`() async throws {
		let stream: AsyncStream<(Data, UInt64)> = try await makeStreamer(engine: makeManualRenderingEngine()).start()
		#expect(await ends(stream))
	}
}

#if os(iOS)

// MARK: - SessionInterruptionTests

private final class SessionInterruptionTests {

	/// 音訊 session 中斷開始時串流結束；中斷結束的通知不觸發。
	@Test
	private func `stream ends only when session interruption begins`() async throws {
		let center: NotificationCenter = .init()
		let streamer: MicrophoneStreamer = try makeStreamer(
			engine: makeManualRenderingEngine(),
			notificationCenter: center
		)
		let stream: AsyncStream<(Data, UInt64)> = try await streamer.start()
		postSessionInterruption(.ended, to: center)
		#expect(await !ends(stream, within: 1))
		let restarted: AsyncStream<(Data, UInt64)> = try await streamer.start()
		postSessionInterruption(.began, to: center)
		#expect(await ends(restarted))
		#expect(await streamer.lastInterruption == .sessionInterrupted)
	}
}

#endif

// MARK: - 測試輔助

/// 建立手動算繪模式的 engine：不需要輸入裝置就能啟動並安裝 tap。
private func makeManualRenderingEngine() throws -> sending AVAudioEngine {
	let format: AVAudioFormat = try #require(.init(standardFormatWithSampleRate: 48_000, channels: 1))
	let engine: AVAudioEngine = .init()
	try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
	try #require(engine.inputNode.setManualRenderingInputPCMFormat(format) { _ in nil })
	engine.connect(engine.inputNode, to: engine.mainMixerNode, format: format)
	return engine
}

/// 建立已授權、session 為替身的 streamer。
private func makeStreamer(
	engine: sending AVAudioEngine,
	session: MockAudioSession = .init(),
	notificationCenter: NotificationCenter = .init()
) -> MicrophoneStreamer {
	.init(
		session: session,
		permission: MockMicrophonePermission(granted: true),
		engine: engine,
		notificationCenter: notificationCenter
	)
}

/// 串流是否在期限內自行結束；逾時回 `false`。
private func ends(_ stream: AsyncStream<(Data, UInt64)>, within limit: TimeInterval = 5) async -> Bool {
	await withTaskGroup(of: Bool.self) { group in
		group.addTask {
			for await _ in stream {}
			return !Task.isCancelled
		}
		group.addTask {
			// 被取消代表串流已先結束，不需要錯誤內容。
			try? await Task.sleep(nanoseconds: .init(limit * 1_000_000_000))
			return false
		}
		let endedInTime: Bool = await group.next() ?? false
		group.cancelAll()
		return endedInTime
	}
}

#if os(iOS)

/// 送出模擬的音訊 session 中斷通知。
private func postSessionInterruption(_ type: AVAudioSession.InterruptionType, to center: NotificationCenter) {
	center.post(
		name: AVAudioSession.interruptionNotification,
		object: AVAudioSession.sharedInstance(),
		userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue]
	)
}

#endif
