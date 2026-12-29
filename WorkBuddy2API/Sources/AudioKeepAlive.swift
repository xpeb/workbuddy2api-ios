// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 后台音频保活：循环播放一段静音 WAV，配合 AVAudioSession(.playback) + UIBackgroundModes=audio，
// 让 App 切到后台后进程仍能运行（系统只在「确实在输出音频」时继续调度）。
//
// 说明：这是 iOS 上常见的保活手法，App Store 审核可能认为滥用后台模式；本项目只做自签/侧载使用。
// 音频文件由本文件在运行时生成（44 字节 WAV 头 + 约 1 秒静音 PCM），不占仓库体积。
//
// 增强的恢复手段：
//   - 音频会话被打断（来电 / Siri）结束后恢复；
//   - 音频路由变化（蓝牙耳机断开、拔插耳机）后若发现没在播放则重启播放；
//   - 前台每 20s 心跳检查一次，发现播放器停了但保活开关开着就重新拉起。

import AVFoundation
import Foundation

@MainActor
final class AudioKeepAlive: NSObject, ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var lastError: String?

    private var player: AVAudioPlayer?
    /// 期望状态：保活开关开着就是 true。播放失败后心跳据此重试（running 只是当前是否在播）。
    private var enabled = false
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var silenceURL: URL?

    func start() {
        enabled = true
        if !running {
            startPlayer()
        }
        installObserversIfNeeded()
    }

    private func startPlayer() {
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
                running = false
                return
            }
            player = p
            running = true
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            running = false
        }
    }

    func stop() {
        enabled = false
        player?.stop()
        player = nil
        running = false
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers.removeAll()
        timer?.invalidate()
        timer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// 保活开关开着但播放器已停（或上次启动失败）时，重新激活会话并播放。
    func resumeIfNeeded() {
        guard enabled else { return }
        if let p = player, p.isPlaying { return }
        // 播放器对象可能被系统释放或播放失败：重建一个更可靠
        startPlayer()
    }

    // MARK: - 监听与心跳

    private func installObserversIfNeeded() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default

        observers.append(nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
            if type == .ended {
                Task { @MainActor in self?.resumeIfNeeded() }
            }
        })

        // 路由变化（例如蓝牙耳机断开）会导致播放器暂停
        observers.append(nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.resumeIfNeeded() }
        })

        // 前台兜底心跳：20s 一次，只在确认没在播时才动作
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.resumeIfNeeded() }
        }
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
