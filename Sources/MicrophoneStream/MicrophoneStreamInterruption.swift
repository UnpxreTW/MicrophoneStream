//
//  MicrophoneStream
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

/// 擷取在呼叫端沒有要求停止的情況下中止、串流因此結束的原因。
///
/// 由 ``MicrophoneStreamer/lastInterruption`` 提供，讓 consumer 分辨串流是正常結束還是被中止。
public enum MicrophoneStreamInterruption: Sendable, Equatable {

	/// 音訊硬體的聲道數或取樣率改變（例如換了輸入裝置），engine 因此自行停下。
	case hardwareConfigurationChanged

	/// 系統中斷了音訊 session（例如來電）。只會在 iOS 出現。
	case sessionInterrupted
}
