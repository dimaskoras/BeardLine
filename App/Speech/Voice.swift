import AVFoundation
import Speech
import SwiftUI
#if TINY_ASR && !canImport(TinyASR)
#error("TinyASR XCFramework is missing its Swift module")
#endif
#if canImport(TinyASR)
import TinyASR
#endif

protocol SpeechEngine: AnyObject {
    func start(_ result: @escaping (String)->Void,_ fail: @escaping (String)->Void) throws
    func stop()
}

final class Voice: ObservableObject {
    @Published var listening = false
    @Published var transcript = ""
    @Published var error = ""
    private var token = UUID()
    private var engine: SpeechEngine?
    func stop() {
        token = UUID()
        engine?.stop()
        engine = nil
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }
    func begin(_ action: @escaping (Command)->Void) {
        let id = UUID()
        token = id
        error = ""
        AVAudioApplication.requestRecordPermission { ok in
            DispatchQueue.main.async {
                guard id == self.token else { return }
                guard ok else { self.error = "Разрешите микрофон в Настройках"; return }
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.record,mode:.measurement)
                    try session.setActive(true)
                    #if canImport(TinyASR)
                    self.engine = TinyEngine()
                    #else
                    self.engine = AppleEngine()
                    #endif
                    self.listening = true
                    try self.engine?.start({ text in
                        DispatchQueue.main.async {
                            guard id == self.token else { return }
                            self.transcript = text
                            if let cmd = Command.match(text) {
                                if cmd == .stop { self.stop() }
                                action(cmd)
                            }
                        }
                    }, { message in
                        DispatchQueue.main.async {
                            guard id == self.token else { return }
                            self.stop()
                            self.error = message
                        }
                    })
                } catch { self.stop(); self.error = error.localizedDescription }
            }
        }
    }
}
#if canImport(TinyASR)
final class TinyEngine: SpeechEngine {
    let audio = AVAudioEngine()
    let queue = DispatchQueue(label:"BeardLine.Tiny",qos:.utility)
    private var models: OpaquePointer?
    private var stream: OpaquePointer?
    private let slots = DispatchSemaphore(value:8)
    private var tapped = false
    func start(_ result: @escaping (String)->Void,_ fail: @escaping (String)->Void) throws {
        guard let path = Bundle.main.path(forResource:"en-ru-uk",ofType:"tzf"),
              let vad = Bundle.main.path(forResource:"silero_vad",ofType:"onnx") else { throw Problem("Нет модели TinyASR") }
        let node = audio.inputNode
        let src = node.outputFormat(forBus:0)
        guard src.sampleRate > 0,src.channelCount > 0,
              let dst = AVAudioFormat(standardFormatWithSampleRate:16000,channels:1),
              let converter = AVAudioConverter(from:src,to:dst) else { throw Problem("Нет сигнала микрофона") }
        queue.async {
            var err = [CChar](repeating:0,count:512)
            self.models = tinyasr_load_file(path,vad,&err,512)
            guard let m = self.models else { fail(String(cString:err)); return }
            tinyasr_set_threads(m,1)
            self.stream = tinyasr_session_new(m,"ru",nil,1,1,&err,512)
            if self.stream == nil { fail(String(cString:err)) }
        }
        node.installTap(onBus:0,bufferSize:2048,format:src) { [weak self] input,_ in
            guard let self,self.slots.wait(timeout:.now()) == .success else { return }
            self.queue.async {
                defer { self.slots.signal() }
                guard let stream = self.stream,
                      let buffer = AVAudioPCMBuffer(pcmFormat:dst,frameCapacity:AVAudioFrameCount(ceil(Double(input.frameLength)*16000/src.sampleRate))+16) else { return }
                var sent = false
                var error: NSError?
                converter.convert(to:buffer,error:&error) { _,state in
                    if sent { state.pointee = .noDataNow; return nil }
                    sent = true
                    state.pointee = .haveData
                    return input
                }
                if let error { fail(error.localizedDescription); return }
                guard let pcm = buffer.floatChannelData?[0],buffer.frameLength > 0,
                      let text = tinyasr_session_push(stream,pcm,Int(buffer.frameLength)),
                      let events = try? JSONSerialization.jsonObject(with:Data(String(cString:text).utf8)) as? [[String:Any]] else { return }
                for event in events where event["type"] as? String == "commit" {
                    if let words = event["words"] as? [[String:Any]] {
                        result(words.compactMap { $0["text"] as? String }.joined(separator:" "))
                    }
                }
            }
        }
        tapped = true
        try audio.start()
    }
    func stop() {
        audio.stop()
        if tapped { audio.inputNode.removeTap(onBus:0); tapped = false }
        queue.async {
            if let s = self.stream { tinyasr_session_free(s); self.stream = nil }
            if let m = self.models { tinyasr_free(m); self.models = nil }
        }
    }
}
#else
final class AppleEngine: SpeechEngine {
    let audio = AVAudioEngine()
    let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"ru-RU"))
    var task: SFSpeechRecognitionTask?
    var tapped = false
    func start(_ result: @escaping (String)->Void,_ fail: @escaping (String)->Void) throws {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == .authorized else { fail("Разрешите распознавание речи в Настройках"); return }
                guard let recognizer = self.recognizer,recognizer.supportsOnDeviceRecognition else { fail("На устройстве недоступна русская речь офлайн"); return }
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.requiresOnDeviceRecognition = true
                request.contextualStrings = Command.allCases.map(\.rawValue)
                let node = self.audio.inputNode
                let format = node.outputFormat(forBus:0)
                guard format.sampleRate > 0,format.channelCount > 0 else { fail("Микрофон недоступен"); return }
                node.installTap(onBus:0,bufferSize:1024,format:format) { input,_ in request.append(input) }
                self.tapped = true
                var stamp: TimeInterval = -1
                self.task = recognizer.recognitionTask(with:request) { value,error in
                    if let word = value?.bestTranscription.segments.last,word.timestamp > stamp {
                        stamp = word.timestamp
                        result(word.substring)
                    }
                    if let error { fail(error.localizedDescription) }
                    else if value?.isFinal == true { fail("Сеанс завершён. Включите микрофон снова") }
                }
                do { try self.audio.start() } catch { fail(error.localizedDescription) }
            }
        }
    }
    func stop() {
        audio.stop()
        if tapped { audio.inputNode.removeTap(onBus:0); tapped = false }
        task?.cancel()
        task = nil
    }
}
#endif
