import AVFoundation
import Foundation
import ImageIO
import Speech
import UIKit
import Vision

/// On-device dictation for the small AI composer. Audio is handed to Apple's
/// speech recognizer and is not written to a file by Lumi.
@MainActor
final class LumiSpeechRecognizer: NSObject, ObservableObject {
    @Published var isRecording = false
    @Published var isStarting = false
    @Published var transcript = ""
    @Published var errorMessage: String?

    private var recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var hasTap = false
    /// Cancels a start that is still waiting for permission / recognizer
    /// setup. Without this token, tapping Send while the mic is preparing
    /// could let audio begin after the message was already sent.
    private var startToken: UUID?

    func toggle(locale: LumiLanguage) {
        if isRecording {
            stop()
        } else if !isStarting {
            Task { await start(locale: locale) }
        }
    }

    func start(locale: LumiLanguage) async {
        guard !isRecording, !isStarting else { return }
        let token = UUID()
        startToken = token
        isStarting = true
        defer {
            if startToken == token {
                startToken = nil
                isStarting = false
            }
        }
        errorMessage = nil
        let speechAllowed = await requestSpeechPermission()
        guard startToken == token else { return }
        guard speechAllowed else {
            errorMessage = "需要允许语音识别，才能把说的话写进输入框。"
            return
        }
        let microphoneAllowed = await requestMicrophonePermission()
        guard startToken == token else { return }
        guard microphoneAllowed else {
            errorMessage = "需要允许使用麦克风，才能听你说话。"
            return
        }
        let identifier: String
        switch locale {
        case .zhHans: identifier = "zh-CN"
        case .zhHant: identifier = "zh-TW"
        case .en: identifier = "en-US"
        }
        guard let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier)),
              speechRecognizer.isAvailable else {
            errorMessage = "这台设备暂时不能使用当前语言的语音识别。"
            return
        }
        recognizer = speechRecognizer
        let audioEngine = AVAudioEngine()
        self.audioEngine = audioEngine
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        // Prefer on-device dictation when the installed recognizer supports
        // it, so speech does not silently leave the phone.
        if speechRecognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                errorMessage = "没有找到可以使用的麦克风。"
                stop()
                return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.request?.append(buffer)
            }
            hasTap = true
            audioEngine.prepare()
            try audioEngine.start()
            guard startToken == token else { return }
            isRecording = true
            transcript = ""
            task = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
                let recognized = result?.bestTranscription.formattedString
                let failed = error != nil
                let finished = result?.isFinal ?? false
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // A result may arrive after Send already stopped the
                    // intake. Never let that late transcript refill the
                    // composer or restart its text.
                    if let recognized, self.isRecording { self.transcript = recognized }
                    if failed && self.isRecording {
                        self.errorMessage = "没有听清，再点一下麦克风试试。"
                        self.stop()
                    } else if finished && self.isRecording {
                        self.stop()
                    }
                }
            }
        } catch {
            errorMessage = "没能启动麦克风，请检查系统权限后再试。"
            stop()
        }
    }

    func stop() {
        startToken = nil
        isStarting = false
        if hasTap, let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            hasTap = false
            if engine.isRunning { engine.stop() }
        }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        audioEngine = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func requestSpeechPermission() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined { return current == .authorized }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        case .undetermined:
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        @unknown default:
            return false
        }
    }
}

/// DeepSeek's low-cost chat model is text-first. To let the assistant still
/// work with a photo without uploading pixels to another vendor, Lumi runs
/// Apple Vision locally for scene labels and OCR, then gives that compact
/// description to the model. The user-facing message stays honest about it.
enum LumiImageAnalyzer {
    static func summarize(_ image: UIImage) async -> String {
        guard let cgImage = image.cgImage else { return "照片解码失败，没有得到可用的本地描述。" }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        let classify = VNClassifyImageRequest()
        let ocr = VNRecognizeTextRequest()
        ocr.recognitionLevel = .accurate
        ocr.usesLanguageCorrection = true
        ocr.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        do {
            try handler.perform([classify, ocr])
        } catch {
            return "本地照片分析没有完成；用户只附上了照片，请根据文字或请用户简述画面。"
        }
        let labels = (classify.results ?? [])
            .filter { $0.confidence >= 0.18 }
            .prefix(6)
            .map { "\($0.identifier) \(Int(($0.confidence * 100).rounded()))%" }
        let texts = (ocr.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .prefix(12)
            .joined(separator: " / ")
        var parts: [String] = []
        parts.append(labels.isEmpty ? "场景：没有识别出把握较高的标签" : "场景标签（可能是近义类别）：" + labels.joined(separator: "，"))
        if !texts.isEmpty { parts.append("照片中识别到的文字：" + String(texts.prefix(500))) }
        let width = cgImage.width
        let height = cgImage.height
        parts.append("图像尺寸：\(width)×\(height)")
        return parts.joined(separator: "。")
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
