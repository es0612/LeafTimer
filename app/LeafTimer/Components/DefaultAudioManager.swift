import AVFoundation
import Foundation
import UIKit

protocol AudioManager {
    func start()
    func startAfterBreak()
    func stop()
    func finish()
    func finishBreak()
    func vibration()
    func setUp(workingSound: String)
    /// 作業の音を鳴らしているはずのときだけ鳴らし直す (#258)。アラームには触らない
    func resumeWorkingSoundIfNeeded()
}

/// Modern iOS 17 optimized audio manager with improved session management and energy efficiency
class DefaultAudioManager: AudioManager {
    private var stopAudioPlayer: AVAudioPlayer?
    private var workingAudioPlayer: AVAudioPlayer?
    private let audioSession = AVAudioSession.sharedInstance()
    private let notificationCenter: NotificationCenter
    private var interruptionObserver: NSObjectProtocol?
    /// 作業の音を鳴らしているはずか (#258)。割り込みで OS に止められた後、鳴らし直すかの判断に使う
    private var shouldPlayWorkingSound = false

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
        setupAudioSession()
        observeInterruptions()
    }

    // iOS 17: Optimize audio session for background timer app
    private func setupAudioSession() {
        do {
            // Configure for background audio with minimal interruption
            try audioSession.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try audioSession.setActive(true, options: [])
        } catch {
            // Graceful fallback for audio session setup failure
            AppLogger.audio.error("Failed to setup audio session: \(String(describing: error), privacy: .public)")
        }
    }

    // #258: 電話・Siri・アラームなどの割り込みが終わったら、作業の音を鳴らし直す。
    // 通知はメインスレッドで届くので、その場で処理する (queue: nil)
    private func observeInterruptions() {
        interruptionObserver = notificationCenter.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: audioSession,
            queue: nil
        ) { [weak self] notification in
            self?.handleInterruption(notification)
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: typeValue) == .ended,
              let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt,
              AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume)
        else {
            // 始まり (.began) と、「再開してよい」の無い終わりでは自動で鳴らさない
            return
        }
        resumeWorkingSoundIfNeeded()
    }

    func resumeWorkingSoundIfNeeded() {
        guard shouldPlayWorkingSound else {
            return
        }
        activateAudioSessionIfNeeded()
        workingAudioPlayer?.play()
    }

    func start() {
        shouldPlayWorkingSound = true
        // iOS 17: Ensure audio session is active before playback
        activateAudioSessionIfNeeded()
        workingAudioPlayer?.play()
        stopAudioPlayer?.stop()
    }

    // 休憩の終わりのアラームを鳴らしたまま作業の音を始める (#240)。start() と違い stopAudioPlayer は止めない
    func startAfterBreak() {
        shouldPlayWorkingSound = true
        activateAudioSessionIfNeeded()
        workingAudioPlayer?.play()
    }

    func stop() {
        shouldPlayWorkingSound = false
        workingAudioPlayer?.stop()
        stopAudioPlayer?.stop()

        // iOS 17: Deactivate session when not needed to save battery
        deactivateAudioSessionIfNeeded()
    }

    func finish() {
        shouldPlayWorkingSound = false
        workingAudioPlayer?.stop()

        // iOS 17: Ensure audio session is active for notification sound
        activateAudioSessionIfNeeded()
        // #242: stop() は再生位置を戻さないので、毎回最初から鳴らす
        stopAudioPlayer?.currentTime = 0
        stopAudioPlayer?.play()
    }

    func finishBreak() {
        shouldPlayWorkingSound = false
        workingAudioPlayer?.stop()
        
        // iOS 17: Ensure audio session is active for break completion notification
        activateAudioSessionIfNeeded()
        // #242: stop() は再生位置を戻さないので、毎回最初から鳴らす
        stopAudioPlayer?.currentTime = 0
        stopAudioPlayer?.play()
    }

    func vibration() {
        // iOS 17: More efficient haptic feedback
        if #available(iOS 17.0, *) {
            // Use modern haptic feedback when available
            let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
            impactFeedback.impactOccurred()
        } else {
            // Fallback to system sound for older iOS versions
            let systemSoundID = SystemSoundID(kSystemSoundID_Vibrate)
            AudioServicesPlaySystemSound(systemSoundID)
        }
    }

    func setUp(workingSound: String) {
        setupStopAudio()
        setupWorkingAudio(workingSound: workingSound)
    }

    // iOS 17: Improved error handling and resource management
    private func setupStopAudio() {
        guard let path = Bundle.main.path(forResource: "warning1", ofType: "mp3") else {
            AppLogger.audio.warning("Could not find warning1.mp3")
            return
        }

        do {
            stopAudioPlayer = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            stopAudioPlayer?.numberOfLoops = 3
            stopAudioPlayer?.prepareToPlay()
            stopAudioPlayer?.volume = 0.5
        } catch {
            AppLogger.audio.error("Failed to setup stop audio: \(String(describing: error), privacy: .public)")
        }
    }

    private func setupWorkingAudio(workingSound: String) {
        // Handle "noSound" case gracefully
        guard workingSound != "noSound",
              let workingPath = Bundle.main.path(forResource: workingSound, ofType: "mp3")
        else {
            workingAudioPlayer = nil // Clear existing player for "noSound"
            return
        }

        do {
            workingAudioPlayer = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: workingPath))
            workingAudioPlayer?.numberOfLoops = -1
            workingAudioPlayer?.prepareToPlay()
            workingAudioPlayer?.volume = 0.3
        } catch {
            AppLogger.audio.error("Failed to setup working audio: \(String(describing: error), privacy: .public)")
        }
    }

    // iOS 17: Smart audio session management for battery optimization
    private func activateAudioSessionIfNeeded() {
        do {
            try audioSession.setActive(true, options: [])
        } catch {
            AppLogger.audio.error("Failed to activate audio session: \(String(describing: error), privacy: .public)")
        }
    }

    private func deactivateAudioSessionIfNeeded() {
        // Only deactivate if no audio is playing
        guard workingAudioPlayer?.isPlaying != true, stopAudioPlayer?.isPlaying != true else {
            return
        }

        do {
            try audioSession.setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            AppLogger.audio.error("Failed to deactivate audio session: \(String(describing: error), privacy: .public)")
        }
    }

    // iOS 17: Proper cleanup for memory management
    deinit {
        if let interruptionObserver {
            notificationCenter.removeObserver(interruptionObserver)
        }
        stop()
        do {
            try audioSession.setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            AppLogger.audio.error("Failed to deactivate audio session in deinit: \(String(describing: error), privacy: .public)")
        }
    }
}
