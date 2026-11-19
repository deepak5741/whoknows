import Foundation
import CoreAudio
import AudioToolbox
import AVFoundation

// ─────────────────────────────────────────────
// Stream 2: "Others" (Meeting / Browser Audio)
// Captures system audio from browser (Google Meet,
// Teams, etc.) via Core Audio Process Tap.
// Zero microphone audio exists in this pipeline.
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
public class SystemStreamCaptureEngine {

    public private(set) var isCapturing = false

    private var tapID: AudioObjectID = 0
    private var aggDeviceID: AudioObjectID = 0
    private var ioProcID: AudioDeviceIOProcID?

    // VAD & Segment Accumulation
    private var accumulatedSamples = [Float]()
    private var silenceFramesCount = 0
    private let silenceFramesThreshold = 18 // ~0.75s
    private let speechEnergyThreshold: Float = 0.015

    // Callbacks
    public var onSystemAudioLevel: ((Float) -> Void)?
    public var onSpeechSegment: ((_ samples: [Float], _ timestamp: Date) -> Void)?

    public init() {}

    public func start() throws {
        guard !isCapturing else { return }

        // 1. Get default output device UID (for master clock)
        var defaultOutputDeviceID = AudioObjectID(0)
        var defaultOutputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let defErr = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultOutputAddress, 0, nil, &size, &defaultOutputDeviceID)
        guard defErr == 0 else {
            throw NSError(domain: "SystemStreamCapture", code: Int(defErr), userInfo: [NSLocalizedDescriptionKey: "Failed to get default output device"])
        }

        var deviceUID: CFString = "" as CFString
        var uidSize = UInt32(MemoryLayout<CFString>.size)
        var uidAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        withUnsafeMutablePointer(to: &deviceUID) { ptr in
            _ = AudioObjectGetPropertyData(defaultOutputDeviceID, &uidAddress, 0, nil, &uidSize, ptr)
        }

        // 2. Create Core Audio Process Tap (all system audio excluding our own app)
        let tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        var tap: AudioObjectID = 0
        let tapErr = AudioHardwareCreateProcessTap(tapDesc, &tap)
        guard tapErr == 0 else {
            throw NSError(domain: "SystemStreamCapture", code: Int(tapErr), userInfo: [NSLocalizedDescriptionKey: "Failed to create Core Audio Process Tap"])
        }
        self.tapID = tap

        var tapUIDProp = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var tapUID: CFString = "" as CFString
        var tapSize = UInt32(MemoryLayout<CFString>.size)
        withUnsafeMutablePointer(to: &tapUID) { ptr in
            _ = AudioObjectGetPropertyData(tap, &tapUIDProp, 0, nil, &tapSize, ptr)
        }

        // 3. Create Aggregate Device with output device as clock
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "WhoKnowsSystemAudioTap",
            kAudioAggregateDeviceUIDKey as String: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey as String: deviceUID as String,
            kAudioAggregateDeviceSubDeviceListKey as String: [deviceUID as String],
            kAudioAggregateDeviceTapListKey as String: [tapUID as String],
            kAudioAggregateDeviceTapAutoStartKey as String: true,
            kAudioAggregateDeviceIsPrivateKey as String: true
        ]

        var aggDev: AudioObjectID = 0
        let aggErr = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggDev)
        guard aggErr == 0 else {
            AudioHardwareDestroyProcessTap(tap)
            throw NSError(domain: "SystemStreamCapture", code: Int(aggErr), userInfo: [NSLocalizedDescriptionKey: "Failed to create Aggregate Device"])
        }
        self.aggDeviceID = aggDev

        // 4. Install IOProc to ingest audio frames
        let retainedSelf = Unmanaged.passUnretained(self).toOpaque()
        var proc: AudioDeviceIOProcID?
        let procErr = AudioDeviceCreateIOProcID(aggDev, { (inDevice, inNow, inInputData, inInputTime, outOutputData, inOutputTime, inClientData) -> OSStatus in
            guard let clientData = inClientData else { return noErr }
            let engine = Unmanaged<SystemStreamCaptureEngine>.fromOpaque(clientData).takeUnretainedValue()
            engine.processIncomingAudio(inputData: inInputData)
            return noErr
        }, retainedSelf, &proc)

        guard procErr == 0, let pID = proc else {
            AudioHardwareDestroyAggregateDevice(aggDev)
            AudioHardwareDestroyProcessTap(tap)
            throw NSError(domain: "SystemStreamCapture", code: Int(procErr), userInfo: [NSLocalizedDescriptionKey: "Failed to create IOProc"])
        }
        self.ioProcID = pID

        // 5. Start audio device
        let startErr = AudioDeviceStart(aggDev, pID)
        guard startErr == 0 else {
            AudioDeviceDestroyIOProcID(aggDev, pID)
            AudioHardwareDestroyAggregateDevice(aggDev)
            AudioHardwareDestroyProcessTap(tap)
            throw NSError(domain: "SystemStreamCapture", code: Int(startErr), userInfo: [NSLocalizedDescriptionKey: "Failed to start AudioDevice"])
        }

        self.isCapturing = true
        print("🔊 SystemStreamCaptureEngine running (Core Audio Process Tap).")
    }

    /// Process incoming system audio frames
    private func processIncomingAudio(inputData: UnsafePointer<AudioBufferList>) {
        guard isCapturing else { return }

        let bufferList = inputData.pointee
        guard bufferList.mNumberBuffers > 0 else { return }
        let buffer = bufferList.mBuffers
        guard let mData = buffer.mData else { return }

        let frameCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        guard frameCount > 0 else { return }

        let floatPtr = mData.bindMemory(to: Float.self, capacity: frameCount)

        // Calculate RMS
        var sum: Float = 0.0
        var rawSamples = [Float](repeating: 0, count: frameCount)
        for i in 0..<frameCount {
            let sample = floatPtr[i]
            rawSamples[i] = sample
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameCount))
        let normalizedLevel = min(max(rms * 5.0, 0.0), 1.0)

        DispatchQueue.main.async {
            self.onSystemAudioLevel?(normalizedLevel)
        }

        // Resample from 48kHz (system rate) to 16kHz
        let resampled = AudioResampler.resampleTo16k(input: rawSamples, inputSampleRate: 48000.0)

        // VAD & Speech Segment Accumulation
        if rms > speechEnergyThreshold {
            silenceFramesCount = 0
            accumulatedSamples.append(contentsOf: resampled)
        } else {
            if !accumulatedSamples.isEmpty {
                silenceFramesCount += 1
                accumulatedSamples.append(contentsOf: resampled)

                if silenceFramesCount >= silenceFramesThreshold {
                    let segment = accumulatedSamples
                    accumulatedSamples.removeAll()
                    silenceFramesCount = 0

                    if segment.count >= 12000 { // at least 0.75s of speech
                        let timestamp = Date()
                        onSpeechSegment?(segment, timestamp)
                    }
                }
            }
        }
    }

    public func stop() {
        guard isCapturing else { return }
        isCapturing = false

        if let proc = ioProcID {
            AudioDeviceStop(aggDeviceID, proc)
            AudioDeviceDestroyIOProcID(aggDeviceID, proc)
            ioProcID = nil
        }
        if aggDeviceID != 0 {
            AudioHardwareDestroyAggregateDevice(aggDeviceID)
            aggDeviceID = 0
        }
        if tapID != 0 {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = 0
        }

        accumulatedSamples.removeAll()
        onSystemAudioLevel?(0.0)
        print("🛑 SystemStreamCaptureEngine stopped.")
    }
}
