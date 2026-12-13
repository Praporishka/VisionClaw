/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 * All rights reserved.
 *
 * This source code is licensed under the license found in the
 * LICENSE file in the root directory of this source tree.
 */

import MWDATCore
import SwiftUI
import UIKit

struct StreamSessionView: View {
  let wearables: WearablesInterface?
  private let wearablesViewModel: WearablesViewModel?
  @StateObject private var viewModel: StreamSessionViewModel
  @StateObject private var geminiVM = GeminiSessionViewModel()
  @AppStorage(CaptureSource.defaultsKey) private var captureSourceRaw = CaptureSource.glasses.rawValue
  @State private var showSettings = false

  private var captureSource: CaptureSource {
    CaptureSource(rawValue: captureSourceRaw) ?? .glasses
  }

  init(wearables: WearablesInterface?, wearablesVM: WearablesViewModel?) {
    self.wearables = wearables
    self.wearablesViewModel = wearablesVM
    self._viewModel = StateObject(wrappedValue: StreamSessionViewModel(wearables: wearables))
  }

  var body: some View {
    ZStack {
      if captureSource == .voiceOnly {
        VoiceOnlySessionView(
          geminiVM: geminiVM,
          onEnableGlassesCamera: {
            SettingsManager.shared.captureSource = .glasses
            Task {
              if !viewModel.isStreaming {
                await viewModel.handleStartStreaming()
              }
            }
          }
        )
      } else if viewModel.isStreaming {
        StreamView(viewModel: viewModel, geminiVM: geminiVM)
      } else if captureSource == .glasses, let wearablesViewModel {
        if wearablesViewModel.registrationState == .registered || wearablesViewModel.hasMockDevice {
          NonStreamView(viewModel: viewModel, wearablesVM: wearablesViewModel)
        } else {
          HomeScreenView(viewModel: wearablesViewModel)
        }
      } else {
        cameraStartingView
      }
    }
    .task {
      viewModel.geminiSessionVM = geminiVM
      geminiVM.attachCamera { [weak viewModel] in
        await viewModel?.captureStillForAgent()
      }
      geminiVM.streamingMode = captureSource == .iPhoneCamera ? .iPhone : .glasses
      await autoStartIfNeeded()
    }
    .onChange(of: viewModel.streamingMode) { newMode in
      if captureSource != .voiceOnly {
        geminiVM.streamingMode = newMode
      }
    }
    .onChange(of: captureSourceRaw) { newRaw in
      let nextSource = CaptureSource(rawValue: newRaw) ?? .glasses
      Task {
        if nextSource == .voiceOnly {
          // Turn off camera & glasses LED immediately while keeping or starting voice!
          if viewModel.isStreaming {
            await viewModel.stopSession()
          }
          geminiVM.streamingMode = .glasses
        } else {
          if viewModel.isStreaming {
            await viewModel.stopSession()
          }
          await autoStartIfNeeded()
        }
      }
    }
    .onChange(of: viewModel.isStreaming) { streaming in
      #if !targetEnvironment(simulator)
      guard streaming, GeminiConfig.isConfigured, !geminiVM.isGeminiActive else { return }
      Task { await geminiVM.startSession() }
      #endif
    }
    .onAppear {
      UIApplication.shared.isIdleTimerDisabled = true
    }
    .onDisappear {
      UIApplication.shared.isIdleTimerDisabled = false
    }
    .onReceive(CallCommands.shared.startRequests) { _ in
      Task {
        if captureSource == .voiceOnly {
          geminiVM.streamingMode = .glasses
          if !geminiVM.isGeminiActive, GeminiConfig.isConfigured {
            await geminiVM.startSession()
          }
        } else {
          if !viewModel.isStreaming {
            if captureSource == .glasses {
              await viewModel.handleStartStreaming()
            } else {
              await viewModel.handleStartIPhone()
            }
          }
          if !geminiVM.isGeminiActive, GeminiConfig.isConfigured {
            await geminiVM.startSession()
          }
        }
      }
    }
    .onReceive(CallCommands.shared.toggleRequests) { _ in
      Task {
        if geminiVM.isGeminiActive {
          geminiVM.stopSession()
        } else if captureSource == .voiceOnly {
          geminiVM.streamingMode = .glasses
          if GeminiConfig.isConfigured {
            await geminiVM.startSession()
          }
        } else {
          if !viewModel.isStreaming {
            if captureSource == .glasses {
              await viewModel.handleStartStreaming()
            } else {
              await viewModel.handleStartIPhone()
            }
          }
          if GeminiConfig.isConfigured {
            await geminiVM.startSession()
          }
        }
      }
    }
    .onReceive(CallCommands.shared.endRequests) { _ in
      if geminiVM.isGeminiActive {
        geminiVM.stopSession()
      }
    }
    .alert("Ошибка", isPresented: $viewModel.showError) {
      Button("ОК") {
        viewModel.dismissError()
      }
    } message: {
      Text(viewModel.errorMessage)
    }
  }

  private func autoStartIfNeeded() async {
    if captureSource == .iPhoneCamera, !viewModel.isStreaming {
      await viewModel.handleStartIPhone()
    } else if captureSource == .voiceOnly {
      geminiVM.streamingMode = .glasses
    }
  }

  private var cameraStartingView: some View {
    ZStack {
      Color.black.edgesIgnoringSafeArea(.all)
      VStack(spacing: 16) {
        ProgressView()
          .tint(.white)
        Text("Запуск камеры...")
          .font(.subheadline)
          .foregroundStyle(.white.opacity(0.7))
        Button("Открыть настройки") { showSettings = true }
          .font(.footnote)
          .tint(.white.opacity(0.6))
      }
    }
    .sheet(isPresented: $showSettings) { SettingsView() }
  }
}

// MARK: - Stealth Voice-Only Screen (Без камеры и без светодиода на очках)

struct VoiceOnlySessionView: View {
  @ObservedObject var geminiVM: GeminiSessionViewModel
  let onEnableGlassesCamera: () -> Void
  @State private var showSettings = false

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [Color.black, Color(red: 0.06, green: 0.09, blue: 0.16), Color.black],
        startPoint: .top,
        endPoint: .bottom
      )
      .edgesIgnoringSafeArea(.all)

      VStack {
        // Top status bar
        HStack {
          if let aec = geminiVM.echoCancellationOn {
            Text(aec ? "AEC" : "HD")
              .font(.system(.footnote, design: .monospaced).weight(.semibold))
              .foregroundStyle(aec ? .green : .yellow)
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
              .background(.white.opacity(0.1), in: Capsule())
              .padding(.leading, 16)
          }
          if geminiVM.isReconnecting {
            Text("РЕКОННЕКТ...")
              .font(.system(.footnote, design: .monospaced).weight(.bold))
              .foregroundStyle(.cyan)
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
              .background(.white.opacity(0.1), in: Capsule())
              .padding(.leading, 8)
          }
          if let ms = geminiVM.lastVoiceToVoiceMs {
            Text(String(format: "%.1fs", Double(ms) / 1000))
              .font(.system(.footnote, design: .monospaced).weight(.semibold))
              .foregroundStyle(.white.opacity(0.8))
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
              .background(.white.opacity(0.1), in: Capsule())
              .padding(.leading, 8)
          }
          Spacer()
          Button {
            let next: AIProvider = geminiVM.activeProvider == .gemini ? .openai : .gemini
            geminiVM.switchProvider(to: next)
          } label: {
            HStack(spacing: 5) {
              Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 11, weight: .bold))
              Text(geminiVM.activeProvider.shortLabel)
                .font(.system(.footnote, design: .rounded).weight(.bold))
            }
            .foregroundStyle(geminiVM.activeProvider == .openai ? .mint : .white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.14), in: Capsule())
          }
          .padding(.trailing, 8)

          Button { showSettings = true } label: {
            Image(systemName: "gearshape.fill")
              .font(.system(size: 18))
              .foregroundStyle(.white.opacity(0.85))
              .padding(10)
              .background(.white.opacity(0.12), in: Circle())
          }
          .padding(.trailing, 16)
        }
        .padding(.top, 8)

        Spacer()

        // Center orb & status
        VStack(spacing: 16) {
          ZStack {
            Circle()
              .fill(geminiVM.isGeminiActive
                    ? (geminiVM.isModelSpeaking ? Color.blue.opacity(0.28) : Color.green.opacity(0.22))
                    : Color.white.opacity(0.06))
              .frame(width: 150, height: 150)

            Image(systemName: geminiVM.isGeminiActive ? "waveform" : "mic.fill")
              .font(.system(size: 52, weight: .medium))
              .foregroundStyle(geminiVM.isGeminiActive ? .green : .white.opacity(0.75))
          }

          Text(statusTitle)
            .font(.system(size: 21, weight: .semibold))
            .foregroundColor(.white)

          Text("Камера и светодиод на очках выключены.\nЗвук, память, GPS и таймеры работают через очки.")
            .font(.system(size: 14))
            .foregroundColor(.white.opacity(0.6))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
        }

        Spacer()

        // Live transcripts
        if geminiVM.isGeminiActive {
          VStack(spacing: 8) {
            if !geminiVM.userTranscript.isEmpty || !geminiVM.aiTranscript.isEmpty {
              TranscriptView(
                userText: geminiVM.userTranscript,
                aiText: geminiVM.aiTranscript
              )
            }

            ToolCallStatusView(status: geminiVM.toolCallStatus)

            if geminiVM.isModelSpeaking {
              HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2.fill")
                  .foregroundColor(.white)
                  .font(.system(size: 14))
                SpeakingIndicator()
              }
              .padding(.horizontal, 16)
              .padding(.vertical, 8)
              .background(Color.white.opacity(0.12))
              .cornerRadius(20)
            }
          }
          .padding(.horizontal, 24)
          .padding(.bottom, 16)
        }

        // Bottom buttons: switch to glasses camera + Call toggle
        HStack(spacing: 12) {
          CustomButton(
            title: "🕶️ Включить камеру очков",
            style: .secondary,
            isDisabled: false
          ) {
            onEnableGlassesCamera()
          }

          CallButton(geminiVM: geminiVM)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
      }
    }
    .sheet(isPresented: $showSettings) { SettingsView() }
    .alert("ИИ-ассистент", isPresented: Binding(
      get: { geminiVM.errorMessage != nil },
      set: { if !$0 { geminiVM.errorMessage = nil } }
    )) {
      Button("ОК") { geminiVM.errorMessage = nil }
    } message: {
      Text(geminiVM.errorMessage ?? "")
    }
  }

  private var statusTitle: String {
    if !geminiVM.isGeminiActive {
      return "Только голос • \(geminiVM.activeProvider.shortLabel)"
    }
    if geminiVM.isReconnecting {
      return "Переподключение к \(geminiVM.activeProvider.shortLabel)..."
    }
    if geminiVM.isModelSpeaking {
      return "\(geminiVM.activeProvider.shortLabel) говорит..."
    }
    return "\(geminiVM.activeProvider.shortLabel) слушает..."
  }
}
