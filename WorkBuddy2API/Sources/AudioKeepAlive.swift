// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 后台音频保活：循环播放一段静音 WAV，配合 AVAudioSession(.playback) + UIBackgroundModes=audio，
// 让 App 切到后台后进程仍能运行（系统只在「确实在输出音频」时继续调度）。
//
// 说明：这是 iOS 上常见的保活手法，App Store 审核可能认为滥用后台模式；本项目只做自签/侧载使用。
// 音频文件由本文件在运行时生成（44 字节 WAV 头 + 约 1 秒静音 PCM），不占仓库体积。

import AVFoundation
import Foundation
import UIKit

@MainActor
final class AudioKeepAlive: NSObject, ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var lastError: String?

    private var player: AVAudioPlayer?
    private var token: Any?
    private var silenceURL: URL?

    func start() {
        guard !running else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let url = try makeSilenceWAV()
            let p = try AVAudioPlayer(contentsOf: url)
            p.numberOfLoops = -1          // 无限循环
            p.volume = 0                   // 静音
            p.prepareToPlay()
            guard p.play() else {
                lastError = "音频播放启动失败"
                return
            }
            player = p
            running = true
            lastError = nil

            // 被电话等打断后恢复
            token = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let self else { return }
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    .flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
                // 中断开始（来电等）时系统会暂停音频，无需动作；结束后尝试恢复
                if type == .ended {
                    Task { @MainActor in self.resumeIfNeeded() }
                }
            }
        } catch {
            lastError = error.localizedDescription
            running = false
        }
    }

    func stop() {
        player?.stop()
        player = nil
        running = false
        if let token {
            NotificationCenter.default.removeObserver(token)
            self.token = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// 回到前台时补一次 play（系统可能在我们不知情时停了播放器）
    func resumeIfNeeded() {
        guard running, let p = player, !p.isPlaying else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        _ = p.play()
    }

    // MARK: - 静音 WAV

    /// 生成 1 秒、16-bit 单声道、16kHz 的静音 WAV 到临时目录。
    private func makeSilenceWAV() throws -> URL {
        if let silenceURL, FileManager.default.fileExists(atPath: silenceURL.path) {
            return silenceURL
        }
        let sampleRate: UInt32 = 16_000
        let channels: UInt16 = 1
        let bits: UInt16 = 16
        let seconds = 1
        let dataSize = UInt32(Int(sampleRate) * seconds) * UInt32(channels) * UInt32(bits / 8)

        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }

        data.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); u32(16)
        u16(1)                                  // PCM
        u16(channels)
        u32(sampleRate)
        u32(sampleRate * UInt32(channels) * UInt32(bits / 8))  // byte rate
        u16(channels * bits / 8)                // block align
        u16(bits)
        data.append(contentsOf: Array("data".utf8)); u32(dataSize)
        data.append(Data(count: Int(dataSize))) // 全 0 = 静音

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wb2api-silence.wav")
        try data.write(to: url, options: .atomic)
        silenceURL = url
        return url
    }
}
